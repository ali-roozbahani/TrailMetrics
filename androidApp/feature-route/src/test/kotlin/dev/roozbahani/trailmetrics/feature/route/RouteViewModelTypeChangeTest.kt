package dev.roozbahani.trailmetrics.feature.route

import dev.roozbahani.trailmetrics.core.testing.FakeLocationRepository
import dev.roozbahani.trailmetrics.core.testing.FakeRouteDraftStore
import dev.roozbahani.trailmetrics.core.testing.FakeThemeModeRepository
import dev.roozbahani.trailmetrics.core.testing.FakeUserProfileRepository
import dev.roozbahani.trailmetrics.core.testing.noStreak
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.Route
import dev.roozbahani.trailmetrics.domain.model.RoutePoint
import dev.roozbahani.trailmetrics.domain.route.StoredRouteDraft
import dev.roozbahani.trailmetrics.domain.usecase.GenerateClosedRouteUseCase
import dev.roozbahani.trailmetrics.domain.usecase.GetCurrentLocationUseCase
import dev.roozbahani.trailmetrics.feature.route.fakes.FakeDirectionsRepository
import dev.roozbahani.trailmetrics.feature.route.fakes.inMemoryRouteDraftKeeper
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.TestCoroutineScheduler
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
 * [RouteViewModel] while the directions call runs (`design/route/spec.md#route.generating`) and when the activity type
 * changes with a route ("Edge cases"); the call is held with the fake's gate.
 */
class RouteViewModelTypeChangeTest {

    private val testScheduler = TestCoroutineScheduler()

