package dev.roozbahani.trailmetrics.domain.tracking

import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.util.Logger
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlin.coroutines.cancellation.CancellationException

/** Saves the states of [TrackingSessionManager]'s session, and holds the lock that every use of the store takes. */
internal class SessionSaver(
    private val store: TrackingSessionStore,
    private val currentState: StateFlow<TrackingState>,
    private val sessionDetails: StateFlow<SessionDetails?>,
    private val unsavedSessionWarning: UnsavedSessionWarning,
    private val logger: Logger
) {
    /** Serializes the store's reads and writes, and guards [clearedState]. Not reentrant. */
    val storeMutex = Mutex()

    /**
     * The state that was current when the stored session was cleared: a save of it that is still pending must not
     * bring the cleared session back.
     */
    var clearedState: TrackingState? = null

    suspend fun persist(state: TrackingState) {
        if (state is TrackingState.Idle) return
        try {
            storeMutex.withLock {
                // A state that is no longer current is not written: the collector saves the current one next, and
                // an older one it held while a discard cleared the store would bring the session back.
                if (state != clearedState && state == currentState.value) {
                    store.save(storedSession(state, sessionDetails.value))
                }
            }
        } catch (e: CancellationException) {
            throw e
        } catch (expected: Exception) {
            // Tracking goes on and the next state is saved again; the user is told once per session that the
            // recording may not be saved ([unsavedSessionWarning]).
            logger.debug(TAG, "Saving the session failed: ${expected::class.simpleName}")
            unsavedSessionWarning.onSaveFailed()
        }
    }

    private fun storedSession(state: TrackingState, details: SessionDetails?) = StoredTrackingSession(
        state,
        details?.activityType,
        details?.startedAtEpochMillis,
        details?.plannedRoute.orEmpty()
    )

    private companion object {
        const val TAG = "TrackingSessionManager"
    }
}
