package dev.roozbahani.trailmetrics.feature.route

import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.route.RepeatPosition
import dev.roozbahani.trailmetrics.domain.route.RepeatRouteRequests
import dev.roozbahani.trailmetrics.domain.route.RepeatedRoute
import dev.roozbahani.trailmetrics.domain.route.RouteDraftKeeper
import dev.roozbahani.trailmetrics.domain.usecase.ObserveRepeatPositionUseCase
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

/** What the screen tells [RouteViewModel] for a repeated route (`design/repeat-route/spec.md`). */
sealed interface RepeatRouteAction : RouteAction

/** Where a plan comes from that is not made on the map: the stored one, and the one Detail asks to repeat. */
class RoutePlanSources(
    val draftKeeper: RouteDraftKeeper,
    val repeatRouteRequests: RepeatRouteRequests,
    val observeRepeatPosition: ObserveRepeatPositionUseCase
)

/**
 * [RouteViewModel]'s handling of a repeated route: it shows the route Detail asked for, and keeps
 * [RouteState.repeatPosition] up to date while such a route is shown and the screen is visible. At any other time no
 * location is read and the position is [RepeatPosition.Locating], never an old one.
 */
internal class RepeatRouteActions(
    private val state: MutableStateFlow<RouteState>,
    private val scope: CoroutineScope,
    private val planSources: RoutePlanSources,
    private val cancelGeneration: () -> Unit
) {
    private var positionJob: Job? = null
    private var isScreenShown = false

    /** For as long as [scope] lives: the Route tab's ViewModel can be older than the request or be created after it. */
    fun showRequestedRoutes() {
        val requests = planSources.repeatRouteRequests
        scope.launch {
            requests.pending.collect { requested ->
                if (requested != null && requests.take(requested)) show(requested)
            }
        }
    }

    fun onAction(action: RepeatRouteAction) {
        when (action) {
            RouteAction.ScreenShown -> {
                isScreenShown = true
                restartPosition()
            }
            RouteAction.ScreenHidden -> {
                isScreenShown = false
                restartPosition()
            }
            RouteAction.RepeatedRouteFitted -> state.update { it.copy(isRepeatedRouteFitNeeded = false) }
        }
    }

    /** The reading ends when the permission is off, so it starts again once that may have changed. */
    fun onLocationPermissionAction(action: LocationPermissionAction) {
        when (action) {
            RouteAction.LocationPermissionGranted -> restartPosition()
            RouteAction.ScreenResumed ->
                if (state.value.repeatPosition == RepeatPosition.PermissionOff) restartPosition()
            RouteAction.LocationPermissionRefused,
            RouteAction.LocationSettingsClicked -> Unit
        }
    }

    /** Forgets the position and reads it again for the route that is shown now; reads nothing without one. */
    fun restartPosition() {
        positionJob?.cancel()
        state.update { it.copy(repeatPosition = RepeatPosition.Locating) }
        val current = state.value
        if (!isScreenShown || !current.isRepeatedRoute) return
        positionJob = scope.launch {
            planSources.observeRepeatPosition(current.generatedRoutePath).collect { position ->
                state.update { it.withRepeatPosition(position) }
            }
        }
    }

    /** Replaces the plan without a question (`design/repeat-route/spec.md`, "Owner decisions"). */
    private fun show(repeated: RepeatedRoute) {
        cancelGeneration()
        planSources.draftKeeper.onUserChange()
        state.update {
            it.copy(
                startPoint = repeated.route.points.firstOrNull()?.coordinates,
                waypoints = emptyList(),
                generatedRoute = repeated.route,
                selectedActivityType = repeated.activityType,
                isLoading = false,
                generationError = null,
                isRepeatedRouteFitNeeded = true
            )
        }
        planSources.draftKeeper.savePlan(state.value)
        restartPosition()
    }
}

/** A location that was read proves the permission, whatever the last answer to a request was. */
private fun RouteState.withRepeatPosition(position: RepeatPosition): RouteState = copy(
    repeatPosition = position,
    isLocationPermissionOff = isLocationPermissionOff && position.knownLocation == null
)

/** The current location the position was measured from; null while there is none. */
internal val RepeatPosition.knownLocation: Coordinates?
    get() = when (this) {
        is RepeatPosition.Near -> location
        is RepeatPosition.TooFar -> location
        RepeatPosition.Locating,
        RepeatPosition.PermissionOff -> null
    }

/** What the panel says under the figures of a repeated route while Start is disabled. */
internal enum class RepeatNotice {
    /** `repeat.too-far` */
    TooFar,

    /** `repeat.locating` */
    Locating
}

/** Null for a generated route, near the line, and while the permission banner says why Start is disabled. */
internal val RouteState.repeatNotice: RepeatNotice?
    get() = when {
        !isRepeatedRoute || isPermissionBannerShown -> null
        else -> when (repeatPosition) {
            RepeatPosition.Locating -> RepeatNotice.Locating
            is RepeatPosition.TooFar -> RepeatNotice.TooFar
            is RepeatPosition.Near,
            RepeatPosition.PermissionOff -> null
        }
    }
