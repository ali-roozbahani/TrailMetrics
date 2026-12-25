package dev.roozbahani.trailmetrics.domain.tracking

import dev.roozbahani.trailmetrics.domain.model.TrackingState
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.getAndUpdate
import kotlinx.coroutines.flow.update

/**
 * Stop was pressed and the user has not answered yet. [wasRecording] says whether the session was recording then, so
 * whether closing the request without an answer records on.
 */
data class StopRequest(val wasRecording: Boolean)

/**
 * The open [StopRequest] of [TrackingSessionManager]. It belongs to a Paused session: whoever changes the session's
 * state calls [closeUnlessPaused] after the change, and [open] checks the state again after it opened. So whichever
 * of the two comes last on two threads, no request stays open over a session that is not Paused.
 */
internal class StopRequestHolder(private val state: StateFlow<TrackingState>) {
    private val _current = MutableStateFlow<StopRequest?>(null)
    val current: StateFlow<StopRequest?> = _current.asStateFlow()

    /** Opens a request over a Paused session. One that is already open never loses its [StopRequest.wasRecording]. */
    fun open(wasRecording: Boolean) {
        if (state.value !is TrackingState.Paused) return
        _current.update { open -> StopRequest(wasRecording || open?.wasRecording == true) }
        closeUnlessPaused()
    }

    /** Returns the request it closed, or null when none was open; two callers never both get the same request. */
    fun close(): StopRequest? = _current.getAndUpdate { null }

    fun closeUnlessPaused() {
        if (state.value !is TrackingState.Paused) _current.value = null
    }
}
