package dev.roozbahani.trailmetrics.data.directions

import dev.roozbahani.trailmetrics.data.common.GOOGLE_API_STATUS_OK
import dev.roozbahani.trailmetrics.data.common.GOOGLE_API_STATUS_ZERO_RESULTS
import dev.roozbahani.trailmetrics.data.common.isTransportFailure
import dev.roozbahani.trailmetrics.data.common.safeApiCall
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.Route
import dev.roozbahani.trailmetrics.domain.model.RouteError
import dev.roozbahani.trailmetrics.domain.model.TravelMode
import dev.roozbahani.trailmetrics.domain.repository.DirectionsRepository
import io.ktor.client.HttpClient
import io.ktor.client.call.body
import io.ktor.client.request.get
import io.ktor.client.request.parameter

class DirectionsRepositoryImpl(
    private val httpClient: HttpClient,
    private val apiKey: String
) : DirectionsRepository {

    override suspend fun getClosedRoute(
        startPoint: Coordinates,
        waypoints: List<Coordinates>,
        travelMode: TravelMode
    ): Result<Route> {
        // ZERO_RESULTS is an answer, not a failure: the service found no route through the points for this mode.
        val result: Result<DirectionsResponseDto> = safeApiCall(acceptedStatuses = ACCEPTED_STATUSES) {
            httpClient.get(BASE_URL) {
                parameter("origin", "${startPoint.latitude},${startPoint.longitude}")
                parameter("destination", "${startPoint.latitude},${startPoint.longitude}")
                parameter("waypoints", waypoints.joinToString("|") { "${it.latitude},${it.longitude}" })
                parameter("mode", travelMode.apiValue)
                parameter("key", apiKey)
            }.body()
        }

        return result.fold(
            onSuccess = { response ->
                val route = response.routes.firstOrNull()
                    ?: return Result.failure(RouteError.NoRouteFound(travelMode))

                val totalDistanceMeters = route.legs.sumOf { it.distance.value }
                // safeApiCall only covers the request; a malformed polyline must fail the same way.
                val points = try {
                    decodePolyline(route.overviewPolyline.points)
                } catch (e: IllegalArgumentException) {
                    return Result.failure(RouteError.DirectionsApiError(e))
                }

                Result.success(
                    Route(
                        points = points,
                        distanceMeters = totalDistanceMeters.toDouble()
                    )
                )
            },
            onFailure = { failure ->
                // The client already retried a transport failure (installNetworkPolicy): what is left is offline.
                // safeApiCall rethrows every cancellation, so only a plain timeout or connection failure gets here.
                val error = if (failure.isTransportFailure()) {
                    RouteError.NoConnection(failure)
                } else {
                    RouteError.DirectionsApiError(failure)
                }
                Result.failure(error)
            }
        )
    }

    private val TravelMode.apiValue: String
        get() = when (this) {
            TravelMode.Walking -> "walking"
            TravelMode.Bicycling -> "bicycling"
        }

    private companion object {
        const val BASE_URL = "https://maps.googleapis.com/maps/api/directions/json"
        val ACCEPTED_STATUSES = setOf(GOOGLE_API_STATUS_OK, GOOGLE_API_STATUS_ZERO_RESULTS)
    }
}
