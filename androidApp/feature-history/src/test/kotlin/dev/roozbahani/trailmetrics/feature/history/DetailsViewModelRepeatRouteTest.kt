package dev.roozbahani.trailmetrics.feature.history

import dev.roozbahani.trailmetrics.core.testing.FakeActivityHistoryRepository
import dev.roozbahani.trailmetrics.core.testing.FakeSnapshotFileDeleter
import dev.roozbahani.trailmetrics.core.testing.repeatRouteInto
import dev.roozbahani.trailmetrics.domain.model.ActivityRecord
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.route.RepeatRouteRequests
import dev.roozbahani.trailmetrics.feature.history.fakes.activityRecord
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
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
import kotlin.test.assertNotNull
import kotlin.test.assertNull

/**
 * Repeat route in [DetailsViewModel] (`design/history/spec.md`, "Repeat route"): the route is handed over before the
 * Route tab opens, and a double tap opens it once. What is handed over is tested in `domain`.
 */
class DetailsViewModelRepeatRouteTest {

    private val testScheduler = TestCoroutineScheduler()
    private val history = FakeActivityHistoryRepository()
    private val requests = RepeatRouteRequests()

    @OptIn(ExperimentalCoroutinesApi::class) // setMain has no stable replacement
    @Before
    fun setUp() {
        // Not unconfined: two taps are both handled before the route is prepared.
        Dispatchers.setMain(StandardTestDispatcher(testScheduler))
    }

    @OptIn(ExperimentalCoroutinesApi::class) // resetMain has no stable replacement
    @After
    fun tearDown() {
        Dispatchers.resetMain()
    }

    private fun viewModelOf(activity: ActivityRecord): DetailsViewModel {
        history.setActivities(listOf(activity))
        return DetailsViewModel(
            activityId = activity.id,
            activityHistoryRepository = history,
            snapshotFileDeleter = FakeSnapshotFileDeleter(),
            repeatRouteUseCase = repeatRouteInto(requests)
        )
    }

    @OptIn(ExperimentalCoroutinesApi::class) // UnconfinedTestDispatcher has no stable replacement
    private fun TestScope.collectEvents(viewModel: DetailsViewModel): List<DetailsEvent> {
        val events = mutableListOf<DetailsEvent>()
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) { viewModel.events.toList(events) }
        return events
    }

    @Test
    fun `a tap hands the planned route and the type over, and then opens the Route tab`() = runTest(testScheduler) {
        val viewModel = viewModelOf(RIDE)
        val events = collectEvents(viewModel)
        testScheduler.runCurrent()

        viewModel.onAction(DetailsAction.RepeatRouteClicked)
        testScheduler.runCurrent()

        val requested = assertNotNull(requests.pending.value, "no route is waiting for the Route tab")
        val line = requested.route.points.map { it.coordinates }
        // The use case adds points between far ones; the planned ones are all in it, in their order.
        assertEquals(RIDE.plannedRoutePoints, line.filter { it in RIDE.plannedRoutePoints })
        assertEquals(ActivityType.Cycling, requested.activityType)
        assertEquals(listOf<DetailsEvent>(DetailsEvent.OpenRoute), events)
        assertEquals(RIDE, viewModel.state.value.activity, "Detail stays as it is")
    }

    @Test
    fun `a double tap opens the Route tab once`() = runTest(testScheduler) {
        val viewModel = viewModelOf(RIDE)
        val events = collectEvents(viewModel)
        testScheduler.runCurrent()

        repeat(2) { viewModel.onAction(DetailsAction.RepeatRouteClicked) }
        testScheduler.runCurrent()
        // Late, but before the Route tab has covered the screen.
        viewModel.onAction(DetailsAction.RepeatRouteClicked)
        testScheduler.runCurrent()

        assertEquals(listOf<DetailsEvent>(DetailsEvent.OpenRoute), events)
    }

    @Test
    fun `once the screen is shown again the route can be repeated again`() = runTest(testScheduler) {
        val viewModel = viewModelOf(RIDE)
        val events = collectEvents(viewModel)
        testScheduler.runCurrent()
        viewModel.onAction(DetailsAction.RepeatRouteClicked)
        testScheduler.runCurrent()

        viewModel.onAction(DetailsAction.ScreenShown)
        viewModel.onAction(DetailsAction.RepeatRouteClicked)
        testScheduler.runCurrent()

        assertEquals(listOf<DetailsEvent>(DetailsEvent.OpenRoute, DetailsEvent.OpenRoute), events)
    }

    @Test
    fun `an activity with no line opens nothing`() = runTest(testScheduler) {
        val viewModel = viewModelOf(RIDE.copy(plannedRoutePoints = emptyList(), actualPath = emptyList()))
        val events = collectEvents(viewModel)
        testScheduler.runCurrent()

        viewModel.onAction(DetailsAction.RepeatRouteClicked)
        testScheduler.runCurrent()

        assertNull(requests.pending.value)
        assertEquals(emptyList(), events)
    }

    @Test
    fun `a tap before the activity has loaded opens nothing`() = runTest(testScheduler) {
        history.getActivityGate = CompletableDeferred()
        val viewModel = viewModelOf(RIDE)
        val events = collectEvents(viewModel)
        testScheduler.runCurrent()

        viewModel.onAction(DetailsAction.RepeatRouteClicked)
        testScheduler.runCurrent()

        assertNull(requests.pending.value)
        assertEquals(emptyList(), events)
    }

    private companion object {
        val RIDE = activityRecord(id = 1L).copy(
            activityType = ActivityType.Cycling,
            plannedRoutePoints = listOf(Coordinates(47.0, 8.0), Coordinates(47.01, 8.0), Coordinates(47.01, 8.01))
        )
    }
}