    private val directionsRepository = FakeDirectionsRepository(Result.success(GENERATED_ROUTE))
    private val store = FakeRouteDraftStore()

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
        getCurrentLocationUseCase = GetCurrentLocationUseCase(FakeLocationRepository(Result.success(START))),
        generateClosedRouteUseCase = GenerateClosedRouteUseCase(directionsRepository),
        userProfileRepository = FakeUserProfileRepository(),
        themeModeRepository = FakeThemeModeRepository(),
        planSources = planSourcesOf(inMemoryRouteDraftKeeper(testScheduler, store)),
        observeStreakUseCase = noStreak()
    )

    /** Lets init finish, chooses Running, taps three waypoints and, with [generate], generates the route. */
    private fun RouteViewModel.planWithRunning(generate: Boolean) = apply {
        testScheduler.runCurrent()
        onAction(RouteAction.ActivityTypeSelected(ActivityType.Running))
        listOf(WP_A, WP_B, WP_C).forEach { onAction(RouteAction.MapTapped(it)) }
        if (generate) {
            clickGenerateRoute()
            testScheduler.runCurrent()
        }
    }

    @Test
    fun `while the directions call runs the plan is generating and the type is locked`() = runTest(testScheduler) {
        val gate = CompletableDeferred<Unit>()
        val viewModel = createViewModel().planWithRunning(generate = false)
        directionsRepository.gate = gate

        viewModel.clickGenerateRoute()
        testScheduler.runCurrent()

        assertEquals(PlanPhase.Generating, viewModel.state.value.planPhase)
        assertTrue(viewModel.state.value.isActivityTypeLocked)
        assertEquals(listOf(START, WP_A, WP_B, WP_C, START), viewModel.state.value.previewPath, "the dashed line stays")

        gate.complete(Unit)
        testScheduler.runCurrent()

        assertEquals(PlanPhase.Routed, viewModel.state.value.planPhase)
        assertFalse(viewModel.state.value.isActivityTypeLocked)
    }

    @Test
    fun `a type change with a route clears it and regenerates at once with the new type`() = runTest(testScheduler) {
        val viewModel = createViewModel().planWithRunning(generate = true)
        assertEquals(GENERATED_ROUTE, viewModel.state.value.generatedRoute)
        val gate = CompletableDeferred<Unit>()
        directionsRepository.gate = gate
        directionsRepository.closedRouteResult = Result.success(OTHER_ROUTE)

        viewModel.onAction(RouteAction.ActivityTypeSelected(ActivityType.Cycling))
        testScheduler.runCurrent()

        val generating = viewModel.state.value
        assertNull(generating.generatedRoute)
        assertEquals(ActivityType.Cycling, generating.selectedActivityType)
        assertEquals(PlanPhase.Generating, generating.planPhase)
        assertEquals(listOf(START, WP_A, WP_B, WP_C, START), generating.previewPath, "the dashed line is back")
        assertEquals(2, directionsRepository.requests.size)
        assertEquals(StoredRouteDraft(START, WAYPOINTS, null, ActivityType.Cycling), store.savedDrafts.last())

        gate.complete(Unit)
        testScheduler.runCurrent()

        assertEquals(OTHER_ROUTE, viewModel.state.value.generatedRoute)
        assertEquals(PlanPhase.Routed, viewModel.state.value.planPhase)
        assertEquals(StoredRouteDraft(START, WAYPOINTS, OTHER_ROUTE, ActivityType.Cycling), store.savedDrafts.last())
    }

    @Test
    fun `a type change with the points and no route only stores the type`() = runTest(testScheduler) {
        val viewModel = createViewModel().planWithRunning(generate = false)

        viewModel.onAction(RouteAction.ActivityTypeSelected(ActivityType.Walking))
        testScheduler.runCurrent()

        assertEquals(ActivityType.Walking, viewModel.state.value.selectedActivityType)
        assertEquals(PlanPhase.Ready, viewModel.state.value.planPhase)
        assertEquals(0, directionsRepository.requests.size)
        assertEquals(StoredRouteDraft(START, WAYPOINTS, null, ActivityType.Walking), store.savedDrafts.last())
    }

    @Test
    fun `choosing the type already chosen keeps the route and sends no request`() = runTest(testScheduler) {
        val viewModel = createViewModel().planWithRunning(generate = true)

        viewModel.onAction(RouteAction.ActivityTypeSelected(ActivityType.Running))
        testScheduler.runCurrent()

        assertEquals(GENERATED_ROUTE, viewModel.state.value.generatedRoute)
        assertEquals(1, directionsRepository.requests.size)
    }

    @Test
    fun `a type change while the directions call runs is ignored`() = runTest(testScheduler) {
        val gate = CompletableDeferred<Unit>()
        val viewModel = createViewModel().planWithRunning(generate = false)
        directionsRepository.gate = gate
        viewModel.clickGenerateRoute()
        testScheduler.runCurrent()

        viewModel.onAction(RouteAction.ActivityTypeSelected(ActivityType.Cycling))
        testScheduler.runCurrent()

        assertEquals(ActivityType.Running, viewModel.state.value.selectedActivityType)
        assertEquals(PlanPhase.Generating, viewModel.state.value.planPhase)

        gate.complete(Unit)
        testScheduler.runCurrent()

        assertEquals(GENERATED_ROUTE, viewModel.state.value.generatedRoute)
        assertEquals(ActivityType.Running, viewModel.state.value.selectedActivityType)
        assertEquals(1, directionsRepository.requests.size)
    }

    private companion object {
        val START = Coordinates(latitude = 52.52, longitude = 13.405)
        val WP_A = Coordinates(latitude = 52.521, longitude = 13.406)
        val WP_B = Coordinates(latitude = 52.522, longitude = 13.407)
        val WP_C = Coordinates(latitude = 52.523, longitude = 13.408)
        val WAYPOINTS = listOf(RoutePoint(WP_A, 0), RoutePoint(WP_B, 1), RoutePoint(WP_C, 2))
        val GENERATED_ROUTE = Route(
            points = listOf(RoutePoint(START, 0), RoutePoint(WP_A, 1), RoutePoint(WP_C, 2), RoutePoint(START, 3)),
            distanceMeters = 1234.0
        )
        val OTHER_ROUTE = Route(
            points = listOf(RoutePoint(START, 0), RoutePoint(WP_B, 1), RoutePoint(START, 2)),
            distanceMeters = 567.0
        )
    }
}
