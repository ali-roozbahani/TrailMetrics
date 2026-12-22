package dev.roozbahani.trailmetrics.feature.route

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.channels.SendChannel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

/** The actions of the location permission (`design/route/spec.md`, "Edge cases", O4). */
sealed interface LocationPermissionAction : RouteAction

/**
 * [RouteViewModel]'s handling of [LocationPermissionAction]: the system's answer after the disclosure, the Settings of
 * the panel's permission banner, and the screen's resume, after which the use site asks the system again (nothing is
 * cached: [RouteState.isLocationPermissionOff] is the last answer the screen shows, cleared once the location loads).
 * The resume also restarts the streak ([StreakObserver]), whatever the permission.
 */
internal class LocationPermissionActions(
    private val state: MutableStateFlow<RouteState>,
    private val events: SendChannel<RouteEvent>,
    private val scope: CoroutineScope,
    private val loadCurrentLocation: () -> Unit,
    private val restartStreak: () -> Unit
) {
    fun onAction(action: LocationPermissionAction) {
        when (action) {
            RouteAction.LocationPermissionGranted -> {
                state.update { it.copy(isLocationPermissionOff = false) }
                loadCurrentLocation()
            }
            // The system's answer after the disclosure: the panel's banner offers Settings.
            RouteAction.LocationPermissionRefused -> state.update { it.copy(isLocationPermissionOff = true) }
            RouteAction.LocationSettingsClicked -> scope.launch { events.send(RouteEvent.OpenAppSettings) }
            RouteAction.ScreenResumed -> {
                restartStreak()
                // Back from the settings, where the user may have allowed location.
                if (state.value.isLocationPermissionOff) loadCurrentLocation()
            }
        }
    }
}
