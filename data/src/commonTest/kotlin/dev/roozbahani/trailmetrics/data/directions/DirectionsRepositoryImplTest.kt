package dev.roozbahani.trailmetrics.data.directions

import dev.roozbahani.trailmetrics.data.common.mockHttpClient
import dev.roozbahani.trailmetrics.data.common.respondJson
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.RouteError
import dev.roozbahani.trailmetrics.domain.model.TravelMode
import io.ktor.client.engine.mock.MockRequestHandler
import io.ktor.client.engine.mock.respond
import io.ktor.client.request.HttpRequestData
import io.ktor.http.HttpHeaders
import io.ktor.http.HttpStatusCode
import io.ktor.http.headersOf
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertIs
import kotlin.test.assertTrue

class DirectionsRepositoryImplTest {

    private val start = Coordinates(latitude = 38.5, longitude = -120.2)
    private val waypoints = listOf(Coordinates(latitude = 40.7, longitude = -120.95))

    @Test
    fun `valid polyline is decoded into the route points`() = runTest {
        val repository = repositoryRespondingWith(
            polyline = PolylineFixtures.REFERENCE,
            legDistances = listOf(1200, 800),
        )

        val route = repository.getClosedRoute(start, waypoints, TravelMode.Walking).getOrThrow()

        assertEquals(
            PolylineFixtures.REFERENCE_POINTS,
            route.points.map { it.coordinates.latitude to it.coordinates.longitude },
        )
        assertEquals(2000.0, route.distanceMeters)
    }

    @Test
    fun `truncated polyline returns DirectionsApiError`() = runTest {
        val repository = repositoryRespondingWith(polyline = PolylineFixtures.TRUNCATED)

        val result = repository.getClosedRoute(start, waypoints, TravelMode.Walking)

        assertTrue(result.isFailure)
        assertIs<RouteError.DirectionsApiError>(result.exceptionOrNull())
    }

    @Test
    fun `polyline with an unterminated final chunk returns DirectionsApiError`() = runTest {
        val repository = repositoryRespondingWith(polyline = PolylineFixtures.UNTERMINATED)

        val result = repository.getClosedRoute(start, waypoints, TravelMode.Walking)

        assertTrue(result.isFailure)
        assertIs<RouteError.DirectionsApiError>(result.exceptionOrNull())
    }

    @Test
    fun `polyline with a character outside the encoded range returns DirectionsApiError`() = runTest {
        val repository = repositoryRespondingWith(polyline = PolylineFixtures.BELOW_RANGE)

        val cause = apiErrorCause(repository.getClosedRoute(start, waypoints, TravelMode.Walking))

        assertIs<IllegalArgumentException>(cause)
    }

    @Test
    fun `empty polyline currently returns a successful route with no points`() = runTest {
        val repository = repositoryRespondingWith(polyline = "", legDistances = listOf(500))

        val route = repository.getClosedRoute(start, waypoints, TravelMode.Walking).getOrThrow()

        assertEquals(emptyList(), route.points)
        assertEquals(500.0, route.distanceMeters)
    }

    @Test
    fun `ZERO_RESULTS status returns NoRouteFound for the requested travel mode`() = runTest {
        val repository = repository { respondJson("""{"status":"ZERO_RESULTS","routes":[]}""") }

        val result = repository.getClosedRoute(start, waypoints, TravelMode.Bicycling)

        assertEquals(RouteError.NoRouteFound(TravelMode.Bicycling), result.exceptionOrNull())
    }

    @Test
    fun `REQUEST_DENIED status returns DirectionsApiError carrying the status`() = runTest {
        val body = """{"status":"REQUEST_DENIED","error_message":"The provided API key is invalid.","routes":[]}"""
        val repository = repository { respondJson(body) }

        val cause = apiErrorCause(repository.getClosedRoute(start, waypoints, TravelMode.Walking))

        assertIs<IllegalArgumentException>(cause)
        assertEquals("API returned status: REQUEST_DENIED", cause.message)
    }

    @Test
    fun `OK status with an empty routes list returns NoRouteFound for the requested travel mode`() = runTest {
        val repository = repository { respondJson("""{"status":"OK","routes":[]}""") }

        val result = repository.getClosedRoute(start, waypoints, TravelMode.Walking)

        assertEquals(RouteError.NoRouteFound(TravelMode.Walking), result.exceptionOrNull())
    }

    @Test
    fun `OK status without a routes key returns NoRouteFound for the requested travel mode`() = runTest {
        val repository = repository { respondJson("""{"status":"OK"}""") }

        val result = repository.getClosedRoute(start, waypoints, TravelMode.Bicycling)

        assertEquals(RouteError.NoRouteFound(TravelMode.Bicycling), result.exceptionOrNull())
    }

    @Test
    fun `only the first of several routes is used for distance and points`() = runTest {
        val body = DirectionsResponseFixtures.response(
            routes = listOf(
                DirectionsResponseFixtures.route(PolylineFixtures.REFERENCE, legDistances = listOf(1200, 800)),
                DirectionsResponseFixtures.route(PolylineFixtures.REFERENCE.take(10), legDistances = listOf(5)),
            )
        )
        val repository = repository { respondJson(body) }

        val route = repository.getClosedRoute(start, waypoints, TravelMode.Walking).getOrThrow()

        assertEquals(
            PolylineFixtures.REFERENCE_POINTS,
            route.points.map { it.coordinates.latitude to it.coordinates.longitude },
        )
        assertEquals(2000.0, route.distanceMeters)
    }

