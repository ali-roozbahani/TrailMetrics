package dev.roozbahani.trailmetrics.data.fakes

import dev.roozbahani.trailmetrics.domain.model.ActivityRecord
import dev.roozbahani.trailmetrics.domain.model.ActivitySummary
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.model.Route
import dev.roozbahani.trailmetrics.domain.model.TravelMode
import dev.roozbahani.trailmetrics.domain.model.toSummary
import dev.roozbahani.trailmetrics.domain.repository.ActivityHistoryRepository
import dev.roozbahani.trailmetrics.domain.repository.DirectionsRepository
import dev.roozbahani.trailmetrics.domain.repository.LocationRepository
import dev.roozbahani.trailmetrics.domain.tracking.StoredTrackingSession
import dev.roozbahani.trailmetrics.domain.tracking.TrackingServiceLauncher
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionStore
import dev.roozbahani.trailmetrics.domain.util.Clock
import dev.roozbahani.trailmetrics.domain.util.Logger
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.map

/*
 * Hand-written fakes of the domain interfaces that the host tests of `data` build real classes on (the domain's own
 * commonTest fakes are not visible here).
 */

/** Answers [getCurrentLocation] with [current]; [emit] feeds [observeLocationUpdates]. */
class FakeLocationRepository(
    private val current: Result<Coordinates> = Result.success(Coordinates(52.52, 13.405))
) : LocationRepository {
    private val updates = MutableSharedFlow<LocationUpdate>(extraBufferCapacity = 64)
    override suspend fun getCurrentLocation(): Result<Coordinates> = current
    override fun observeLocationUpdates(): Flow<LocationUpdate> = updates

    /** How many collections of [observeLocationUpdates] run now. */
    val activeUpdateCollectors: Int get() = updates.subscriptionCount.value

    fun emit(update: LocationUpdate) = check(updates.tryEmit(update)) { "buffer is full" }
}

class FakeTrackingServiceLauncher : TrackingServiceLauncher {
    var starts = 0
        private set
    var stops = 0
        private set

    override fun start() {
        starts++
    }

    override fun stop() {
        stops++
    }
}

/** Keeps one session in memory; [loadFailure], when set, is thrown by [load]. */
class FakeTrackingSessionStore(
    var stored: StoredTrackingSession? = null,
    var loadFailure: Exception? = null
) : TrackingSessionStore {
    override suspend fun save(session: StoredTrackingSession) {
        stored = session
    }

    override suspend fun load(): StoredTrackingSession? {
        loadFailure?.let { throw it }
        return stored
    }

    override suspend fun clear() {
        stored = null
    }
}

/** A clock that stands still at the given times. */
class FakeClock(private val now: Long = 0L, private val elapsed: Long = 0L) : Clock {
    override fun nowMillis(): Long = now
    override fun elapsedRealtimeMillis(): Long = elapsed
}

class FakeLogger : Logger {
    val debugMessages = mutableListOf<String>()
    val errorMessages = mutableListOf<String>()

    override fun debug(tag: String, message: String) {
        debugMessages += message
    }

    override fun error(tag: String, message: String) {
        errorMessages += message
    }
}

/** Fails every call: only the wiring of a use case on it is tested. */
class FakeDirectionsRepository : DirectionsRepository {
    override suspend fun getClosedRoute(
        startPoint: Coordinates,
        waypoints: List<Coordinates>,
        travelMode: TravelMode
    ): Result<Route> = Result.failure(IllegalStateException("not used"))
}

/** Holds the activities in a flow; saving appends one with the next id. */
class FakeActivityHistoryRepository : ActivityHistoryRepository {
    val activities = MutableStateFlow<List<ActivityRecord>>(emptyList())

    override suspend fun saveActivity(activity: ActivityRecord): Long {
        val id = activities.value.size + 1L
        activities.value += activity
        return id
    }

    override fun observeActivities(): Flow<List<ActivitySummary>> =
        activities.map { records -> records.map { it.toSummary() } }

    override suspend fun getActivity(id: Long): ActivityRecord? = activities.value.getOrNull((id - 1).toInt())

    override suspend fun deleteActivity(id: Long) = Unit
}
