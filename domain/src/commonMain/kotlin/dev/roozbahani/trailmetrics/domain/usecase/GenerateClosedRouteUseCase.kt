package dev.roozbahani.trailmetrics.domain.usecase

import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Route
import dev.roozbahani.trailmetrics.domain.model.RouteDraft
import dev.roozbahani.trailmetrics.domain.model.RouteError
import dev.roozbahani.trailmetrics.domain.model.travelMode
import dev.roozbahani.trailmetrics.domain.repository.DirectionsRepository
import kotlin.coroutines.cancellation.CancellationException

class GenerateClosedRouteUseCase(
    private val directionsRepository: DirectionsRepository
) {
    @Throws(RouteError::class, CancellationException::class)
    suspend operator fun invoke(draft: RouteDraft, activityType: ActivityType): Route {
        if (draft.waypoints.size < MIN_WAYPOINTS) {
            throw RouteError.InsufficientWaypoints(
                required = MIN_WAYPOINTS,
                actual = draft.waypoints.size
            )
        }

        return directionsRepository.getClosedRoute(
            startPoint = draft.startPoint.coordinates,
            waypoints = draft.waypoints.map { it.coordinates },
            travelMode = activityType.travelMode
        ).getOrThrow()
    }

    private companion object {
        const val MIN_WAYPOINTS = 3
    }
}
