package dev.roozbahani.trailmetrics.feature.route

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.roozbahani.trailmetrics.core.error.RouteUiError
import dev.roozbahani.trailmetrics.core.error.toUiError
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.Route
import dev.roozbahani.trailmetrics.domain.model.RouteDraft
import dev.roozbahani.trailmetrics.domain.model.RouteError
import dev.roozbahani.trailmetrics.domain.model.RoutePoint
import dev.roozbahani.trailmetrics.domain.model.ThemeMode
import dev.roozbahani.trailmetrics.domain.model.UserProfile
import dev.roozbahani.trailmetrics.domain.repository.StoredUserProfileUnreadableException
import dev.roozbahani.trailmetrics.domain.repository.ThemeModeRepository
import dev.roozbahani.trailmetrics.domain.repository.UserProfileRepository
import dev.roozbahani.trailmetrics.domain.route.RouteDraftKeeper
import dev.roozbahani.trailmetrics.domain.route.StoredRouteDraft
import dev.roozbahani.trailmetrics.domain.usecase.GenerateClosedRouteUseCase
import dev.roozbahani.trailmetrics.domain.usecase.GetCurrentLocationUseCase
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

class RouteViewModel(
    private val getCurrentLocationUseCase: GetCurrentLocationUseCase,
    private val generateClosedRouteUseCase: GenerateClosedRouteUseCase,
    private val userProfileRepository: UserProfileRepository,
    private val themeModeRepository: ThemeModeRepository,
    private val routeDraftKeeper: RouteDraftKeeper
) : ViewModel() {

    private val _state = MutableStateFlow(RouteState())
    val state: StateFlow<RouteState> = _state.asStateFlow()

    private val _events = Channel<RouteEvent>(Channel.BUFFERED)
    val events: Flow<RouteEvent> = _events.receiveAsFlow()

    /** The running route generation; cancelled by [cancelGeneration] when its input becomes stale. */
    private var generationJob: Job? = null

    /** The running Start tracking; a Job is inactive once it ends in any way, which releases the guard. */
    private var startTrackingJob: Job? = null

    init {
        // Once, at creation: the stored plan, unless the user changed the plan first (RouteDraftKeeper).
        viewModelScope.launch {
            val draft = routeDraftKeeper.loadStoredPlan() ?: return@launch
            if (!routeDraftKeeper.keepRestoredPlan()) return@launch
            _state.update { state ->
                state.copy(
                    startPoint = draft.startPointToShow(currentLocation = state.startPoint),
                    waypoints = draft.waypoints,
                    generatedRoute = draft.generatedRoute,
                    selectedActivityType = draft.activityType
                )
            }
        }
        viewModelScope.launch {
            themeModeRepository.themeMode.collect { themeMode -> _state.update { it.copy(themeMode = themeMode) } }
        }
        loadCurrentLocation()
        getAndUpdateUserProfile()
    }

    fun onAction(action: RouteAction) {
        if (action.changesPlan) routeDraftKeeper.onUserChange()
        when (action) {
            is RouteAction.MapTapped -> addWaypoint(action.coordinates)
            is RouteAction.WaypointRemoved -> removeWaypoint(action.waypoint)
            is RouteAction.ActivityTypeSelected -> {
                _state.update { it.copy(selectedActivityType = action.activityType) }
                routeDraftKeeper.save(_state.value.toStoredDraft())
            }
            is RouteAction.UserProfileSaved -> saveUserProfile(action.weightKg)
            is RouteAction.ThemeModeSelected -> saveThemeMode(action.themeMode)
            RouteAction.ProfileSheetClosed -> _state.update { it.copy(themeModeError = null) }
            RouteAction.GenerateRouteClicked -> generateRoute()
            RouteAction.ResetClicked -> reset()
            RouteAction.StartTrackingClicked -> startTracking()
            RouteAction.LocationPermissionGranted -> loadCurrentLocation()
        }
    }

    private fun loadCurrentLocation() {
        viewModelScope.launch {
            try {
                val coordinates = getCurrentLocationUseCase()
                // The start point of a plan with waypoints or a route stays (a restored one): they were
                // planned from it.
                val previous = _state.value.startPoint
                _state.update { if (it.toStoredDraft().isPlannedFromStart) it else it.copy(startPoint = coordinates) }
                if (_state.value.startPoint != previous) routeDraftKeeper.save(_state.value.toStoredDraft())
            } catch (error: RouteError) {
                handleCurrentLocationErrors(error)
            }
        }
    }

    private suspend fun handleCurrentLocationErrors(error: RouteError) {
        // A missing permission is explained by the location disclosure the request shows; a snackbar behind it
        // would repeat it.
        if (error is RouteError.MissingLocationPermission) {
            _events.send(RouteEvent.RequestLocationPermission)
        } else {
            _events.send(RouteEvent.ShowError(error.toUiError()))
        }
    }

    private fun addWaypoint(coordinates: Coordinates) {
        cancelGeneration()
        _state.update { state ->
            val newWaypoint = RoutePoint(coordinates = coordinates, order = state.waypoints.size)
            state.copy(waypoints = state.waypoints + newWaypoint, generatedRoute = null, isLoading = false)
        }
        routeDraftKeeper.save(_state.value.toStoredDraft())
    }

    private fun generateRoute() {
        // A click while a generation runs would only repeat the (paid) directions call.
        if (generationJob?.isActive == true) return
        val state = _state.value
        val startPoint = state.startPoint ?: return

        // Only RouteError is caught below, so cancellation always stops this coroutine before it
        // writes state or sends an event.
        generationJob = viewModelScope.launch {
            _state.update { it.copy(isLoading = true) }

            val draftRoute = RouteDraft(
                startPoint = RoutePoint(coordinates = startPoint, order = 0),
                waypoints = state.waypoints
            )

            try {
                val route = generateClosedRouteUseCase(draftRoute)
                _state.update { it.copy(isLoading = false, generatedRoute = route) }
                routeDraftKeeper.save(_state.value.toStoredDraft())
            } catch (error: RouteError) {
                _state.update { it.copy(isLoading = false) }
                val event = when (error) {
                    is RouteError.NoConnection -> RouteEvent.ShowNoConnection
                    is RouteError.InsufficientWaypoints,
                    is RouteError.DirectionsApiError,
                    is RouteError.LocationUnavailable,
                    is RouteError.MissingLocationPermission -> RouteEvent.ShowError(error.toUiError())
                }
                _events.send(event)
            }
        }
    }

    /** A cancelled generation writes nothing, so callers turn loading off themselves. */
    private fun cancelGeneration() {
        generationJob?.cancel()
        generationJob = null
    }

    private fun reset() {
        cancelGeneration()
        // The theme is a setting, not part of the plan, and its flow does not send the same mode again.
        _state.update { RouteState(themeMode = it.themeMode) }
        routeDraftKeeper.save(_state.value.toStoredDraft())
        loadCurrentLocation()
        getAndUpdateUserProfile()
    }

    private fun removeWaypoint(removeCandidate: RoutePoint) {
        cancelGeneration()
        _state.update { state ->
            val updatedWaypoints = state.waypoints
                .filterNot { it == removeCandidate }
                .mapIndexed { index, point -> point.copy(order = index) }

            state.copy(waypoints = updatedWaypoints, generatedRoute = null, isLoading = false)
        }
        routeDraftKeeper.save(_state.value.toStoredDraft())
    }

    private fun saveUserProfile(weightKg: Double) {
        viewModelScope.launch {
            try {
                val userProfile = UserProfile(weightKg)
                userProfileRepository.saveUserProfile(userProfile)
                _state.update { state -> state.copy(userProfile = userProfile) }
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                // The profile in state stays the last one that was saved.
                _events.send(RouteEvent.ShowError(RouteUiError.General))
            }
        }
    }

    private fun saveThemeMode(themeMode: ThemeMode) {
        _state.update { it.copy(themeModeError = null) }
        viewModelScope.launch {
            // The repository orders the writes, so the outcome of the last choice is the one that stays.
            val error = try {
                themeModeRepository.setThemeMode(themeMode)
                null
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                RouteUiError.General
            }
            _state.update { it.copy(themeModeError = error) }
        }
    }

    private fun startTracking() {
        // A tap while one is in flight would send a second RequestUserProfile or NavigateToTracking.
        if (startTrackingJob?.isActive == true) return
        startTrackingJob = viewModelScope.launch {
            val profile = try {
                userProfileRepository.getUserProfile()
            } catch (e: CancellationException) {
                throw e
            } catch (_: StoredUserProfileUnreadableException) {
                // As a missing profile: the user enters a new one, which overwrites the broken
                // value. The load already showed the error, so it is not shown again here.
                null
            } catch (_: Exception) {
                _events.send(RouteEvent.ShowError(RouteUiError.General))
                return@launch
            }
            if (profile == null) {
                _events.send(RouteEvent.RequestUserProfile)
            } else {
                val startPoint = state.value.startPoint
                val plannedRoutePoints = state.value.generatedRoute?.points?.map { it.coordinates }
                if (startPoint != null && !plannedRoutePoints.isNullOrEmpty()) {
                    // The stored plan stays: the screen keeps showing the plan, so it survives the session
                    // and a process death; only Reset clears it.
                    _events.send(
                        RouteEvent.NavigateToTracking(
                            startPoint = startPoint,
                            plannedRoutePoints = plannedRoutePoints,
                            activityType = state.value.selectedActivityType
                        )
                    )
                }
            }
        }
    }

    private fun getAndUpdateUserProfile() {
        viewModelScope.launch {
            val userProfile = try {
                userProfileRepository.getUserProfile()
            } catch (e: CancellationException) {
                throw e
            } catch (_: StoredUserProfileUnreadableException) {
                // As a missing profile, but not silently.
                _events.send(RouteEvent.ShowError(RouteUiError.General))
                null
            } catch (_: Exception) {
                _events.send(RouteEvent.ShowError(RouteUiError.General))
                return@launch
            }
            _state.update { state -> state.copy(userProfile = userProfile) }
        }
    }
}

