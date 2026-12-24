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
import dev.roozbahani.trailmetrics.domain.route.RepeatPosition
import dev.roozbahani.trailmetrics.domain.route.RouteDraftKeeper
import dev.roozbahani.trailmetrics.domain.route.StoredRouteDraft
import dev.roozbahani.trailmetrics.domain.streak.Streak
import dev.roozbahani.trailmetrics.domain.usecase.GenerateClosedRouteUseCase
import dev.roozbahani.trailmetrics.domain.usecase.GetCurrentLocationUseCase
import dev.roozbahani.trailmetrics.domain.usecase.ObserveStreakUseCase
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
    planSources: RoutePlanSources,
    observeStreakUseCase: ObserveStreakUseCase
) : ViewModel() {

    private val routeDraftKeeper = planSources.draftKeeper

    private val _state = MutableStateFlow(RouteState())
    val state: StateFlow<RouteState> = _state.asStateFlow()

    private val _events = Channel<RouteEvent>(Channel.BUFFERED)
    val events: Flow<RouteEvent> = _events.receiveAsFlow()

    /** The running route generation; cancelled by [cancelGeneration] when its input becomes stale. */
    private var generationJob: Job? = null

    /** The running Start tracking; a Job is inactive once it ends in any way, which releases the guard. */
    private var startTrackingJob: Job? = null

    /** The location permission's answers, its banner's Settings and the screen's resume. */
    private val locationPermissionActions = LocationPermissionActions(
        state = _state,
        events = _events,
        scope = viewModelScope,
        loadCurrentLocation = ::loadCurrentLocation,
        restartStreak = StreakObserver(_state, viewModelScope, observeStreakUseCase)::restart
    )

    private val repeatRouteActions = RepeatRouteActions(
        state = _state,
        scope = viewModelScope,
        planSources = planSources,
        cancelGeneration = ::cancelGeneration
    )

    init {
        // Before the stored plan is read: a request that is already there wins over it.
        repeatRouteActions.showRequestedRoutes()
        // Once, at creation: the stored plan, unless the user changed the plan first (RouteDraftKeeper).
        viewModelScope.launch {
            val draft = routeDraftKeeper.loadStoredPlan() ?: return@launch
            if (!routeDraftKeeper.keepRestoredPlan()) return@launch
            _state.update { state ->
                state.copy(
                    startPoint = draft.startPointToShow(currentLocation = state.startPoint),
                    waypoints = draft.waypoints,
                    generatedRoute = draft.generatedRoute,
                    selectedActivityType = draft.activityType,
                    isRepeatedRouteFitNeeded = draft.isRepeatedRoute
                )
            }
            repeatRouteActions.restartPosition()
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
            is RouteAction.MapTapped -> changeWaypoints { waypoints ->
                waypoints + RoutePoint(coordinates = action.coordinates, order = waypoints.size)
            }
            is RouteAction.WaypointRemoved -> changeWaypoints { waypoints ->
                waypoints.filterNot { it == action.waypoint }.mapIndexed { index, point -> point.copy(order = index) }
            }
            is RouteAction.ActivityTypeSelected -> changeActivityType(action.activityType)
            is RouteAction.UserProfileSaved -> saveUserProfile(action.weightKg)
            is RouteAction.ThemeModeSelected -> saveThemeMode(action.themeMode)
            RouteAction.ProfileSheetClosed -> _state.update { it.copy(themeModeError = null) }
            RouteAction.GenerateRouteClicked -> generateRoute()
            RouteAction.ResetClicked -> reset()
            RouteAction.StartTrackingClicked -> startTracking()
            is LocationPermissionAction -> {
                locationPermissionActions.onAction(action)
                repeatRouteActions.onLocationPermissionAction(action)
            }
            is RepeatRouteAction -> repeatRouteActions.onAction(action)
        }
    }

    /**
     * A generated route depends on the type (`design/route/spec.md`, "Edge cases"): the change drops it, and it is
     * generated again at once. A repeated route stays.
     */
    private fun changeActivityType(activityType: ActivityType) {
        val previous = _state.value
        val changed = previous.withActivityType(activityType) ?: return
        _state.value = changed
        routeDraftKeeper.savePlan(changed)
        if (previous.generatedRoute != null && changed.generatedRoute == null) generateRoute()
    }

    private fun loadCurrentLocation() {
        viewModelScope.launch {
            try {
                val coordinates = getCurrentLocationUseCase()
                // The start point of a plan with waypoints or a route stays (a restored one): they were
                // planned from it.
                val previous = _state.value.startPoint
                _state.update {
                    val located = it.copy(isLocationPermissionOff = false)
                    if (it.isPlannedFromStart) located else located.copy(startPoint = coordinates)
                }
                if (_state.value.startPoint != previous) routeDraftKeeper.savePlan(_state.value)
            } catch (_: RouteError.MissingLocationPermission) {
                // Explained by the location disclosure the request shows; a snackbar behind it would repeat it. Once
                // the system refused, the panel's banner says it and offers Settings instead.
                if (!_state.value.isLocationPermissionOff) _events.send(RouteEvent.RequestLocationPermission)
            } catch (error: RouteError) {
                _events.send(RouteEvent.ShowError(error.toUiError()))
            }
        }
    }

    private fun changeWaypoints(change: (List<RoutePoint>) -> List<RoutePoint>) {
        // A tap on the map does nothing then; Reset is the way to a new plan (`design/repeat-route/spec.md`).
        if (_state.value.isRepeatedRoute) return
        cancelGeneration()
        _state.update {
            it.copy(waypoints = change(it.waypoints), generatedRoute = null, isLoading = false, generationError = null)
        }
        routeDraftKeeper.savePlan(_state.value)
    }

    private fun generateRoute() {
        // A click while a generation runs would only repeat the (paid) directions call.
        if (generationJob?.isActive == true) return
        val state = _state.value
        val startPoint = state.startPoint ?: return
        // The type decides the travel mode; Generate is disabled until one is chosen.
        val activityType = state.selectedActivityType ?: return

        // Only RouteError is caught below, so cancellation always stops this coroutine before it
        // writes state or sends an event.
        generationJob = viewModelScope.launch {
            _state.update { it.copy(isLoading = true, generationError = null) }

            val draftRoute = RouteDraft(
                startPoint = RoutePoint(coordinates = startPoint, order = 0),
                waypoints = state.waypoints
            )

            try {
                val route = generateClosedRouteUseCase(draftRoute, activityType)
                _state.update { it.copy(isLoading = false, generatedRoute = route) }
                routeDraftKeeper.savePlan(_state.value)
            } catch (error: RouteError) {
                // The panel's banner, not a snackbar: the points stay, and Try again generates again.
                _state.update { it.copy(isLoading = false, generationError = error.toGenerationError()) }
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
        // The theme is a setting, not part of the plan, and its flow does not send the same mode again. The chosen
        // type stays (O2), and the stored plan is cleared, also while no type is chosen. The refused permission is not
        // the plan's: its banner stays until the location loads. The streak depends on the saved activities only, and
        // its flow does not send the same one again.
        _state.update {
            RouteState(
                themeMode = it.themeMode,
                selectedActivityType = it.selectedActivityType,
                isLocationPermissionOff = it.isLocationPermissionOff,
                streak = it.streak
            )
        }
        routeDraftKeeper.clearPlan()
        repeatRouteActions.restartPosition()
        loadCurrentLocation()
        getAndUpdateUserProfile()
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
        val tapped = _state.value
        // A new position can have disabled Start since the frame that was tapped.
        if (tapped.isRepeatedRoute && !tapped.isStartWithRouteEnabled) return
        val isStartWithoutRoute = tapped.isStartWithoutRouteEnabled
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
                // The stored plan stays: the screen keeps showing the plan, so it survives the session
                // and a process death; only Reset clears it.
                _state.value.trackingStart(isStartWithoutRoute)?.let { _events.send(it) }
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

/** Writes the plan of [state] once a type is chosen; a plan with no type is not stored (O5). */
internal fun RouteDraftKeeper.savePlan(state: RouteState) {
    state.toStoredDraft()?.let(::save)
}

/**
 * Clears the stored plan whatever the type: with no type chosen there can still be one, a row whose read failed
 * or a plan dropped by a change made before its restore. An empty draft clears the store and its type is not
 * read ([dev.roozbahani.trailmetrics.domain.route.RouteDraftStore.save]), so any type will do.
 */
private fun RouteDraftKeeper.clearPlan() {
    save(
        StoredRouteDraft(
            startPoint = null,
            waypoints = emptyList(),
            generatedRoute = null,
            activityType = ActivityType.Walking
        )
    )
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
    /** The type the user chose; null until one is chosen. */
    val selectedActivityType: ActivityType? = null,
    val isLoading: Boolean = false,
    /**
     * Why the last directions call failed, which the panel's banner shows (`design/route/spec.md#route.error-offline`);
     * null once Try again runs, the plan or the type changes, or Reset clears the plan.
     */
    val generationError: GenerationError? = null,
    /**
     * The system refused the location after the disclosure: no start pin, Start without a route disabled with an
     * explanation, and the panel's banner with Settings (`design/route/spec.md`, "Edge cases"). Cleared once the
     * location loads; checked again each time the screen resumes.
     */
    val isLocationPermissionOff: Boolean = false,
    /** The streak of the saved activities, which the pill shows; null hides it. */
    val streak: Streak? = null,
    /** How far the user is from a repeated route; `Locating` while it is not observed ([RepeatRouteActions]). */
    val repeatPosition: RepeatPosition = RepeatPosition.Locating,
    /** A repeated route was opened and the camera has not shown it yet; once per opened or restored route. */
    val isRepeatedRouteFitNeeded: Boolean = false
) {
    /** The shown route is an activity's (`design/repeat-route/spec.md`), not one generated from waypoints. */
    val isRepeatedRoute: Boolean
        get() = toStoredDraft()?.isRepeatedRoute == true

    /** Start of `route.routed` can be tapped; for a repeated route only near its line (`repeat.near`). */
    val isStartWithRouteEnabled: Boolean
        get() = !isRepeatedRoute || repeatPosition is RepeatPosition.Near

    /** The panel's banner with Settings: the system refused the location, or a repeated route found it off. */
    val isPermissionBannerShown: Boolean
        get() = isLocationPermissionOff || repeatPosition == RepeatPosition.PermissionOff

    val canGenerateRoute: Boolean
        get() = startPoint != null && waypoints.size >= MIN_WAYPOINTS && !isLoading

    /** Generate route can be tapped: a route can be generated and a type is chosen. */
    val isGenerateEnabled: Boolean
        get() = canGenerateRoute && selectedActivityType != null

    /**
     * Start without a route and its hint are shown (`route.empty-type`): a type is chosen and no point or route
     * exists. With the first point it disappears. With no type, the panel shows `route.empty-no-type`'s disabled
     * Start instead (D11).
     */
    val isStartWithoutRouteShown: Boolean
        get() = selectedActivityType != null && waypoints.isEmpty() && generatedRoute == null

    /**
     * Start without a route can be tapped: it is shown and the current location, its start point, is known; not while
     * the permission is off, when a restored plan's start point is an old location.
     */
    val isStartWithoutRouteEnabled: Boolean
        get() = isStartWithoutRouteShown && startPoint != null && !isLocationPermissionOff

    /**
     * The pin the map draws: the start point, or with a repeated route the current location, which moves with the user
     * (`design/repeat-route/spec.md`, "Layout"). None while the permission is off, unless points or a route were
     * planned from the start point.
     */
    val startPointOnMap: Coordinates?
        get() = when {
            isRepeatedRoute -> repeatPosition.knownLocation.takeUnless { isLocationPermissionOff }
            isLocationPermissionOff && !isPlannedFromStart -> null
            else -> startPoint
        }

    /**
     * The hint the panel shows while no type is chosen: with no points, or with the points for a route. With 1 or 2
     * points there is none (`route.placing` does not depend on the type).
     */
    val typeHint: TypeHint?
        get() = when {
            selectedActivityType != null -> null
            waypoints.isEmpty() -> TypeHint.ChooseToStart
            waypoints.size >= MIN_WAYPOINTS -> TypeHint.ChooseFirst
            else -> null
        }

    /**
     * The type selector cannot be changed while the directions call runs (`design/route/spec.md#route.generating`):
     * the panel dims it and the ViewModel ignores a change.
     */
    val isActivityTypeLocked: Boolean
        get() = isLoading

    /**
     * The plan with [activityType] chosen, without its generated route, which depended on the type, and without the
     * error of the last directions call, made for the old type; a repeated route stays (`repeat.type-changed`). Null
     * when nothing changes: the type is locked while the directions call runs, or it is the one already chosen (no
     * second, paid, call).
     */
    internal fun withActivityType(activityType: ActivityType): RouteState? =
        if (isActivityTypeLocked || selectedActivityType == activityType) {
            null
        } else {
            copy(
                selectedActivityType = activityType,
                generatedRoute = generatedRoute.takeIf { isRepeatedRoute },
                generationError = null
            )
        }

    /**
     * The panel's content by the directions call, the points and the route (`design/route/spec.md`); not by the type
     * (D8).
     */
    val planPhase: PlanPhase
        get() = when {
            isLoading -> PlanPhase.Generating
            generatedRoute != null -> PlanPhase.Routed
            generationError != null -> PlanPhase.Failed
            waypoints.isEmpty() -> PlanPhase.Empty
            waypoints.size < MIN_WAYPOINTS -> PlanPhase.Placing
            else -> PlanPhase.Ready
        }

    /** The points a route needs: Generate is enabled from this count on, and `route.placing` counts up to it. */
    val requiredWaypoints: Int
        get() = MIN_WAYPOINTS

    /** The plan as stored; null while no type is chosen, because a plan with no type is not stored (O5). */
    internal fun toStoredDraft(): StoredRouteDraft? =
        selectedActivityType?.let { StoredRouteDraft(startPoint, waypoints, generatedRoute, it) }

    /** Waypoints or a route were planned from [startPoint], so a new current location does not replace it. */
    internal val isPlannedFromStart: Boolean
        get() = startPoint != null && (waypoints.isNotEmpty() || generatedRoute != null)

    /**
     * The generated route's coordinates, which the map draws as a polyline; empty without a route. Built once per
     * state (a stored property, not a getter), so a recomposition of the map does not map the route again.
     */
    val generatedRoutePath: List<Coordinates> = generatedRoute?.points.orEmpty().map { it.coordinates }

    val planPoints: List<Coordinates>
        get() = listOfNotNull(startPoint) + waypoints.map { it.coordinates } + generatedRoutePath

    /**
     * The dashed preview's points while no route exists: the start pin and the waypoints in order, back to the start
     * pin once a route can be generated (`design/route/spec.md#route.ready`); empty with a route or with fewer than two
     * points.
     */
    val previewPath: List<Coordinates> = when {
        generatedRoute != null -> emptyList()
        else -> {
            val path = listOfNotNull(startPoint) + waypoints.map { it.coordinates }
            val closed = if (startPoint != null && waypoints.size >= MIN_WAYPOINTS) path + startPoint else path
            if (closed.size < 2) emptyList() else closed
        }
    }

    private companion object {
        const val MIN_WAYPOINTS = 3
    }
}

/** What the panel shows below the type selector, by the plan (`design/route/spec.md`, "States"). */
enum class PlanPhase {
    /** `route.empty-no-type`, `route.empty-type`: no point and no route. */
    Empty,

    /** `route.placing`: 1 or 2 points. */
    Placing,

    /** `route.ready`, `route.ready-no-type`: the points for a route, no route yet. */
    Ready,

    /** `route.generating`: the directions call runs; the points stay, a route that existed is cleared. */
    Generating,

    /** `route.routed`: a route exists. */
    Routed,

    /** `route.error-offline`: the directions call failed; the points and the dashed line stay. */
    Failed
}

/** A hint of the panel while no activity type is chosen (`design/route/spec.md`). */
enum class TypeHint {
    /** `route.empty-no-type`: no points yet. */
    ChooseToStart,

    /** `route.ready-no-type`: the points for a route are placed. */
    ChooseFirst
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
            LocationPermissionGranted,
            LocationPermissionRefused,
            LocationSettingsClicked,
            ScreenResumed,
            ScreenShown,
            ScreenHidden,
            RepeatedRouteFitted -> false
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
    data object LocationPermissionGranted : LocationPermissionAction

    /** The system refused location after the disclosure. */
    data object LocationPermissionRefused : LocationPermissionAction

    /** Settings of the permission banner. */
    data object LocationSettingsClicked : LocationPermissionAction

    /** The screen is in the foreground again (back from the system settings, for one). */
    data object ScreenResumed : LocationPermissionAction

    /** The screen is visible: opened, or back from another tab, from Tracking or from the background. */
    data object ScreenShown : RepeatRouteAction

    /** The screen is no longer visible. */
    data object ScreenHidden : RepeatRouteAction

    /** The camera has shown the whole repeated route. */
    data object RepeatedRouteFitted : RepeatRouteAction
}

sealed interface RouteEvent {
    data object RequestLocationPermission : RouteEvent
    /** An error that is not the plan's (the location, the profile): a snackbar. A failed directions call is state. */
    data class ShowError(val error: RouteUiError) : RouteEvent
    data object RequestUserProfile : RouteEvent

    /** Open the app's details page in the system settings, where the user can allow location. */
    data object OpenAppSettings : RouteEvent
    data class NavigateToTracking(
        val startPoint: Coordinates,
        val plannedRoutePoints: List<Coordinates>,
        val activityType: ActivityType
    ) : RouteEvent
}
