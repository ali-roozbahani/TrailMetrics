package dev.roozbahani.trailmetrics.feature.route

import dev.roozbahani.trailmetrics.core.testing.FakeLocationRepository
import dev.roozbahani.trailmetrics.core.testing.FakeThemeModeRepository
import dev.roozbahani.trailmetrics.core.testing.FakeUserProfileRepository
import dev.roozbahani.trailmetrics.core.testing.noStreak
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.Route
import dev.roozbahani.trailmetrics.domain.model.RoutePoint
import dev.roozbahani.trailmetrics.domain.model.UserProfile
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
 * The Route screen before an activity type is chosen (`design/route/spec.md#route.empty-no-type`,
 * `#route.ready-no-type`): no type at a fresh start, Generate disabled, the hint, and no hand-over to Tracking. Kept
 * apart from [RouteViewModelTest] so neither class outgrows Detekt's LargeClass limit.
 */
class RouteViewModelNoActivityTypeTest {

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

    private fun RouteViewModel.tapWaypoints(vararg coordinates: Coordinates) {
        coordinates.forEach { onAction(RouteAction.MapTapped(it)) }
    }

    @Test
    fun `with no type chosen Generate stays disabled and the hint follows the points`() = runTest(testScheduler) {
        val viewModel = createViewModel()
        testScheduler.runCurrent()
        assertNull(viewModel.state.value.selectedActivityType, "a type is selected at a fresh start")
        assertEquals(TypeHint.ChooseToStart, viewModel.state.value.typeHint)

        viewModel.tapWaypoints(WP_A, WP_B)
        assertNull(viewModel.state.value.typeHint, "a hint at two points")
        assertFalse(viewModel.state.value.isGenerateEnabled)

        viewModel.tapWaypoints(WP_C)
        assertEquals(TypeHint.ChooseFirst, viewModel.state.value.typeHint)
        assertFalse(viewModel.state.value.isGenerateEnabled)

        viewModel.onAction(RouteAction.ActivityTypeSelected(ActivityType.Walking))
        assertNull(viewModel.state.value.typeHint)
        assertTrue(viewModel.state.value.isGenerateEnabled)
    }

    @Test
    fun `reset with no type chosen leaves no type`() = runTest(testScheduler) {
        val viewModel = createViewModel()
        testScheduler.runCurrent()
        viewModel.tapWaypoints(WP_A, WP_B, WP_C)

        viewModel.onAction(RouteAction.ResetClicked)
        testScheduler.runCurrent()

        assertNull(viewModel.state.value.selectedActivityType)
        assertEquals(TypeHint.ChooseToStart, viewModel.state.value.typeHint)
    }

    @Test
    fun `Generate with no activity type calls no directions, and Start then emits nothing`() = runTest(testScheduler) {
        userProfileRepository.userProfile = PROFILE
        val viewModel = createViewModel()
        val events = collectEvents(viewModel)
        testScheduler.runCurrent()
        viewModel.tapWaypoints(WP_A, WP_B, WP_C)

        // The type decides the travel mode, so there is no request to make without one.
        viewModel.onAction(RouteAction.GenerateRouteClicked)
        testScheduler.runCurrent()
        assertTrue(directionsRepository.requests.isEmpty())
        assertNull(viewModel.state.value.generatedRoute)

        viewModel.onAction(RouteAction.StartTrackingClicked)
        testScheduler.runCurrent()

        assertTrue(events.isEmpty())
    }

    private companion object {
        val START = Coordinates(latitude = 52.52, longitude = 13.405)
        val WP_A = Coordinates(latitude = 52.521, longitude = 13.406)
        val WP_B = Coordinates(latitude = 52.522, longitude = 13.407)
        val WP_C = Coordinates(latitude = 52.523, longitude = 13.408)
        val PROFILE = UserProfile(weightKg = 70.0)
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
