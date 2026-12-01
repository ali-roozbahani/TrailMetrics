package dev.roozbahani.trailmetrics.domain.model

data class ActivityRecord(
    val id: Long,
    val activityType: ActivityType,
    val startedAtEpochMillis: Long,
    val endedAtEpochMillis: Long,
    val distanceMeters: Double,
    val durationMillis: Long,
    val averageSpeedMetersPerSecond: Float?,
    val calories: Double?,
    val plannedRoutePoints: List<Coordinates>,
    val actualPath: List<Coordinates>,
    val snapshotFilePath: String?,
    /**
     * The indexes of [actualPath] where a segment begins after the first, as [TrackingMetrics.pathSegmentStarts].
     * Empty: one segment, as for every activity saved before segments were kept.
     */
    val actualPathSegmentStarts: List<Int> = emptyList()
) {
    /** [actualPath] cut at [actualPathSegmentStarts]; never an empty segment. */
    val actualPathSegments: List<List<Coordinates>>
        get() = pathSegmentsOf(actualPath, actualPathSegmentStarts)

    /** The segments a map draws: those of two or more points. */
    val actualPathSegmentsToDraw: List<List<Coordinates>>
        get() = actualPathSegments.drawable()
}
