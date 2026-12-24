package dev.roozbahani.trailmetrics.feature.route

import dev.roozbahani.trailmetrics.core.testing.FakeLocationRepository
import dev.roozbahani.trailmetrics.core.testing.FakeThemeModeRepository
import dev.roozbahani.trailmetrics.core.testing.FakeUserProfileRepository
import dev.roozbahani.trailmetrics.core.testing.noStreak
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.Route
import dev.roozbahani.trailmetrics.domain.model.RouteError
import dev.roozbahani.trailmetrics.domain.model.RoutePoint
import dev.roozbahani.trailmetrics.domain.model.TravelMode
import dev.roozbahani.trailmetrics.domain.model.travelMode
import dev.roozbahani.trailmetrics.domain.usecase.GenerateClosedRouteUseCase
import dev.roozbahani.trailmetrics.domain.usecase.GetCurrentLocationUseCase
import dev.roozbahani.trailmetrics.feature.route.fakes.FakeDirectionsRepository
import dev.roozbahani.trailmetrics.feature.route.fakes.inMemoryRouteDraftKeeper
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestCoroutineScheduler
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Before
import org.junit.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * A failed directions call in [RouteViewModel] (`design/route/spec.md#route.error-offline`): the state holds the error
 * the panel's banner shows, the points stay, and no event (no snackbar) is sent; Try again, a changed plan or Reset
 * clears it. Kept apart from [RouteViewModelTest] so neither class outgrows Detekt's LargeClass limit.
 */
class RouteViewModelGenerationErrorTest {

    private val testScheduler = TestCoroutineScheduler()

    private val locationRepository = FakeLocationRepository(Result.success(START))
    private val directionsRepository = FakeDirectionsRepository(Result.failure(NO_CONNECTION))

    @OptIn(ExperimentalCoroutinesApi::class) // setMain/UnconfinedTestDispatcher have no stable replacement
    @Before
    fun setUp() {
        Dispatchers.setMain(UnconfinedTestDispatcher(testScheduler))
    }

    @OptIn(ExperimentalCoroutinesApi::class) // resetMain has no stable replacement
    @After
    fun tearDown() {
        Dispatchers.resetMain()
    }

    private fun createViewModel() = RouteViewModel(
        getCurrentLocationUseCase = GetCurrentLocationUseCase(locationRepository),
        generateClosedRouteUseCase = GenerateClosedRouteUseCase(directionsRepository),
        userProfileRepository = FakeUserProfileRepository(),
        themeModeRepository = FakeThemeModeRepository(),
        planSources = planSourcesOf(inMemoryRouteDraftKeeper(testScheduler)),
        observeStreakUseCase = noStreak()
    )

