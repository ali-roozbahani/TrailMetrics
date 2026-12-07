package dev.roozbahani.trailmetrics.domain.fakes

import dev.roozbahani.trailmetrics.domain.model.ActivityRecord
import dev.roozbahani.trailmetrics.domain.model.ActivitySummary
import dev.roozbahani.trailmetrics.domain.model.toSummary
import dev.roozbahani.trailmetrics.domain.repository.ActivityHistoryRepository
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flowOf

class FakeActivityHistoryRepository : ActivityHistoryRepository {
    var nextSavedId: Long = 0L
    val savedActivities = mutableListOf<ActivityRecord>()

    /** What `observeActivities()` returns; by default one emission of the saved activities. */
    var activitiesFlow: Flow<List<ActivitySummary>>? = null

    /** When set, `observeActivities()` throws this when called, before returning any Flow. */
    var observeActivitiesCallFailure: Throwable? = null

    override suspend fun saveActivity(activity: ActivityRecord): Long {
        savedActivities += activity
        return nextSavedId
    }

    override fun observeActivities(): Flow<List<ActivitySummary>> {
        observeActivitiesCallFailure?.let { throw it }
        return activitiesFlow ?: flowOf(savedActivities.map { it.toSummary() })
    }

    override suspend fun getActivity(id: Long): ActivityRecord? = null

    override suspend fun deleteActivity(id: Long) {
        // not exercised by current tests
    }
}
