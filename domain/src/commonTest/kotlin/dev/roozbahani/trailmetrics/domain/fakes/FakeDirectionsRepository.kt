package dev.roozbahani.trailmetrics.domain.fakes

import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.Route
import dev.roozbahani.trailmetrics.domain.model.TravelMode
import dev.roozbahani.trailmetrics.domain.repository.DirectionsRepository

class FakeDirectionsRepository : DirectionsRepository {
    var closedRouteResult: Result<Route> =
        Result.failure(IllegalStateException("FakeDirectionsRepository: closedRouteResult not set"))
    val closedRouteRequests = mutableListOf<Pair<Coordinates, List<Coordinates>>>()
    val closedRouteTravelModes = mutableListOf<TravelMode>()

    override suspend fun getClosedRoute(
        startPoint: Coordinates,
        waypoints: List<Coordinates>,
        travelMode: TravelMode
    ): Result<Route> {
        closedRouteRequests += startPoint to waypoints
        closedRouteTravelModes += travelMode
        return closedRouteResult
    }
}
