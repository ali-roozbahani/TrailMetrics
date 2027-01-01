package dev.roozbahani.trailmetrics.domain.tracking

import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.model.isWaitingForFirstFix
import kotlin.coroutines.cancellation.CancellationException

/**
 * Pause of the notification or the Live Activity. Such a button can be older than the session's state, so it does
 * nothing unless the session records, and nothing while the first fix is waited for, where Pause is not offered.
 */
fun TrackingSessionManager.pauseFromNotification() {
    val state = currentState.value
    if (state is TrackingState.Tracking && !state.isWaitingForFirstFix()) pause()
}

/**
 * Resume of the notification or the Live Activity: [TrackingSessionManager.resume], which also closes an open stop
 * request, for a Paused session only and not while it is being saved ([TrackingSessionManager.sessionSave]).
 * `resume()` itself starts the location updates whatever the state is.
 */
fun TrackingSessionManager.resumeFromNotification() {
    if (currentState.value is TrackingState.Paused && !sessionSave.isRunning.value) resume()
}

/**
 * [resumeFromNotification], also in a process the system has just launched for the button, where the session is only
 * in the store: while Idle, [TrackingSessionManager.restore] runs first. With nothing stored it does nothing. A failing
 * load is thrown, and the stored session stays for the next try.
 */
@Throws(Exception::class, CancellationException::class)
suspend fun TrackingSessionManager.resumeLiveOrStoredFromNotification() {
    if (currentState.value is TrackingState.Idle) restore()
    resumeFromNotification()
}
