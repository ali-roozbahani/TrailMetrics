package dev.roozbahani.trailmetrics.domain.model

data class TrackingMetrics(
    val elapsedMillis: Long,
    val lastUpdateElapsedRealtimeMillis: Long,
    val distanceMeters: Double,
    val path: List<Coordinates>,
    /**
     * The speed of the last fix while [TrackingState.Tracking]; null while Paused and Finished ([pausedState],
     * [finishedState]).
     */
    val currentSpeedMetersPerSecond: Float? = null,
    /**
     * True from a Resume until the first location after it. That location is where the user is now,
     * not a step from the last point before the Pause, so it adds to the path but not to
     * [distanceMeters], and it begins a new segment ([pathSegmentStarts]). Not stored: a stored session
     * comes back Paused and a Resume sets it again.
     */
    val awaitingFirstFixAfterResume: Boolean = false,
    /**
     * The indexes of [path] where a segment begins, after the first one (which begins at 0): every Pause ends a
     * segment, and the first location after the Resume begins the next (owner decision of 2026-12-01). Nothing is
     * drawn between two segments. Empty: the whole path is one segment.
     */
    val pathSegmentStarts: List<Int> = emptyList()
) {
    /** [path] cut at [pathSegmentStarts]; never an empty segment. */
    val pathSegments: List<List<Coordinates>>
        get() = pathSegmentsOf(path, pathSegmentStarts)

    /** The segments a map draws: those of two or more points. */
    val pathSegmentsToDraw: List<List<Coordinates>>
        get() = pathSegments.drawable()

    val averageSpeedMetersPerSecond: Float?
        get() = if (elapsedMillis > 0) {
            (distanceMeters / (elapsedMillis / 1000.0)).toFloat()
        } else {
            null
        }
}
