package dev.roozbahani.trailmetrics.core.testing

import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.model.RouteError
import dev.roozbahani.trailmetrics.domain.repository.LocationRepository
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.flowOf

/**
 * [getCurrentLocation] returns [currentLocationResult] and fails if it was never set.
 * [observeLocationUpdates] emits whatever is passed to [emit].
 */
class FakeLocationRepository(
    var currentLocationResult: Result<Coordinates>? = null
) : LocationRepository {
    private val updates = MutableSharedFlow<LocationUpdate>(extraBufferCapacity = UPDATE_BUFFER)

    var getCurrentLocationCalls: Int = 0
        private set

    override suspend fun getCurrentLocation(): Result<Coordinates> {
        getCurrentLocationCalls++
        return checkNotNull(currentLocationResult) { "currentLocationResult was not set" }
    }

    var observeLocationUpdatesCalls: Int = 0
        private set

    /** How many collections of [observeLocationUpdates] run now. */
    val activeUpdateCollectors: Int
        get() = updates.subscriptionCount.value

    /** When set, [observeLocationUpdates] sends only that no location comes, and why (the permission is off). */
    var updatesUnavailableReason: RouteError? = null

    override fun observeLocationUpdates(): Flow<LocationUpdate> {
        observeLocationUpdatesCalls++
        val reason = updatesUnavailableReason ?: return updates
        return flowOf(LocationUpdate.Unavailable(reason))
    }

    fun emit(update: LocationUpdate) {
        check(updates.tryEmit(update)) { "location update buffer is full" }
    }

    private companion object {
        const val UPDATE_BUFFER = 64
    }
}
