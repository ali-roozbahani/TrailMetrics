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
import dev.roozbahani.trailmetrics.domain.model.UserProfile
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
import kotlin.test.assertTrue

/**
 * Start without a route (`design/route/spec.md#route.empty-type`, D4): with a type and no point, Start hands over to
 * Tracking from the current location with an empty plan, through the same profile read as Start Tracking. Kept apart
 * from [RouteViewModelTest] so neither class outgrows Detekt's LargeClass limit.
 */
class RouteViewModelStartWithoutRouteTest {

    private val testScheduler = TestCoroutineScheduler()

    private val locationRepository = FakeLocationRepository(Result.success(START))
    private val directionsRepository = FakeDirectionsRepository(Result.success(GENERATED_ROUTE))
    private val userProfileRepository = FakeUserProfileRepository()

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
        userProfileRepository = userProfileRepository,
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

    private fun RouteViewModel.tapStart() {
        onAction(RouteAction.StartTrackingClicked)
        testScheduler.runCurrent()
    }

    /** Holds the next profile reads until the returned gate is completed. */
    private fun holdProfileReads(): CompletableDeferred<Unit> =
        CompletableDeferred<Unit>().also { userProfileRepository.getUserProfileGate = it }

    @Test
    fun `Start without a route and without a saved profile requests one and does not navigate`() =
        runTest(testScheduler) {
            val viewModel = createViewModel()
            val events = collectEvents(viewModel)
            testScheduler.runCurrent()
            viewModel.onAction(RouteAction.ActivityTypeSelected(CHOSEN_TYPE))

            viewModel.tapStart()

            assertEquals(listOf<RouteEvent>(RouteEvent.RequestUserProfile), events)
        }

    @Test
    fun `Start without a route after saving a profile navigates with an empty plan`() = runTest(testScheduler) {
        val viewModel = createViewModel()
        val events = collectEvents(viewModel)
        testScheduler.runCurrent()
        viewModel.onAction(RouteAction.ActivityTypeSelected(CHOSEN_TYPE))
        viewModel.tapStart()
        viewModel.onAction(RouteAction.UserProfileSaved(PROFILE.weightKg))
        testScheduler.runCurrent()

        viewModel.tapStart()

        assertEquals(listOf(RouteEvent.RequestUserProfile, NAVIGATE_WITHOUT_ROUTE), events)
    }

    @Test
    fun `Start without a route does not navigate while the current location is unknown`() = runTest(testScheduler) {
        userProfileRepository.userProfile = PROFILE
        locationRepository.currentLocationResult = Result.failure(RouteError.LocationUnavailable())
        val viewModel = createViewModel()
        testScheduler.runCurrent()
        val events = collectEvents(viewModel)
        viewModel.onAction(RouteAction.ActivityTypeSelected(CHOSEN_TYPE))
        assertEquals(false, viewModel.state.value.isStartWithoutRouteEnabled)

        viewModel.tapStart()

        assertTrue(events.none { it is RouteEvent.NavigateToTracking }, "events: $events")
    }

    @Test
    fun `with no type and no point Start does not navigate`() = runTest(testScheduler) {
        userProfileRepository.userProfile = PROFILE
        val viewModel = createViewModel()
        val events = collectEvents(viewModel)
        testScheduler.runCurrent()

        viewModel.tapStart()

        assertEquals(emptyList(), events)
    }

    @Test
    fun `a point placed while Start without a route reads the profile keeps it from navigating`() =
        runTest(testScheduler) {
            userProfileRepository.userProfile = PROFILE
            val viewModel = createViewModel()
            val events = collectEvents(viewModel)
            testScheduler.runCurrent()
            viewModel.onAction(RouteAction.ActivityTypeSelected(CHOSEN_TYPE))
            val gate = holdProfileReads()
            viewModel.tapStart()

            viewModel.onAction(RouteAction.MapTapped(WP_A))
            gate.complete(Unit)
            testScheduler.runCurrent()

            assertEquals(emptyList(), events)
        }

    @Test
    fun `a Start Tracking with a route that a reset clears during the profile read does not start without a route`() =
        runTest(testScheduler) {
            // The reset keeps the type (O2) and finds the current location again, so the screen offers Start without
            // a route; the tap asked for the route, which no longer exists.
            userProfileRepository.userProfile = PROFILE
            val viewModel = createViewModel()
            val events = collectEvents(viewModel)
            testScheduler.runCurrent()
            viewModel.onAction(RouteAction.ActivityTypeSelected(CHOSEN_TYPE))
            listOf(WP_A, WP_B, WP_C).forEach { viewModel.onAction(RouteAction.MapTapped(it)) }
            viewModel.clickGenerateRoute()
            testScheduler.runCurrent()
            val gate = holdProfileReads()
            viewModel.tapStart()

            viewModel.onAction(RouteAction.ResetClicked)
            userProfileRepository.getUserProfileGate = null
            gate.complete(Unit)
            testScheduler.runCurrent()
            assertTrue(viewModel.state.value.isStartWithoutRouteEnabled)

            assertEquals(emptyList(), events)
        }

    private companion object {
        val START = Coordinates(latitude = 52.52, longitude = 13.405)
        val WP_A = Coordinates(latitude = 52.521, longitude = 13.406)
        val WP_B = Coordinates(latitude = 52.522, longitude = 13.407)
        val WP_C = Coordinates(latitude = 52.523, longitude = 13.408)
        val PROFILE = UserProfile(weightKg = 70.0)
        val CHOSEN_TYPE = ActivityType.Walking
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
        val NAVIGATE_WITHOUT_ROUTE = RouteEvent.NavigateToTracking(
            startPoint = START,
            plannedRoutePoints = emptyList(),
            activityType = CHOSEN_TYPE
        )
    }
}
