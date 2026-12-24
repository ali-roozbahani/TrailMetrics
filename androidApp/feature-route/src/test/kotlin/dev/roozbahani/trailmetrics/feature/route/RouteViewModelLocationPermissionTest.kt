package dev.roozbahani.trailmetrics.feature.route

import dev.roozbahani.trailmetrics.core.testing.FakeLocationRepository
import dev.roozbahani.trailmetrics.core.testing.FakeRouteDraftStore
import dev.roozbahani.trailmetrics.core.testing.FakeThemeModeRepository
import dev.roozbahani.trailmetrics.core.testing.FakeUserProfileRepository
import dev.roozbahani.trailmetrics.core.testing.noStreak
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.RouteError
import dev.roozbahani.trailmetrics.domain.model.RoutePoint
import dev.roozbahani.trailmetrics.domain.route.StoredRouteDraft
import dev.roozbahani.trailmetrics.domain.usecase.GenerateClosedRouteUseCase
import dev.roozbahani.trailmetrics.domain.usecase.GetCurrentLocationUseCase
import dev.roozbahani.trailmetrics.feature.route.fakes.FakeDirectionsRepository
import dev.roozbahani.trailmetrics.feature.route.fakes.inMemoryRouteDraftKeeper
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
 * The location permission refused after the disclosure in [RouteViewModel] (`design/route/spec.md`, "Edge cases",
 * O4): the state says it is off (no start pin, Start without a route disabled, the banner), the screen's resume asks
 * the system again, and the location clears it. Kept apart from [RouteViewModelTest], which is at Detekt's LargeClass
 * limit.
 */
class RouteViewModelLocationPermissionTest {

    private val testScheduler = TestCoroutineScheduler()