    @Test
    fun `HTTP 500 with a non-JSON body returns DirectionsApiError`() = runTest {
        val repository = repository {
            respond(
                content = "<html><body>Internal Server Error</body></html>",
                status = HttpStatusCode.InternalServerError,
                headers = headersOf(HttpHeaders.ContentType, "text/html"),
            )
        }

        val result = repository.getClosedRoute(start, waypoints, TravelMode.Walking)

        assertIs<RouteError.DirectionsApiError>(result.exceptionOrNull())
    }

    @Test
    fun `malformed JSON body returns DirectionsApiError`() = runTest {
        val repository = repository { respondJson("""{"status":"OK","routes":[{"overview_polyline":""") }

        val result = repository.getClosedRoute(start, waypoints, TravelMode.Walking)

        assertIs<RouteError.DirectionsApiError>(result.exceptionOrNull())
    }

    @Test
    fun `exception thrown by the engine is returned as DirectionsApiError wrapping it`() = runTest {
        val repository = repository { throw IllegalStateException("network down") }

        val cause = apiErrorCause(repository.getClosedRoute(start, waypoints, TravelMode.Walking))

        // Not assertSame: on the JVM, coroutines stack-trace recovery may rethrow a copy across the
        // suspend boundary inside Ktor.
        assertIs<IllegalStateException>(cause)
        assertEquals("network down", cause.message)
    }

    @Test
    fun `CancellationException thrown by the engine is rethrown instead of returned as a failure`() = runTest {
        val repository = repository { throw CancellationException("cancelled") }

        assertFailsWith<CancellationException> { repository.getClosedRoute(start, waypoints, TravelMode.Walking) }
    }

    @Test
    fun `request targets the Directions endpoint`() = runTest {
        val request = captureRequest(waypoints)

        assertEquals("maps.googleapis.com", request.url.host)
        assertEquals("/maps/api/directions/json", request.url.encodedPath)
    }

    @Test
    fun `request uses the start point as both origin and destination`() = runTest {
        val request = captureRequest(waypoints)

        assertEquals("38.5,-120.2", request.url.parameters["origin"])
        assertEquals("38.5,-120.2", request.url.parameters["destination"])
    }

    @Test
    fun `request joins several waypoints with a pipe`() = runTest {
        val threeWaypoints = listOf(
            Coordinates(latitude = 40.7, longitude = -120.95),
            Coordinates(latitude = 43.252, longitude = -126.453),
            Coordinates(latitude = 39.0, longitude = -121.5),
        )

        val request = captureRequest(threeWaypoints)

        assertEquals("40.7,-120.95|43.252,-126.453|39.0,-121.5", request.url.parameters["waypoints"])
    }

    @Test
    fun `request sends mode walking for the walking travel mode`() = runTest {
        val request = captureRequest(waypoints, TravelMode.Walking)

        assertEquals("walking", request.url.parameters["mode"])
    }

    @Test
    fun `request sends mode bicycling for the bicycling travel mode`() = runTest {
        val request = captureRequest(waypoints, TravelMode.Bicycling)

        assertEquals("bicycling", request.url.parameters["mode"])
    }

    @Test
    fun `request sends the api key`() = runTest {
        val request = captureRequest(waypoints)

        assertEquals(API_KEY, request.url.parameters["key"])
    }

    @Test
    fun `HTTP error status with a valid OK body returns DirectionsApiError naming the status`() = runTest {
        val body = DirectionsResponseFixtures.response(
            routes = listOf(
                DirectionsResponseFixtures.route(PolylineFixtures.REFERENCE, legDistances = listOf(1200, 800)),
            )
        )
        val repository = repository { respondJson(body, status = HttpStatusCode.ServiceUnavailable) }

        val cause = apiErrorCause(repository.getClosedRoute(start, waypoints, TravelMode.Walking))

        assertEquals("HTTP 503 Service Unavailable", cause.message)
    }

    @Test
    fun `HTTP 500 with a non-JSON body returns DirectionsApiError naming the status`() = runTest {
        val repository = repository {
            respond(
                content = "<html><body>Internal Server Error</body></html>",
                status = HttpStatusCode.InternalServerError,
                headers = headersOf(HttpHeaders.ContentType, "text/html"),
            )
        }

        val cause = apiErrorCause(repository.getClosedRoute(start, waypoints, TravelMode.Walking))

        assertEquals("HTTP 500 Internal Server Error", cause.message)
    }

    private fun repository(handler: MockRequestHandler) =
        RealTimeDirectionsRepository(
            DirectionsRepositoryImpl(httpClient = mockHttpClient(handler = handler), apiKey = API_KEY)
        )

    private fun repositoryRespondingWith(
        polyline: String,
        legDistances: List<Int> = listOf(1000),
    ): RealTimeDirectionsRepository {
        val body = DirectionsResponseFixtures.response(
            routes = listOf(DirectionsResponseFixtures.route(polyline, legDistances)),
        )
        return repository { respondJson(body) }
    }

    private suspend fun captureRequest(
        waypoints: List<Coordinates>,
        travelMode: TravelMode = TravelMode.Walking,
    ): HttpRequestData {
        var captured: HttpRequestData? = null
        val body = DirectionsResponseFixtures.response(
            routes = listOf(DirectionsResponseFixtures.route(PolylineFixtures.REFERENCE)),
        )
        val repository = repository { request ->
            captured = request
            respondJson(body)
        }

        repository.getClosedRoute(start, waypoints, travelMode).getOrThrow()

        return checkNotNull(captured) { "no request reached the engine" }
    }

    private fun apiErrorCause(result: Result<*>): Throwable =
        assertIs<RouteError.DirectionsApiError>(result.exceptionOrNull()).apiException

    private companion object {
        const val API_KEY = "test-key"
    }
}
