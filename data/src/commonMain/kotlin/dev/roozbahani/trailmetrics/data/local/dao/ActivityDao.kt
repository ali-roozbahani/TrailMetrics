package dev.roozbahani.trailmetrics.data.local.dao

import androidx.room3.Dao
import androidx.room3.Insert
import androidx.room3.Query
import dev.roozbahani.trailmetrics.data.local.entity.ActivityEntity
import dev.roozbahani.trailmetrics.data.local.entity.ActivitySummaryRow
import kotlinx.coroutines.flow.Flow

@Dao
interface ActivityDao {

    @Insert
    suspend fun insert(activity: ActivityEntity): Long

    /** The History list, newest start first, through the index on the sorted column; the paths are not read. */
    @Query(
        "SELECT id, activityType, startedAtEpochMillis, distanceMeters, durationMillis, calories, snapshotFilePath " +
            "FROM tbl_activities ORDER BY startedAtEpochMillis DESC"
    )
    fun observeSummaries(): Flow<List<ActivitySummaryRow>>

    @Query("SELECT * FROM tbl_activities WHERE id = :id")
    suspend fun getById(id: Long): ActivityEntity?

    @Query("DELETE FROM tbl_activities WHERE id = :id")
    suspend fun delete(id: Long)
}
