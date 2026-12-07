package dev.roozbahani.trailmetrics.data.local.entity

import dev.roozbahani.trailmetrics.domain.model.ActivityType

/**
 * The columns of `tbl_activities` the History list reads (`ActivityDao.observeSummaries`): not the planned route and
 * the recorded path, whose JSON grows with the activity.
 */
data class ActivitySummaryRow(
    val id: Long,
    val activityType: ActivityType,
    val startedAtEpochMillis: Long,
    val distanceMeters: Double,
    val durationMillis: Long,
    val calories: Double?,
    val snapshotFilePath: String?
)