data class RouteState(
    val startPoint: Coordinates? = null,
    val waypoints: List<RoutePoint> = emptyList(),
    val generatedRoute: Route? = null,
    val userProfile: UserProfile? = null,
    /** The saved theme choice; null until it has been read. */
    val themeMode: ThemeMode? = null,
    /** Why the last theme choice could not be saved; null once another is made or the profile sheet is closed. */
    val themeModeError: RouteUiError? = null,
    val selectedActivityType: ActivityType = ActivityType.Running,
    val isLoading: Boolean = false
) {
    val canGenerateRoute: Boolean
        get() = startPoint != null && waypoints.size >= MIN_WAYPOINTS && !isLoading

    internal fun toStoredDraft() = StoredRouteDraft(startPoint, waypoints, generatedRoute, selectedActivityType)

    /**
     * The generated route's coordinates, which the map draws as a polyline; empty without a route. Built once per
     * state (a stored property, not a getter), so a recomposition of the map does not map the route again.
     */
    val generatedRoutePath: List<Coordinates> = generatedRoute?.points.orEmpty().map { it.coordinates }

    val planPoints: List<Coordinates>
        get() = listOfNotNull(startPoint) + waypoints.map { it.coordinates } + generatedRoutePath

    private companion object {
        const val MIN_WAYPOINTS = 3
    }
}

