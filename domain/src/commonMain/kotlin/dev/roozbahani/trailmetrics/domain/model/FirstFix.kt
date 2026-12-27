package dev.roozbahani.trailmetrics.domain.model

/**
 * True while a [TrackingState.Tracking] session has no location yet but the point it was started at. The recorded time
 * starts at that first fix. Derived from the path, so it also holds for a session that was paused, or restored, before
 * its first fix and then resumed; while Paused it is false, because nothing is waited for.
 */
fun TrackingState.isWaitingForFirstFix(): Boolean = when (this) {
    is TrackingState.Tracking -> !metrics.hasFix()
    TrackingState.Idle, is TrackingState.Paused, is TrackingState.Finished -> false
}

/** The first point of the path is where the session was started, not a fix of it. */
internal fun TrackingMetrics.hasFix(): Boolean = path.size > 1
