package dev.roozbahani.trailmetrics.domain.model

/**
 * What the History list shows of a saved activity: the columns of its row, without the planned route and the recorded
 * path, which only the Details screen reads ([ActivityRecord], `ActivityHistoryRepository.getActivity`). The list reads
 * these alone, so its cost does not grow with the length of the paths (`tm-robustness` P5).
 */
data class ActivitySummary(
    val id: Long,
    val activityType: ActivityType,
    val startedAtEpochMillis: Long,
    val distanceMeters: Double,
    val durationMillis: Long,
    val calories: Double?,
    val snapshotFilePath: String?
)

/** The list row of this activity. */
fun ActivityRecord.toSummary(): ActivitySummary = ActivitySummary(
    id = id,
    activityType = activityType,
    startedAtEpochMillis = startedAtEpochMillis,
    distanceMeters = distanceMeters,
    durationMillis = durationMillis,
    calories = calories,
    snapshotFilePath = snapshotFilePath
)