sealed interface RouteAction {
    /** The user changes the plan (start point, waypoints, route, activity type) or starts tracking with it. */
    val changesPlan: Boolean
        get() = when (this) {
            is MapTapped,
            is WaypointRemoved,
            is ActivityTypeSelected,
            GenerateRouteClicked,
            ResetClicked,
            StartTrackingClicked -> true
            is UserProfileSaved,
            is ThemeModeSelected,
            ProfileSheetClosed,
            LocationPermissionGranted -> false
        }

    data class MapTapped(val coordinates: Coordinates) : RouteAction
    data class WaypointRemoved(val waypoint: RoutePoint) : RouteAction
    data class ActivityTypeSelected(val activityType: ActivityType) : RouteAction

    data class UserProfileSaved(val weightKg: Double) : RouteAction
    data class ThemeModeSelected(val themeMode: ThemeMode) : RouteAction
    data object ProfileSheetClosed : RouteAction
    data object GenerateRouteClicked : RouteAction
    data object ResetClicked : RouteAction
    data object StartTrackingClicked : RouteAction
    data object LocationPermissionGranted : RouteAction
}

sealed interface RouteEvent {
    data object RequestLocationPermission : RouteEvent
    data class ShowError(val error: RouteUiError) : RouteEvent

    /** The directions call got no response ([RouteUiError.NoConnection]): shown with a Retry that generates again. */
    data object ShowNoConnection : RouteEvent
    data object RequestUserProfile : RouteEvent
    data class NavigateToTracking(
        val startPoint: Coordinates,
        val plannedRoutePoints: List<Coordinates>,
        val activityType: ActivityType
    ) : RouteEvent
}
