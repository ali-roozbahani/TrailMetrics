package dev.roozbahani.trailmetrics.feature.route

import dev.roozbahani.trailmetrics.core.testing.FakeLocationRepository
import dev.roozbahani.trailmetrics.core.testing.FakeRouteDraftStore
import dev.roozbahani.trailmetrics.core.testing.FakeThemeModeRepository
import dev.roozbahani.trailmetrics.core.testing.FakeUserProfileRepository
import dev.roozbahani.trailmetrics.core.testing.noStreak
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.Route
import dev.roozbahani.trailmetrics.domain.model.RouteError
import dev.roozbahani.trailmetrics.domain.model.RoutePoint
import dev.roozbahani.trailmetrics.domain.model.UserProfile
import dev.roozbahani.trailmetrics.domain.route.RepeatPosition
import dev.roozbahani.trailmetrics.domain.route.RepeatRouteRequests
import dev.roozbahani.trailmetrics.domain.route.StoredRouteDraft
import dev.roozbahani.trailmetrics.domain.route.repeatedLineToTrack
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
import kotlin.test.assertNotEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** A repeated route in [RouteViewModel] (`design/repeat-route/spec.md`): the replaced plan, Start and the position. */
class RouteViewModelRepeatRouteTest {

    private val testScheduler = TestCoroutineScheduler()