    @OptIn(ExperimentalCoroutinesApi::class) // UnconfinedTestDispatcher has no stable replacement
    private fun TestScope.collectEvents(viewModel: RouteViewModel): List<RouteEvent> {
        val events = mutableListOf<RouteEvent>()
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) { viewModel.events.toList(events) }
        return events
    }

    /** [activityType] chosen, three points placed and Generate tapped, the directions call answered at once. */
    private fun RouteViewModel.generateWithThreePoints(activityType: ActivityType = ActivityType.Running) {
        testScheduler.runCurrent()
        onAction(RouteAction.ActivityTypeSelected(activityType))
        listOf(WP_A, WP_B, WP_C).forEach { onAction(RouteAction.MapTapped(it)) }
        clickGenerateRoute()
        testScheduler.runCurrent()
    }

    @Test
    fun `no connection keeps the points, shows the no-connection error in the state and sends no event`() =
        runTest(testScheduler) {
            val viewModel = createViewModel()
            val events = collectEvents(viewModel)

            viewModel.generateWithThreePoints()

            val state = viewModel.state.value
            assertEquals(GenerationError.NoConnection, state.generationError)
            assertEquals(PlanPhase.Failed, state.planPhase)
            assertEquals(listOf(WP_A, WP_B, WP_C), state.waypoints.map { it.coordinates })
            assertEquals(listOf(START, WP_A, WP_B, WP_C, START), state.previewPath, "the dashed line stays")
            assertFalse(state.isLoading)
            assertNull(state.generatedRoute)
            assertTrue(events.isEmpty(), "no snackbar for a directions error: $events")
        }

    @Test
    fun `each other directions failure is shown as Route's own error and sends no event`() = runTest(testScheduler) {
        val errors = listOf(
            RouteError.DirectionsApiError(IllegalStateException("No routes found")),
            RouteError.InsufficientWaypoints(required = 3, actual = 1),
            RouteError.LocationUnavailable(),
            RouteError.MissingLocationPermission()
        )

        errors.forEach { error ->
            directionsRepository.closedRouteResult = Result.failure(error)
            val viewModel = createViewModel()
            val events = collectEvents(viewModel)

            viewModel.generateWithThreePoints()

            assertEquals(GenerationError.NotGenerated, viewModel.state.value.generationError, "$error")
            assertEquals(3, viewModel.state.value.waypoints.size, "$error")
            assertTrue(events.isEmpty(), "$error: $events")
        }
    }

    @Test
    fun `the directions request carries the travel mode of the chosen type`() = runTest(testScheduler) {
        val expected = mapOf(
            ActivityType.Running to TravelMode.Walking,
            ActivityType.Walking to TravelMode.Walking,
            ActivityType.Cycling to TravelMode.Bicycling
        )

        expected.forEach { (activityType, travelMode) ->
            directionsRepository.travelModes.clear()

            createViewModel().generateWithThreePoints(activityType)

            assertEquals(listOf(travelMode), directionsRepository.travelModes, "$activityType")
        }
    }

    @Test
    fun `no route found is its own error for the type's travel mode, keeps the points and sends no event`() =
        runTest(testScheduler) {
            val expected = mapOf(
                ActivityType.Cycling to GenerationError.NoCyclingRoute,
                ActivityType.Running to GenerationError.NoWalkingRoute,
                ActivityType.Walking to GenerationError.NoWalkingRoute
            )

            expected.forEach { (activityType, generationError) ->
                directionsRepository.closedRouteResult =
                    Result.failure(RouteError.NoRouteFound(activityType.travelMode))
                val viewModel = createViewModel()
                val events = collectEvents(viewModel)

                viewModel.generateWithThreePoints(activityType)

                val state = viewModel.state.value
                assertEquals(generationError, state.generationError, "$activityType")
                assertEquals(PlanPhase.Failed, state.planPhase, "$activityType")
                assertEquals(listOf(WP_A, WP_B, WP_C), state.waypoints.map { it.coordinates }, "$activityType")
                assertFalse(state.isLoading, "$activityType")
                assertTrue(events.isEmpty(), "$activityType: $events")
            }
        }

    @Test
    fun `Try again clears the error while it runs and shows the route once it succeeds`() = runTest(testScheduler) {
        val viewModel = createViewModel()
        viewModel.generateWithThreePoints()
        directionsRepository.closedRouteResult = Result.success(GENERATED_ROUTE)
        val gate = CompletableDeferred<Unit>()
        directionsRepository.gate = gate

        viewModel.clickGenerateRoute()
        testScheduler.runCurrent()

        assertNull(viewModel.state.value.generationError)
        assertEquals(PlanPhase.Generating, viewModel.state.value.planPhase)
        gate.complete(Unit)
        testScheduler.runCurrent()
        assertEquals(GENERATED_ROUTE, viewModel.state.value.generatedRoute)
        assertEquals(PlanPhase.Routed, viewModel.state.value.planPhase)
        assertNull(viewModel.state.value.generationError)
    }

    @Test
    fun `Try again that fails again shows the error again`() = runTest(testScheduler) {
        val viewModel = createViewModel()
        viewModel.generateWithThreePoints()

        viewModel.clickGenerateRoute()
        testScheduler.runCurrent()

        assertEquals(GenerationError.NoConnection, viewModel.state.value.generationError)
        assertEquals(2, directionsRepository.requests.size)
    }

    @Test
    fun `a point added or removed clears the error and keeps the plan`() = runTest(testScheduler) {
        val viewModel = createViewModel()
        viewModel.generateWithThreePoints()

        viewModel.onAction(RouteAction.MapTapped(WP_D))
        assertNull(viewModel.state.value.generationError)
        assertEquals(PlanPhase.Ready, viewModel.state.value.planPhase)

        viewModel.clickGenerateRoute()
        testScheduler.runCurrent()
        viewModel.onAction(RouteAction.WaypointRemoved(RoutePoint(WP_D, order = 3)))
        assertNull(viewModel.state.value.generationError)
        assertEquals(PlanPhase.Ready, viewModel.state.value.planPhase)
    }

    @Test
    fun `a type change clears the error and shows the points for a new route`() = runTest(testScheduler) {
        val viewModel = createViewModel()
        viewModel.generateWithThreePoints()

        viewModel.onAction(RouteAction.ActivityTypeSelected(ActivityType.Cycling))

        assertNull(viewModel.state.value.generationError)
        assertEquals(PlanPhase.Ready, viewModel.state.value.planPhase)
        assertEquals(1, directionsRepository.requests.size, "no route existed, so nothing is generated again")
    }

    @Test
    fun `Reset clears the error and the points`() = runTest(testScheduler) {
        val viewModel = createViewModel()
        viewModel.generateWithThreePoints()

        viewModel.onAction(RouteAction.ResetClicked)
        testScheduler.runCurrent()

        assertNull(viewModel.state.value.generationError)
        assertEquals(PlanPhase.Empty, viewModel.state.value.planPhase)
    }

    private companion object {
        val NO_CONNECTION = RouteError.NoConnection(IllegalStateException("offline"))
        val START = Coordinates(latitude = 52.52, longitude = 13.405)
        val WP_A = Coordinates(latitude = 52.521, longitude = 13.406)
        val WP_B = Coordinates(latitude = 52.522, longitude = 13.407)
        val WP_C = Coordinates(latitude = 52.523, longitude = 13.408)
        val WP_D = Coordinates(latitude = 52.524, longitude = 13.409)
        val GENERATED_ROUTE = Route(
            points = listOf(
                RoutePoint(START, 0),
                RoutePoint(WP_A, 1),
                RoutePoint(WP_B, 2),
                RoutePoint(WP_C, 3),
                RoutePoint(START, 4)
            ),
            distanceMeters = 1234.0
        )
    }
}
