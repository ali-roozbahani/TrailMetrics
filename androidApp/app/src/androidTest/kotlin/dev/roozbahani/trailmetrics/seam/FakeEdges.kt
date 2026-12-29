package dev.roozbahani.trailmetrics.seam

import dev.roozbahani.trailmetrics.domain.model.ActivityRecord
import dev.roozbahani.trailmetrics.domain.model.ActivitySummary
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.model.Route
import dev.roozbahani.trailmetrics.domain.model.RoutePoint
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.model.TravelMode
import dev.roozbahani.trailmetrics.domain.model.toSummary
import dev.roozbahani.trailmetrics.domain.repository.ActivityHistoryRepository
import dev.roozbahani.trailmetrics.domain.repository.CompassRepository
import dev.roozbahani.trailmetrics.domain.repository.DirectionsRepository
import dev.roozbahani.trailmetrics.domain.repository.LocationRepository
import dev.roozbahani.trailmetrics.domain.route.RouteDraftStore
import dev.roozbahani.trailmetrics.domain.route.StoredRouteDraft
import dev.roozbahani.trailmetrics.domain.tracking.StoredTrackingSession
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionStore
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update
import org.koin.core.module.Module
import org.koin.dsl.module

/**
 * The edges of the app's graph that a UI-test flow replaces: the device's location and compass, the directions service
 * and the storage. Everything else of the graph (use cases, `TrackingSessionManager`, ViewModels, navigation) stays
 * real. Each fake is hand-written (`tm-testing`), keeps its state in memory, uses no clock and no delay, and touches
 * neither the network nor the device's Room database.
 */
class FakeEdges(seededActivities: List<ActivityRecord>) {
    val location = FakeLocationRepository()
    val directions = FakeDirectionsRepository()
    val activityHistory = InMemoryActivityHistoryRepository(seededActivities)
    val trackingSessionStore = InMemoryTrackingSessionStore()
    val routeDraftStore = InMemoryRouteDraftStore()

    /** Overrides the same types that `data`'s modules bind (`initKoin`); loaded after them, so these win. */
    val module: Module = module {
        single<LocationRepository> { location }
        single<CompassRepository> { NoCompassRepository() }
        single<DirectionsRepository> { directions }
        single<ActivityHistoryRepository> { activityHistory }
        single<TrackingSessionStore> { trackingSessionStore }
        single<RouteDraftStore> { routeDraftStore }
    }
}

/** A fixed current location; the update stream stays open and sends a fix only when a test calls [send]. */
class FakeLocationRepository(
    private val currentLocation: Coordinates = DEFAULT_LOCATION
) : LocationRepository {
    private val updates = MutableSharedFlow<LocationUpdate>(extraBufferCapacity = UPDATE_BUFFER)

    override suspend fun getCurrentLocation(): Result<Coordinates> = Result.success(currentLocation)

    override fun observeLocationUpdates(): Flow<LocationUpdate> = updates

    fun send(update: LocationUpdate): Boolean = updates.tryEmit(update)

    companion object {
        val DEFAULT_LOCATION = Coordinates(47.0, 8.0)
        private const val UPDATE_BUFFER = 16
    }
}

/** A device without a compass, so that the emulator's sensors do not turn the map of a test. */
class NoCompassRepository : CompassRepository {
    override fun observeHeading(near: Coordinates): Flow<Double?> = MutableStateFlow(null)
}

/** A closed route for any request: the start, the waypoints in order and the start again. */
class FakeDirectionsRepository : DirectionsRepository {
    override suspend fun getClosedRoute(
        startPoint: Coordinates,
        waypoints: List<Coordinates>,
        travelMode: TravelMode
    ): Result<Route> {
        val points = (listOf(startPoint) + waypoints + startPoint).mapIndexed { index, coordinates ->
            RoutePoint(coordinates, index)
        }
        return Result.success(Route(points = points, distanceMeters = ROUTE_DISTANCE_METERS))
    }

    private companion object {
        const val ROUTE_DISTANCE_METERS = 1_000.0
    }
}

/** The activity history in memory, seeded with [seeded]; the list is newest start first, as the real one. */
class InMemoryActivityHistoryRepository(seeded: List<ActivityRecord>) : ActivityHistoryRepository {
    private val activities = MutableStateFlow(seeded)

    override suspend fun saveActivity(activity: ActivityRecord): Long {
        var savedId = 0L
        activities.update { current ->
            savedId = (current.maxOfOrNull { it.id } ?: 0L) + 1
            current + activity.copy(id = savedId)
        }
        return savedId
    }

    override fun observeActivities(): Flow<List<ActivitySummary>> =
        activities.map { list -> list.sortedByDescending { it.startedAtEpochMillis }.map { it.toSummary() } }

    override suspend fun getActivity(id: Long): ActivityRecord? = activities.value.firstOrNull { it.id == id }

    override suspend fun deleteActivity(id: Long) {
        activities.update { current -> current.filterNot { it.id == id } }
    }
}

/** No stored tracking session at start; keeps the one it is given, and ignores an Idle one, as the real store. */
class InMemoryTrackingSessionStore : TrackingSessionStore {
    private val stored = MutableStateFlow<StoredTrackingSession?>(null)

    override suspend fun save(session: StoredTrackingSession) {
        if (session.state is TrackingState.Idle) return
        stored.value = session
    }

    override suspend fun load(): StoredTrackingSession? = stored.value

    override suspend fun clear() {
        stored.value = null
    }
}

/** No stored route plan at start; an empty draft clears it, as the real store does. */
class InMemoryRouteDraftStore : RouteDraftStore {
    private val stored = MutableStateFlow<StoredRouteDraft?>(null)

    override suspend fun save(draft: StoredRouteDraft) {
        stored.value = draft.takeUnless { it.isEmpty }
    }

    override suspend fun load(): StoredRouteDraft? = stored.value

    override suspend fun clear() {
        stored.value = null
    }
}
