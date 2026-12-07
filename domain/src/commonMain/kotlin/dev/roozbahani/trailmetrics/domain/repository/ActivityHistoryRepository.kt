package dev.roozbahani.trailmetrics.domain.repository

import dev.roozbahani.trailmetrics.domain.model.ActivityRecord
import dev.roozbahani.trailmetrics.domain.model.ActivitySummary
import kotlinx.coroutines.flow.Flow
import kotlin.coroutines.cancellation.CancellationException

interface ActivityHistoryRepository {
    @Throws(Exception::class, CancellationException::class)
    suspend fun saveActivity(activity: ActivityRecord): Long

    /** The History list, newest start first: each activity's [ActivitySummary], never its paths. */
    fun observeActivities(): Flow<List<ActivitySummary>>

    @Throws(Exception::class, CancellationException::class)
    suspend fun getActivity(id: Long): ActivityRecord?

    @Throws(Exception::class, CancellationException::class)
    suspend fun deleteActivity(id: Long)
}