    private val locationRepository = FakeLocationRepository(Result.success(CURRENT_LOCATION))
    private val directionsRepository = FakeDirectionsRepository(Result.success(GENERATED_ROUTE))
    private val userProfileRepository = FakeUserProfileRepository(PROFILE)
    private val store = FakeRouteDraftStore()
    private val requests = RepeatRouteRequests()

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
        planSources = planSourcesOf(
            draftKeeper = inMemoryRouteDraftKeeper(testScheduler, store),
            requests = requests,
            locationRepository = locationRepository
        ),
        observeStreakUseCase = noStreak()
    ).also { testScheduler.runCurrent() }

    @OptIn(ExperimentalCoroutinesApi::class) // UnconfinedTestDispatcher has no stable replacement
    private fun TestScope.collectEvents(viewModel: RouteViewModel): List<RouteEvent> {
        val events = mutableListOf<RouteEvent>()
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) { viewModel.events.toList(events) }
        return events
    }

    private fun RouteViewModel.act(vararg actions: RouteAction) {
        actions.forEach { onAction(it) }
        testScheduler.runCurrent()
    }

    private suspend fun request(line: List<Coordinates> = OPEN_LINE, type: ActivityType = ActivityType.Cycling) {
        requests.requestLine(line, type)
        testScheduler.runCurrent()
    }

    private fun fix(location: Coordinates) {
        locationRepository.emit(fixAt(location))
        testScheduler.runCurrent()
    }

    /** The visible screen with [line] repeated and no fix yet. */
    private suspend fun repeating(line: List<Coordinates> = OPEN_LINE): RouteViewModel =
        createViewModel().also {
            it.act(RouteAction.ScreenShown, RouteAction.ScreenResumed)
            request(line)
        }

    private val RouteViewModel.shown: RouteState
        get() = state.value

    // region showing a requested route

    @Test
    fun `a requested route replaces the plan, is stored and is taken once`() = runTest(testScheduler) {
        val viewModel = createViewModel()
        viewModel.act(
            RouteAction.ActivityTypeSelected(ActivityType.Running),
            RouteAction.MapTapped(WP_A),
            RouteAction.MapTapped(WP_B)
        )

        request()

        assertEquals(repeatedLineOf(OPEN_LINE), viewModel.shown.generatedRoutePath)
        assertEquals(OPEN_LINE.first(), viewModel.shown.startPoint)
        assertEquals(emptyList(), viewModel.shown.waypoints)
        assertEquals(ActivityType.Cycling, viewModel.shown.selectedActivityType)
        assertEquals(PlanPhase.Routed, viewModel.shown.planPhase)
        assertTrue(viewModel.shown.isRepeatedRoute)
        assertTrue(viewModel.shown.isRepeatedRouteFitNeeded)
        assertEquals(0, directionsRepository.requests.size)
        assertNull(requests.pending.value, "the request is still waiting")
        val stored = assertNotNull(store.stored)
        assertTrue(stored.isRepeatedRoute)
        assertEquals(viewModel.shown.generatedRoute, stored.generatedRoute)
        assertEquals(ActivityType.Cycling, stored.activityType)
    }

    @Test
    fun `a route requested before the screen exists wins over the stored plan`() = runTest(testScheduler) {
        store.stored = STORED_PLAN
        requests.requestLine(OPEN_LINE, ActivityType.Walking)

        val viewModel = createViewModel()

        assertEquals(repeatedLineOf(OPEN_LINE), viewModel.shown.generatedRoutePath)
        assertEquals(emptyList(), viewModel.shown.waypoints)
        assertEquals(ActivityType.Walking, viewModel.shown.selectedActivityType)
        assertTrue(assertNotNull(store.stored).isRepeatedRoute)
    }

    @Test
    fun `a route requested while the stored plan loads wins over it`() = runTest(testScheduler) {
        store.stored = STORED_PLAN
        val gate = CompletableDeferred<Unit>()
        store.loadGate = gate
        val viewModel = createViewModel()

        request()
        gate.complete(Unit)
        testScheduler.runCurrent()

        assertEquals(repeatedLineOf(OPEN_LINE), viewModel.shown.generatedRoutePath)
        assertEquals(emptyList(), viewModel.shown.waypoints)
    }

    @Test
    fun `a requested route ends a running generation, whose answer changes nothing`() = runTest(testScheduler) {
        val viewModel = createViewModel()
        viewModel.act(RouteAction.ActivityTypeSelected(ActivityType.Running))
        viewModel.act(RouteAction.MapTapped(WP_A), RouteAction.MapTapped(WP_B), RouteAction.MapTapped(WP_C))
        val gate = CompletableDeferred<Unit>()
        directionsRepository.gate = gate
        viewModel.act(RouteAction.GenerateRouteClicked)
        assertTrue(viewModel.shown.isLoading)

        request()
        assertFalse(viewModel.shown.isLoading)
        gate.complete(Unit)
        testScheduler.runCurrent()

        assertEquals(repeatedLineOf(OPEN_LINE), viewModel.shown.generatedRoutePath)
        assertEquals(PlanPhase.Routed, viewModel.shown.planPhase)
    }

    @Test
    fun `a requested route clears the error of the last generation`() = runTest(testScheduler) {
        directionsRepository.closedRouteResult = Result.failure(RouteError.LocationUnavailable())
        val viewModel = createViewModel()
        viewModel.act(RouteAction.ActivityTypeSelected(ActivityType.Running))
        viewModel.act(RouteAction.MapTapped(WP_A), RouteAction.MapTapped(WP_B), RouteAction.MapTapped(WP_C))
        viewModel.act(RouteAction.GenerateRouteClicked)
        assertNotNull(viewModel.shown.generationError)

        request()

        assertNull(viewModel.shown.generationError)
        assertEquals(PlanPhase.Routed, viewModel.shown.planPhase)
    }

    @Test
    fun `a second request replaces the first and forgets its position`() = runTest(testScheduler) {
        val viewModel = repeating()
        viewModel.act(RouteAction.RepeatedRouteFitted)
        fix(OPEN_LINE.first())
        assertTrue(viewModel.shown.isStartWithRouteEnabled)

        request(FAR_LINE, ActivityType.Walking)

        assertEquals(repeatedLineOf(FAR_LINE), viewModel.shown.generatedRoutePath)
        assertEquals(RepeatPosition.Locating, viewModel.shown.repeatPosition)
        assertTrue(viewModel.shown.isRepeatedRouteFitNeeded, "the camera shows the new route too")
        assertEquals(1, locationRepository.activeUpdateCollectors)
    }

    @Test
    fun `after a process death the line is back with no request, and Start waits for a new position`() =
        runTest(testScheduler) {
            store.stored = StoredRouteDraft(OPEN_LINE.first(), emptyList(), routeAlong(OPEN_LINE), ActivityType.Cycling)

            val viewModel = createViewModel()
            viewModel.act(RouteAction.ScreenShown)

            assertEquals(OPEN_LINE, viewModel.shown.generatedRoutePath)
            assertEquals(OPEN_LINE.first(), viewModel.shown.startPoint, "the current location replaced the start")
            assertTrue(viewModel.shown.isRepeatedRoute)
            assertTrue(viewModel.shown.isRepeatedRouteFitNeeded)
            assertEquals(RepeatNotice.Locating, viewModel.shown.repeatNotice)
            assertFalse(viewModel.shown.isStartWithRouteEnabled)
            assertEquals(0, directionsRepository.requests.size)

            fix(OPEN_LINE.first())
            assertTrue(viewModel.shown.isStartWithRouteEnabled)
        }

    @Test
    fun `the camera is asked for once per shown route`() = runTest(testScheduler) {
        val viewModel = repeating()

        viewModel.act(RouteAction.RepeatedRouteFitted)
        fix(OPEN_LINE.first())
        viewModel.act(RouteAction.ActivityTypeSelected(ActivityType.Running))
        viewModel.act(RouteAction.ScreenHidden, RouteAction.ScreenShown)

        assertFalse(viewModel.shown.isRepeatedRouteFitNeeded)
    }

    // endregion

    // region changes of the shown plan

    @Test
    fun `a type change keeps the line, changes the estimate and asks for no directions`() = runTest(testScheduler) {
        val viewModel = repeating()
        fix(OPEN_LINE.first())
        val before = viewModel.shown

        viewModel.act(RouteAction.ActivityTypeSelected(ActivityType.Walking))

        assertEquals(before.generatedRoute, viewModel.shown.generatedRoute)
        assertEquals(ActivityType.Walking, viewModel.shown.selectedActivityType)
        assertNotEquals(before.routeEstimate, viewModel.shown.routeEstimate)
        assertEquals(before.repeatPosition, viewModel.shown.repeatPosition, "the position does not depend on the type")
        assertEquals(PlanPhase.Routed, viewModel.shown.planPhase)
        assertEquals(0, directionsRepository.requests.size)
        assertEquals(ActivityType.Walking, assertNotNull(store.stored).activityType)
    }

    @Test
    fun `a tap on the map does nothing`() = runTest(testScheduler) {
        val viewModel = repeating()
        val before = viewModel.shown

        viewModel.act(RouteAction.MapTapped(WP_A))

        assertEquals(before, viewModel.shown)
    }

    @Test
    fun `Reset removes the line, keeps the type and goes back to the current location`() = runTest(testScheduler) {
        val viewModel = repeating()
        fix(OPEN_LINE.first())

        viewModel.act(RouteAction.ResetClicked)

        assertNull(viewModel.shown.generatedRoute)
        assertFalse(viewModel.shown.isRepeatedRoute)
        assertEquals(ActivityType.Cycling, viewModel.shown.selectedActivityType)
        assertEquals(PlanPhase.Empty, viewModel.shown.planPhase)
        assertEquals(CURRENT_LOCATION, viewModel.shown.startPoint)
        assertTrue(viewModel.shown.isStartWithoutRouteEnabled)
        assertEquals(CURRENT_LOCATION, viewModel.shown.startPointOnMap)
        assertEquals(0, locationRepository.activeUpdateCollectors)
        assertEquals(StoredRouteDraft(CURRENT_LOCATION, emptyList(), null, ActivityType.Cycling), store.stored)
    }

    @Test
    fun `after Reset a tap on the map plans again`() = runTest(testScheduler) {
        val viewModel = repeating()
        viewModel.act(RouteAction.ResetClicked)

        viewModel.act(RouteAction.MapTapped(WP_A))

        assertEquals(listOf(RoutePoint(WP_A, 0)), viewModel.shown.waypoints)
    }

    // endregion

    // region Start

    @Test
    fun `Start on an open line tracks from the current location along the line`() = runTest(testScheduler) {
        assertStartTracksFrom(OPEN_LINE, location = nextTo(OPEN_LINE[1]))
    }

    @Test
    fun `Start on a loop tracks from the current location along the line`() = runTest(testScheduler) {
        assertStartTracksFrom(LOOP, location = nextTo(LOOP[2]))
    }

    private suspend fun TestScope.assertStartTracksFrom(line: List<Coordinates>, location: Coordinates) {
        val viewModel = repeating(line)
        val events = collectEvents(viewModel)
        fix(location)
        assertEquals(RepeatPosition.Near(location), viewModel.shown.repeatPosition)

        viewModel.act(RouteAction.StartTrackingClicked)

        val expected = RouteEvent.NavigateToTracking(
            startPoint = location,
            plannedRoutePoints = repeatedLineToTrack(repeatedLineOf(line), location),
            activityType = ActivityType.Cycling
        )
        assertEquals(listOf<RouteEvent>(expected), events)
        assertTrue(expected.plannedRoutePoints.size > 1, "a line to follow")
    }

    @Test
    fun `Start does nothing too far from the line or while there is no position`() = runTest(testScheduler) {
        val viewModel = repeating()
        val events = collectEvents(viewModel)
        assertEquals(RepeatNotice.Locating, viewModel.shown.repeatNotice)
        viewModel.act(RouteAction.StartTrackingClicked)

        fix(FAR_AWAY)
        assertEquals(RepeatPosition.TooFar(FAR_AWAY), viewModel.shown.repeatPosition)
        assertEquals(RepeatNotice.TooFar, viewModel.shown.repeatNotice)
        assertFalse(viewModel.shown.isStartWithRouteEnabled)
        viewModel.act(RouteAction.StartTrackingClicked)

        assertEquals(emptyList(), events)
    }

    @Test
    fun `coming near the line enables Start, and going away disables it`() = runTest(testScheduler) {
        val viewModel = repeating()

        fix(FAR_AWAY)
        assertFalse(viewModel.shown.isStartWithRouteEnabled)
        fix(OPEN_LINE.first())
        assertTrue(viewModel.shown.isStartWithRouteEnabled)
        assertNull(viewModel.shown.repeatNotice)
        fix(FAR_AWAY)
        assertFalse(viewModel.shown.isStartWithRouteEnabled)
    }

    @Test
    fun `Start does not open Tracking when the user went away while the profile was read`() = runTest(testScheduler) {
        val viewModel = repeating()
        val events = collectEvents(viewModel)
        fix(OPEN_LINE.first())
        val gate = CompletableDeferred<Unit>()
        userProfileRepository.getUserProfileGate = gate

        viewModel.act(RouteAction.StartTrackingClicked)
        fix(FAR_AWAY)
        gate.complete(Unit)
        testScheduler.runCurrent()

        assertEquals(emptyList(), events)
    }

    @Test
    fun `Start without a saved profile asks for one`() = runTest(testScheduler) {
        userProfileRepository.userProfile = null
        val viewModel = repeating()
        val events = collectEvents(viewModel)
        fix(OPEN_LINE.first())

        viewModel.act(RouteAction.StartTrackingClicked)

        assertEquals(listOf<RouteEvent>(RouteEvent.RequestUserProfile), events)
    }

    // endregion

    // region the position

    @Test
    fun `the position is read only while the screen is visible, and an old one is never kept`() =
        runTest(testScheduler) {
            val viewModel = createViewModel()
            request()
            assertEquals(0, locationRepository.observeLocationUpdatesCalls, "read before the screen is visible")

            viewModel.act(RouteAction.ScreenShown)
            assertEquals(1, locationRepository.activeUpdateCollectors)
            fix(OPEN_LINE.first())
            assertEquals(OPEN_LINE.first(), viewModel.shown.startPointOnMap)

            viewModel.act(RouteAction.ScreenHidden)
            assertEquals(0, locationRepository.activeUpdateCollectors, "read while the screen is hidden")
            assertEquals(RepeatPosition.Locating, viewModel.shown.repeatPosition)
            assertNull(viewModel.shown.startPointOnMap, "a pin at an old location")

            viewModel.act(RouteAction.ScreenShown)
            assertEquals(1, locationRepository.activeUpdateCollectors)
            assertFalse(viewModel.shown.isStartWithRouteEnabled, "Start waits for a new position")
        }

    @Test
    fun `a generated route reads no position and keeps Start and the map as they are`() = runTest(testScheduler) {
        val viewModel = createViewModel()
        viewModel.act(RouteAction.ScreenShown, RouteAction.ActivityTypeSelected(ActivityType.Running))
        viewModel.act(RouteAction.MapTapped(WP_A), RouteAction.MapTapped(WP_B), RouteAction.MapTapped(WP_C))
        viewModel.act(RouteAction.GenerateRouteClicked)

        assertEquals(GENERATED_ROUTE, viewModel.shown.generatedRoute)
        assertFalse(viewModel.shown.isRepeatedRoute)
        assertTrue(viewModel.shown.isStartWithRouteEnabled)
        assertNull(viewModel.shown.repeatNotice)
        assertEquals(CURRENT_LOCATION, viewModel.shown.startPointOnMap)
        assertFalse(viewModel.shown.isRepeatedRouteFitNeeded)
        assertEquals(0, locationRepository.observeLocationUpdatesCalls)
    }

    // endregion

    // region permission off

    @Test
    fun `with the permission off the line stays, Start is disabled and only the banner says why`() =
        runTest(testScheduler) {
            locationRepository.updatesUnavailableReason = RouteError.MissingLocationPermission()

            val viewModel = repeating()

            assertEquals(RepeatPosition.PermissionOff, viewModel.shown.repeatPosition)
            assertEquals(repeatedLineOf(OPEN_LINE), viewModel.shown.generatedRoutePath)
            assertTrue(viewModel.shown.isPermissionBannerShown)
            assertNull(viewModel.shown.repeatNotice)
            assertFalse(viewModel.shown.isStartWithRouteEnabled)
            assertNull(viewModel.shown.startPointOnMap)
        }

    @Test
    fun `back from the settings with the permission on, the position is read again`() = runTest(testScheduler) {
        locationRepository.updatesUnavailableReason = RouteError.MissingLocationPermission()
        val viewModel = repeating()

        locationRepository.updatesUnavailableReason = null
        viewModel.act(RouteAction.ScreenResumed)
        assertEquals(RepeatNotice.Locating, viewModel.shown.repeatNotice)
        fix(OPEN_LINE.first())

        assertTrue(viewModel.shown.isStartWithRouteEnabled)
        assertFalse(viewModel.shown.isPermissionBannerShown)
    }

    @Test
    fun `the permission granted in the app's request reads the position again`() = runTest(testScheduler) {
        locationRepository.updatesUnavailableReason = RouteError.MissingLocationPermission()
        val viewModel = repeating()

        locationRepository.updatesUnavailableReason = null
        viewModel.act(RouteAction.LocationPermissionGranted)
        fix(OPEN_LINE.first())

        assertTrue(viewModel.shown.isStartWithRouteEnabled)
        assertFalse(viewModel.shown.isPermissionBannerShown)
    }

    @Test
    fun `a resume with a known position does not start the reading over`() = runTest(testScheduler) {
        val viewModel = repeating()
        fix(OPEN_LINE.first())

        viewModel.act(RouteAction.ScreenResumed)

        assertTrue(viewModel.shown.isStartWithRouteEnabled)
        assertEquals(1, locationRepository.observeLocationUpdatesCalls)
    }

    // endregion

    private companion object {
        val CURRENT_LOCATION = Coordinates(latitude = 52.50, longitude = 13.39)
        val WP_A = Coordinates(latitude = 52.521, longitude = 13.406)
        val WP_B = Coordinates(latitude = 52.522, longitude = 13.407)
        val WP_C = Coordinates(latitude = 52.523, longitude = 13.408)
        val PROFILE = UserProfile(weightKg = 70.0)
        val OPEN_LINE = listOf(
            Coordinates(latitude = 52.52, longitude = 13.40),
            Coordinates(latitude = 52.53, longitude = 13.40),
            Coordinates(latitude = 52.53, longitude = 13.42),
            Coordinates(latitude = 52.54, longitude = 13.42)
        )
        val LOOP = OPEN_LINE + OPEN_LINE.first()
        val FAR_LINE = OPEN_LINE.map { it.copy(latitude = it.latitude + 1.0) }

        /** More than 10 km from every line. */
        val FAR_AWAY = Coordinates(latitude = 52.70, longitude = 13.40)
        val GENERATED_ROUTE = routeAlong(listOf(CURRENT_LOCATION, WP_A, WP_B, WP_C, CURRENT_LOCATION))
        val STORED_PLAN = StoredRouteDraft(
            startPoint = CURRENT_LOCATION,
            waypoints = listOf(RoutePoint(WP_A, 0), RoutePoint(WP_B, 1)),
            generatedRoute = null,
            activityType = ActivityType.Running
        )

        fun routeAlong(line: List<Coordinates>) = Route(
            points = line.mapIndexed { index, coordinates -> RoutePoint(coordinates, index) },
            distanceMeters = 4_200.0
        )

        /** About one metre from [point]. */
        fun nextTo(point: Coordinates) = point.copy(latitude = point.latitude + 0.00001)
    }
}
