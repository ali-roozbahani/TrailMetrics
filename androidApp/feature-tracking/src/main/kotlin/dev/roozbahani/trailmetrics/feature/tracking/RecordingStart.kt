package dev.roozbahani.trailmetrics.feature.tracking

import androidx.lifecycle.SavedStateHandle
import dev.roozbahani.trailmetrics.domain.model.RouteError
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.model.isWaitingForFirstFix
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import dev.roozbahani.trailmetrics.domain.tracking.clearSavedSession
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine

/** Why a screen that was opened to record holds no session (`design/tracking/spec.md#tracking.not-started`). */
enum class NotStartedReason { PermissionRefused, LocationUnavailable, Failed }

/**
 * What [RecordingStart] tells the screen. [isDue]: ask for location and start, once. [isSessionGone]: the session
 * this screen showed was ended by something else, so the screen is left.
 */
internal data class RecordingStartStatus(
    val isDue: Boolean,
    val notStartedReason: NotStartedReason?,
    val isSessionGone: Boolean
)

/**
 * Whether the Tracking screen starts a recording by itself: once, on a screen opened with nothing held or stored. The
 * marks are in [savedState]: a screen that Android builds again, also in a new process, never starts one, and it
 * still knows why none runs. Used on the main thread only.
 */
internal class RecordingStart(
    private val trackingSessionManager: TrackingSessionManager,
    private val savedState: SavedStateHandle
) {
    private val isRebuilt: Boolean = savedState[KEY_OPENED] ?: false
    private val isDue = MutableStateFlow(false)
    private val isSessionGone = MutableStateFlow(false)
    private val notStartedReason: StateFlow<NotStartedReason?> = savedState.getStateFlow(KEY_NOT_STARTED_REASON, null)

    val status: Flow<RecordingStartStatus> =
        combine(isDue, notStartedReason, isSessionGone, ::RecordingStartStatus)

    /**
     * The waiting session that [endEmptySession] is ending. The manager holds it as Paused until the store is cleared;
     * the screen goes on showing this one, so no Resume appears in between.
     */
    var endingSession: TrackingState.Tracking? = null
        private set

    /** False on a screen that is being left: a permission answered late must not start a session behind it. */
    val isAllowed: Boolean
        get() = !isSessionGone.value

    init {
        savedState[KEY_OPENED] = true
    }

    /** The stored session was read, or could not be: with [isReadFailed] one may be there, so only the user starts. */
    fun onStoredSessionRead(isReadFailed: Boolean) {
        when {
            trackingSessionManager.currentState.value !is TrackingState.Idle -> setNotStarted(null)
            isReadFailed -> setNotStarted(NotStartedReason.Failed)
            !isRebuilt -> isDue.value = true
            // Closed before its start was settled: it says so, and Start tries again.
            !hadSession() && notStartedReason.value == null -> setNotStarted(NotStartedReason.Failed)
        }
    }

    /** The user was asked for location. Until a session starts there is no permission, whatever closes the dialogs. */
    fun onLocationRequested() {
        isDue.value = false
        if (isAllowed && trackingSessionManager.currentState.value is TrackingState.Idle) {
            setNotStarted(NotStartedReason.PermissionRefused)
        }
    }

    fun onStarted() {
        endingSession = null
        isDue.value = false
        savedState[KEY_HAD_SESSION] = true
        setNotStarted(null)
    }

    /**
     * Called on every change of the session. With [isLeaving] the screen's own Save or Discard ended it and leaves
     * by itself. The manager's state is read here, not handed in: a value that was queued can be out of date.
     */
    fun onSessionChanged(isLeaving: Boolean) {
        if (trackingSessionManager.currentState.value !is TrackingState.Idle) {
            if (!hadSession()) savedState[KEY_HAD_SESSION] = true
        } else if (hadSession() && notStartedReason.value == null && !isLeaving) {
            isSessionGone.value = true
        }
    }

    /**
     * Ends a session that has no fix yet because of [issue], with nothing stored; returns false, and changes nothing,
     * for any other session.
     */
    suspend fun endEmptySession(issue: RouteError): Boolean {
        val waiting = trackingSessionManager.currentState.value as? TrackingState.Tracking
        if (waiting == null || !waiting.isWaitingForFirstFix()) return false
        endingSession = waiting
        // Paused first: it takes no more fixes, so a fix that came on another thread meanwhile is seen here for sure.
        trackingSessionManager.pause()
        val paused = trackingSessionManager.currentState.value as? TrackingState.Paused
        if (paused == null || !TrackingState.Tracking(paused.metrics).isWaitingForFirstFix()) {
            endingSession = null
            if (paused != null) trackingSessionManager.resume()
            return false
        }
        // Before the session ends, so its end is not taken for one that came from elsewhere.
        setNotStarted(issue.toNotStartedReason())
        trackingSessionManager.clearSavedSession()
        return true
    }

    private fun hadSession(): Boolean = savedState[KEY_HAD_SESSION] ?: false

    private fun setNotStarted(reason: NotStartedReason?) {
        savedState[KEY_NOT_STARTED_REASON] = reason
    }

    private companion object {
        const val KEY_OPENED = "recordingStart.opened"
        const val KEY_HAD_SESSION = "recordingStart.hadSession"
        const val KEY_NOT_STARTED_REASON = "recordingStart.notStartedReason"
    }
}

private fun RouteError.toNotStartedReason(): NotStartedReason = when (this) {
    is RouteError.MissingLocationPermission -> NotStartedReason.PermissionRefused
    is RouteError.LocationUnavailable -> NotStartedReason.LocationUnavailable
    is RouteError.NoConnection,
    is RouteError.InsufficientWaypoints,
    is RouteError.DirectionsApiError,
    is RouteError.NoRouteFound -> NotStartedReason.Failed
}
