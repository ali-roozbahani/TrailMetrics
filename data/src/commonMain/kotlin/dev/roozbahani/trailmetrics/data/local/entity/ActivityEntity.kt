package dev.roozbahani.trailmetrics.data.local.entity

import androidx.room3.ColumnInfo
import androidx.room3.Entity
import androidx.room3.Index
import androidx.room3.PrimaryKey
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates

/** Indexed on [startedAtEpochMillis], which the History list sorts by (version 7, `tm-robustness` P5). */
@Entity(tableName = "tbl_activities", indices = [Index(value = ["startedAtEpochMillis"])])
data class ActivityEntity(
    @PrimaryKey(autoGenerate = true) val id: Long = 0,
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
     * Where each segment of [actualPath] after the first begins (`ActivityRecord.actualPathSegmentStarts`), as a JSON
     * list of indexes. An activity saved before version 6 has `[]`: one segment.
     */
    @ColumnInfo(defaultValue = "'[]'") val actualPathSegmentStarts: List<Int> = emptyList()
)
