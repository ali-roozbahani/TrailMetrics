package dev.roozbahani.trailmetrics.domain.repository

import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.Route
import dev.roozbahani.trailmetrics.domain.model.TravelMode

interface DirectionsRepository {
    suspend fun getClosedRoute(
        startPoint: Coordinates,
        waypoints: List<Coordinates>,
        travelMode: TravelMode
    ): Result<Route>
}