    private val locationRepository =
        FakeLocationRepository(Result.failure(RouteError.MissingLocationPermission()))
    private val draftStore = FakeRouteDraftStore()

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
        generateClosedRouteUseCase = GenerateClosedRouteUseCase(FakeDirectionsRepository(Result.failure(NO_ROUTE))),
        userProfileRepository = FakeUserProfileRepository(),
        themeModeRepository = FakeThemeModeRepository(),
        planSources = planSourcesOf(inMemoryRouteDraftKeeper(testScheduler, draftStore)),
        observeStreakUseCase = noStreak()
    )

    @OptIn(ExperimentalCoroutinesApi::class) // UnconfinedTestDispatcher has no stable replacement
    private fun TestScope.collectEvents(viewModel: RouteViewModel): List<RouteEvent> {
        val events = mutableListOf<RouteEvent>()
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) { viewModel.events.toList(events) }
        return events
    }

    /** Created with the permission missing, Running chosen, and the system's refusal after the disclosure. */
    private fun refusedViewModel(): RouteViewModel = createViewModel().apply {
        testScheduler.runCurrent()
        onAction(RouteAction.ActivityTypeSelected(ActivityType.Running))
        onAction(RouteAction.LocationPermissionRefused)
        testScheduler.runCurrent()
    }

    @Test
    fun `the permission is not off before the system refused it`() = runTest(testScheduler) {
        val viewModel = createViewModel()
        val events = collectEvents(viewModel)
        testScheduler.runCurrent()

        assertFalse(viewModel.state.value.isLocationPermissionOff)
        assertEquals(listOf<RouteEvent>(RouteEvent.RequestLocationPermission), events)
    }

    @Test
    fun `a refusal turns the permission off with no start pin and Start without a route disabled`() =
        runTest(testScheduler) {
            val viewModel = refusedViewModel()

            val state = viewModel.state.value
            assertTrue(state.isLocationPermissionOff)
            assertNull(state.startPointOnMap)
            assertTrue(state.isStartWithoutRouteShown)
            assertFalse(state.isStartWithoutRouteEnabled)
        }

    @Test
    fun `a restored plan's start point is an old location - Start without a route stays disabled while off`() =
        runTest(testScheduler) {
            draftStore.stored = StoredRouteDraft(START, emptyList(), null, ActivityType.Running)

            val viewModel = refusedViewModel()

            assertEquals(START, viewModel.state.value.startPoint)
            assertNull(viewModel.state.value.startPointOnMap)
            assertFalse(viewModel.state.value.isStartWithoutRouteEnabled)
        }

    @Test
    fun `while off the start pin of a plan with points stays`() = runTest(testScheduler) {
        val waypoints = listOf(RoutePoint(WP_A, 0))
        draftStore.stored = StoredRouteDraft(START, waypoints, null, ActivityType.Running)

        val viewModel = refusedViewModel()

        assertEquals(START, viewModel.state.value.startPointOnMap)
    }

    @Test
    fun `Settings of the banner sends OpenAppSettings`() = runTest(testScheduler) {
        val viewModel = refusedViewModel()
        val events = collectEvents(viewModel)

        viewModel.onAction(RouteAction.LocationSettingsClicked)
        testScheduler.runCurrent()

        assertEquals(DISCLOSURE_ONLY + RouteEvent.OpenAppSettings, events)
    }

    @Test
    fun `resumed with the permission allowed meanwhile loads the location and clears the banner`() =
        runTest(testScheduler) {
            val viewModel = refusedViewModel()
            val events = collectEvents(viewModel)
            locationRepository.currentLocationResult = Result.success(START)

            viewModel.onAction(RouteAction.ScreenResumed)
            testScheduler.runCurrent()

            val state = viewModel.state.value
            assertFalse(state.isLocationPermissionOff)
            assertEquals(START, state.startPoint)
            assertEquals(START, state.startPointOnMap)
            assertTrue(state.isStartWithoutRouteEnabled)
            assertEquals(DISCLOSURE_ONLY, events)
        }

    @Test
    fun `resumed with the permission still off keeps the banner and shows no disclosure again`() =
        runTest(testScheduler) {
            val viewModel = refusedViewModel()
            val events = collectEvents(viewModel)

            viewModel.onAction(RouteAction.ScreenResumed)
            testScheduler.runCurrent()

            assertTrue(viewModel.state.value.isLocationPermissionOff)
            assertEquals(2, locationRepository.getCurrentLocationCalls)
            assertEquals(DISCLOSURE_ONLY, events)
        }

    @Test
    fun `resumed while the permission is not off asks nothing`() = runTest(testScheduler) {
        locationRepository.currentLocationResult = Result.success(START)
        val viewModel = createViewModel()
        testScheduler.runCurrent()

        viewModel.onAction(RouteAction.ScreenResumed)
        testScheduler.runCurrent()

        assertEquals(1, locationRepository.getCurrentLocationCalls)
    }

    @Test
    fun `granting location after a refusal clears the banner and loads the location`() = runTest(testScheduler) {
        val viewModel = refusedViewModel()
        locationRepository.currentLocationResult = Result.success(START)

        viewModel.onAction(RouteAction.LocationPermissionGranted)
        testScheduler.runCurrent()

        assertFalse(viewModel.state.value.isLocationPermissionOff)
        assertEquals(START, viewModel.state.value.startPoint)
    }

    @Test
    fun `Reset keeps the banner while the permission is off`() = runTest(testScheduler) {
        val viewModel = refusedViewModel()
        val events = collectEvents(viewModel)
        viewModel.onAction(RouteAction.MapTapped(WP_A))

        viewModel.onAction(RouteAction.ResetClicked)
        testScheduler.runCurrent()

        assertTrue(viewModel.state.value.isLocationPermissionOff)
        assertEquals(DISCLOSURE_ONLY, events)
    }

    private companion object {
        val START = Coordinates(latitude = 52.52, longitude = 13.405)
        val WP_A = Coordinates(latitude = 52.521, longitude = 13.406)
        val NO_ROUTE = RouteError.DirectionsApiError(IllegalStateException("no route"))

        /** The one event before the refusal: the disclosure's request at creation, delivered to a later collector. */
        val DISCLOSURE_ONLY = listOf<RouteEvent>(RouteEvent.RequestLocationPermission)
    }
}
