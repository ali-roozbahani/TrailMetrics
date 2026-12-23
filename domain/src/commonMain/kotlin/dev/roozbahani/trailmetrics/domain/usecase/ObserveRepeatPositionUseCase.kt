package dev.roozbahani.trailmetrics.domain.usecase

import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.model.RouteError
import dev.roozbahani.trailmetrics.domain.repository.LocationRepository
import dev.roozbahani.trailmetrics.domain.route.RepeatPosition
import dev.roozbahani.trailmetrics.domain.route.nearestPointOnLine
import dev.roozbahani.trailmetrics.domain.util.Logger
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.emitAll
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.mapNotNull
import kotlin.coroutines.cancellation.CancellationException

private const val MAX_START_DISTANCE_METERS = 200.0

/**
 * Follows the user's position relative to a repeated line. The location is read only while the flow is collected, so a
 * screen collects it only while it is visible; each collection begins with [RepeatPosition.Locating].
 *
 * The flow never fails (Swift iterates it, see [ObserveActivitiesUseCase]): a location stream that breaks is logged and
 * the position becomes [RepeatPosition.Locating], which keeps Start disabled.
 */
class ObserveRepeatPositionUseCase(
    private val locationRepository: LocationRepository,
    private val logger: Logger,
    private val defaultDispatcher: CoroutineDispatcher
) {
    operator fun invoke(line: List<Coordinates>): Flow<RepeatPosition> =
        flow {
            emit(RepeatPosition.Locating)
            emitAll(locationRepository.observeLocationUpdates().mapNotNull { it.toPosition(line) })
        }.catch { cause ->
            if (cause !is Exception || cause is CancellationException) throw cause
            logger.error(TAG, "Observing the location for a repeated route failed: ${cause::class.simpleName}")
            emit(RepeatPosition.Locating)
        }.flowOn(defaultDispatcher)

    /** Null when the update says nothing new: a fix that is missing for a moment keeps the last position. */
    private fun LocationUpdate.toPosition(line: List<Coordinates>): RepeatPosition? = when (this) {
        is LocationUpdate.Success -> {
            val distance = nearestPointOnLine(line, coordinates)?.distanceMeters
            if (distance != null && distance <= MAX_START_DISTANCE_METERS) {
                RepeatPosition.Near(coordinates)
            } else {
                RepeatPosition.TooFar(coordinates)
            }
        }
        is LocationUpdate.Unavailable -> when (reason) {
            is RouteError.MissingLocationPermission -> RepeatPosition.PermissionOff
            is RouteError.LocationUnavailable,
            is RouteError.InsufficientWaypoints,
            is RouteError.DirectionsApiError,
            is RouteError.NoRouteFound,
            is RouteError.NoConnection -> null
        }
    }

    private companion object {
        const val TAG = "ObserveRepeatPosition"
    }
}
