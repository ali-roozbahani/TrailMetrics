package dev.roozbahani.trailmetrics.domain.model

/**
 * A session the manager ended by itself at the end of its planned route, with the finished totals and the
 * [finishedState] it ended in. A collector that takes the event later (the channel keeps it until one collects)
 * compares [finishedState] with the manager's current state: equal means this session is still the one shown; a
 * different `Finished` is another session's (one the user stopped after this one was cleared).
 */
data class SessionEndedByItself(
    val distanceMeters: Double,
    val elapsedMillis: Long,
    val finishedState: TrackingState.Finished
)
