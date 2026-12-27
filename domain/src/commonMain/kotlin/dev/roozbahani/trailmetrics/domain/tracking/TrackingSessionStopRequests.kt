package dev.roozbahani.trailmetrics.domain.tracking

import dev.roozbahani.trailmetrics.domain.model.TrackingState
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.withContext
import kotlin.coroutines.cancellation.CancellationException

/**
 * Stop was pressed: pauses the session as [TrackingSessionManager.pause] does, then opens
 * [TrackingSessionManager.stopRequest]. The stored session stays. Does nothing while Idle or Finished, and leaves a
 * request that is already open as it is.
 */
fun TrackingSessionManager.requestStop() {
    val wasRecording = when (currentState.value) {
        TrackingState.Idle, is TrackingState.Finished -> return
        is TrackingState.Tracking -> true
        is TrackingState.Paused -> false
    }
    pause()
    stopRequests.open(wasRecording)
}

/**
 * Closes the open request without an answer, and records on as [TrackingSessionManager.resume] does when the session
 * was recording at the Stop. Without an open request it does nothing.
 */
fun TrackingSessionManager.closeStopRequest() {
    val closed = stopRequests.close() ?: return
    if (closed.wasRecording) resume()
}

/**
 * [requestStop], also in a process the system has just launched for the Stop, where the session is only in the store:
 * while Idle, [TrackingSessionManager.restore] runs first. The restored session is Paused, so its request has
 * [StopRequest.wasRecording] false. With nothing stored it does nothing. A failing load is thrown, and the stored
 * session stays for the next try.
 */
@Throws(Exception::class, CancellationException::class)
suspend fun TrackingSessionManager.requestStopLiveOrStored() {
    if (currentState.value is TrackingState.Idle) restore()
    requestStop()
}

/**
 * Ends a session whose activity was saved. As [TrackingSessionManager.clearSession], but it takes a Paused session to
 * Idle too, straight and never through Finished, and ends what [TrackingSessionManager.stop] ends for a live session.
 * A Tracking session is not touched, in memory or in the store. Not cancelled with the caller: a session that stayed
 * stored after its activity was saved would be offered, and could be saved, a second time.
 */
suspend fun TrackingSessionManager.clearSavedSession() {
    withContext(NonCancellable) { clearStoredSession(endsPaused = true) }
}
