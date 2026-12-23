package dev.roozbahani.trailmetrics.feature.route

import dev.roozbahani.trailmetrics.core.testing.FakeActivityHistoryRepository
import dev.roozbahani.trailmetrics.core.testing.FakeLocationRepository
import dev.roozbahani.trailmetrics.core.testing.FakeThemeModeRepository
import dev.roozbahani.trailmetrics.core.testing.FakeUserProfileRepository
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.RouteError
import dev.roozbahani.trailmetrics.domain.streak.Streak
import dev.roozbahani.trailmetrics.domain.streak.StreakDeadline
import dev.roozbahani.trailmetrics.domain.usecase.GenerateClosedRouteUseCase
import dev.roozbahani.trailmetrics.domain.usecase.GetCurrentLocationUseCase
import dev.roozbahani.trailmetrics.feature.route.fakes.DAY_MILLIS
import dev.roozbahani.trailmetrics.feature.route.fakes.FakeDirectionsRepository
import dev.roozbahani.trailmetrics.feature.route.fakes.NOON_MILLIS
import dev.roozbahani.trailmetrics.feature.route.fakes.SchedulerClock
import dev.roozbahani.trailmetrics.feature.route.fakes.activityStartedAt
import dev.roozbahani.trailmetrics.feature.route.fakes.inMemoryRouteDraftKeeper
import dev.roozbahani.trailmetrics.feature.route.fakes.streakOf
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
import kotlin.test.assertNull

/**
 * [RouteState.streak]: what the screen's resume, the saved activities, midnight and Reset do to it. The streak rule
 * itself is tested in `domain`.
 */
class RouteViewModelStreakTest {

    private val testScheduler = TestCoroutineScheduler()
    private val history = FakeActivityHistoryRepository()
    private val clock = SchedulerClock(testScheduler)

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
        generateClosedRouteUseCase = GenerateClosedRouteUseCase(
            FakeDirectionsRepository(Result.failure(RouteError.LocationUnavailable()))
        ),
        userProfileRepository = FakeUserProfileRepository(),
        themeModeRepository = FakeThemeModeRepository(),
        planSources = planSourcesOf(inMemoryRouteDraftKeeper(testScheduler)),
        observeStreakUseCase = streakOf(history, clock)
    ).also { testScheduler.runCurrent() }

    // Never advanceUntilIdle: a live streak waits for the next midnight.
    private fun RouteViewModel.act(action: RouteAction) {
        onAction(action)
        testScheduler.runCurrent()
    }

    private val RouteViewModel.streak: Streak?
        get() = state.value.streak

    @Test
    fun `the streak is shown once the screen has resumed`() = runTest(testScheduler) {
        history.setActivities(listOf(activityStartedAt(NOON_MILLIS), activityStartedAt(NOON_MILLIS - DAY_MILLIS)))
        val viewModel = createViewModel()
        assertNull(viewModel.streak)

        viewModel.act(RouteAction.ScreenResumed)

        assertEquals(Streak(2, StreakDeadline.NotNear), viewModel.streak)
    }

    @Test
    fun `a save and a delete change the streak`() = runTest(testScheduler) {
        history.setActivities(emptyList())
        val viewModel = createViewModel()
        viewModel.act(RouteAction.ScreenResumed)
        assertNull(viewModel.streak)

        val id = history.saveActivity(activityStartedAt(NOON_MILLIS))
        testScheduler.runCurrent()
        assertEquals(Streak(1, StreakDeadline.NotNear), viewModel.streak)

        history.deleteActivity(id)
        testScheduler.runCurrent()
        assertNull(viewModel.streak)
    }

    @OptIn(ExperimentalCoroutinesApi::class) // advanceTimeBy has no stable replacement
    @Test
    fun `the deadline changes at midnight while the screen is shown`() = runTest(testScheduler) {
        history.setActivities(listOf(activityStartedAt(NOON_MILLIS - 4 * DAY_MILLIS)))
        val viewModel = createViewModel()
        viewModel.act(RouteAction.ScreenResumed)
        assertEquals(Streak(1, StreakDeadline.NotNear), viewModel.streak)

        testScheduler.advanceTimeBy(DAY_MILLIS / 2)
        testScheduler.runCurrent()

        assertEquals(Streak(1, StreakDeadline.EndsTomorrow), viewModel.streak)
    }

    @Test
    fun `a second resume reads the changed clock and leaves one collector`() = runTest(testScheduler) {
        history.setActivities(listOf(activityStartedAt(NOON_MILLIS)))
        val viewModel = createViewModel()
        viewModel.act(RouteAction.ScreenResumed)
        clock.aheadMillis = 6 * DAY_MILLIS
        testScheduler.runCurrent()
        assertEquals(Streak(1, StreakDeadline.NotNear), viewModel.streak)

        viewModel.act(RouteAction.ScreenResumed)

        assertEquals(Streak(1, StreakDeadline.EndsToday), viewModel.streak)
        assertEquals(1, history.observerCount)
    }

    @Test
    fun `Reset clears the plan and keeps the streak`() = runTest(testScheduler) {
        history.setActivities(listOf(activityStartedAt(NOON_MILLIS)))
        val viewModel = createViewModel()
        viewModel.act(RouteAction.ScreenResumed)
        viewModel.act(RouteAction.MapTapped(START))

        // Read before the scheduler runs: the streak is not gone for a moment either.
        viewModel.onAction(RouteAction.ResetClicked)

        assertEquals(emptyList(), viewModel.state.value.waypoints)
        assertEquals(Streak(1, StreakDeadline.NotNear), viewModel.streak)
    }

    @Test
    fun `a history that can no longer be read hides the streak`() = runTest(testScheduler) {
        history.setActivities(listOf(activityStartedAt(NOON_MILLIS)))
        val viewModel = createViewModel()
        viewModel.act(RouteAction.ScreenResumed)
        assertEquals(Streak(1, StreakDeadline.NotNear), viewModel.streak)

        history.observeActivitiesFailure = IllegalStateException("unreadable")
        viewModel.act(RouteAction.ScreenResumed)

        assertNull(viewModel.streak)
    }

    private companion object {
        val START = Coordinates(latitude = 52.52, longitude = 13.405)
    }
}
