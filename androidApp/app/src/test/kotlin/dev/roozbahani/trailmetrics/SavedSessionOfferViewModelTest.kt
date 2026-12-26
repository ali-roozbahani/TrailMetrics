package dev.roozbahani.trailmetrics

import dev.roozbahani.trailmetrics.core.navigation.AppRoute
import dev.roozbahani.trailmetrics.core.testing.FakeLocationRepository
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.tracking.StopRequest
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import dev.roozbahani.trailmetrics.domain.usecase.UpdateTrackingStateUseCase
import dev.roozbahani.trailmetrics.domain.util.SpeedCalculator
import dev.roozbahani.trailmetrics.core.testing.FakeClock
import dev.roozbahani.trailmetrics.core.testing.FakeLogger
import dev.roozbahani.trailmetrics.core.testing.FakeTrackingServiceLauncher
import dev.roozbahani.trailmetrics.core.testing.FakeTrackingSessionStore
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
import kotlin.test.assertIs
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** [SavedSessionOfferViewModel] over a stored session: what it offers, and that it offers it once. */
class SavedSessionOfferViewModelTest {

    private val testScheduler = TestCoroutineScheduler()
    private val store = FakeTrackingSessionStore()
    private val logger = FakeLogger()
    private val launcher = FakeTrackingServiceLauncher()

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

    private fun TestScope.managerOf() = TrackingSessionManager(
        locationRepository = FakeLocationRepository(),
        updateTrackingStateUseCase = UpdateTrackingStateUseCase(),
        trackingServiceLauncher = launcher,
        speedCalculator = SpeedCalculator(),
        clock = FakeClock(),
        logger = FakeLogger(),
        trackingSessionStore = store,
        scope = backgroundScope
    )

    private fun TestScope.createViewModel(manager: TrackingSessionManager = managerOf()) =
        SavedSessionOfferViewModel(trackingSessionManager = manager, logger = logger)
            .also { testScheduler.runCurrent() }

    private fun storeSession(state: TrackingState, activityType: ActivityType? = ActivityType.Cycling) {
        store.stored = state
        store.storedActivityType = activityType
        store.storedStartedAtEpochMillis = STARTED_AT
    }

    @Test
    fun `a live Tracking session of this process is offered`() = runTest(testScheduler) {
        val manager = managerOf()
        manager.start(FIRST_POINT, ActivityType.Walking)
        testScheduler.runCurrent()

        val viewModel = createViewModel(manager)

        assertEquals(
            AppRoute.Tracking(FIRST_POINT, emptyList(), ActivityType.Walking),
            viewModel.state.value.offer
        )
        assertEquals(0, store.loadCallCount)
    }

    @Test
    fun `OpenLiveSession offers the running session again after it was consumed`() = runTest(testScheduler) {
        val manager = managerOf()
        val viewModel = createViewModel(manager)
        manager.start(FIRST_POINT, ActivityType.Walking)
        testScheduler.runCurrent()
        assertNull(viewModel.state.value.offer)

        viewModel.onAction(SavedSessionOfferAction.OpenLiveSession)
        testScheduler.runCurrent()

        assertEquals(
            AppRoute.Tracking(FIRST_POINT, emptyList(), ActivityType.Walking),
            viewModel.state.value.offer
        )
    }

    @Test
    fun `OpenLiveSession with no session offers nothing`() = runTest(testScheduler) {
        val viewModel = createViewModel()

        viewModel.onAction(SavedSessionOfferAction.OpenLiveSession)
        testScheduler.runCurrent()

        assertNull(viewModel.state.value.offer)
    }

    @Test
    fun `a stored Paused session is offered with its first point and stored type`() = runTest(testScheduler) {
        storeSession(TrackingState.Paused(METRICS))

        val viewModel = createViewModel()

        assertEquals(
            AppRoute.Tracking(FIRST_POINT, emptyList(), ActivityType.Cycling),
            viewModel.state.value.offer
        )
    }

    @Test
    fun `a live session started on a planned route is offered with its plan`() = runTest(testScheduler) {
        val manager = managerOf()
        manager.start(FIRST_POINT, ActivityType.Walking, PLAN)
        testScheduler.runCurrent()

        val viewModel = createViewModel(manager)

        assertEquals(AppRoute.Tracking(FIRST_POINT, PLAN, ActivityType.Walking), viewModel.state.value.offer)
    }

    @Test
    fun `OpenLiveSession offers the plan of the running session`() = runTest(testScheduler) {
        val manager = managerOf()
        val viewModel = createViewModel(manager)
        manager.start(FIRST_POINT, ActivityType.Walking, PLAN)
        testScheduler.runCurrent()

        viewModel.onAction(SavedSessionOfferAction.OpenLiveSession)
        testScheduler.runCurrent()

        assertEquals(AppRoute.Tracking(FIRST_POINT, PLAN, ActivityType.Walking), viewModel.state.value.offer)
    }

    @Test
    fun `a stored Paused session is offered with the plan it was stored with`() = runTest(testScheduler) {
        storeSession(TrackingState.Paused(METRICS))
        store.storedPlannedRoute = PLAN

        val viewModel = createViewModel()

        assertEquals(AppRoute.Tracking(FIRST_POINT, PLAN, ActivityType.Cycling), viewModel.state.value.offer)
    }

    @Test
    fun `a stored Finished session is offered`() = runTest(testScheduler) {
        storeSession(TrackingState.Finished(METRICS), ActivityType.Walking)

        val viewModel = createViewModel()

        assertEquals(
            AppRoute.Tracking(FIRST_POINT, emptyList(), ActivityType.Walking),
            viewModel.state.value.offer
        )
    }

    @Test
    fun `a stored Tracking session is offered as the Paused session it is restored to`() = runTest(testScheduler) {
        storeSession(TrackingState.Tracking(METRICS))

        val viewModel = createViewModel()

        assertEquals(
            AppRoute.Tracking(FIRST_POINT, emptyList(), ActivityType.Cycling),
            viewModel.state.value.offer
        )
    }

    @Test
    fun `nothing is offered when no session is stored`() = runTest(testScheduler) {
        val viewModel = createViewModel()

        assertNull(viewModel.state.value.offer)
        assertEquals(1, store.loadCallCount)
    }

    @Test
    fun `nothing is offered for a session with an empty path`() = runTest(testScheduler) {
        storeSession(TrackingState.Paused(METRICS.copy(path = emptyList())))

        val viewModel = createViewModel()

        assertNull(viewModel.state.value.offer)
    }

    @Test
    fun `a session stored without a type is offered with Running, the offer's own fallback`() = runTest(testScheduler) {
        storeSession(TrackingState.Paused(METRICS), activityType = null)

        val viewModel = createViewModel()

        assertEquals(ActivityType.Running, viewModel.state.value.offer?.selectedActivityType)
    }

    @Test
    fun `the offer is gone after OfferConsumed and is not offered again`() = runTest(testScheduler) {
        storeSession(TrackingState.Paused(METRICS))
        val viewModel = createViewModel()

        viewModel.onAction(SavedSessionOfferAction.OfferConsumed)
        testScheduler.runCurrent()

        assertNull(viewModel.state.value.offer)
        assertEquals(1, store.loadCallCount)
    }

    @OptIn(ExperimentalCoroutinesApi::class) // UnconfinedTestDispatcher has no stable replacement
    @Test
    fun `a failing restore offers nothing, is logged and emits RestoreFailed`() = runTest(testScheduler) {
        store.loadFailure = IllegalStateException("unreadable")

        val viewModel = createViewModel()
        val events = mutableListOf<SavedSessionOfferEvent>()
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) { viewModel.events.toList(events) }
        testScheduler.runCurrent()

        assertNull(viewModel.state.value.offer)
        assertEquals(1, logger.messages.size)
        assertEquals(listOf<SavedSessionOfferEvent>(SavedSessionOfferEvent.RestoreFailed), events)
    }

    @Test
    fun `StopSession pauses the live session, opens the Stop request and offers the session again`() =
        runTest(testScheduler) {
            val manager = managerOf()
            manager.start(FIRST_POINT, ActivityType.Walking)
            val viewModel = createViewModel(manager)
            viewModel.onAction(SavedSessionOfferAction.OfferConsumed)

            viewModel.onAction(SavedSessionOfferAction.StopSession)
            testScheduler.runCurrent()

            assertIs<TrackingState.Paused>(manager.currentState.value)
            assertEquals(StopRequest(wasRecording = true), manager.stopRequest.value)
            assertEquals(
                AppRoute.Tracking(FIRST_POINT, emptyList(), ActivityType.Walking),
                viewModel.state.value.offer
            )
            assertIs<TrackingState.Paused>(store.stored)
            assertEquals(0, store.clearCallCount)
            assertEquals(0, launcher.stopCalls, "the service, and its notification with it, stays")
        }

    @Test
    fun `StopSession in a new process works on the stored session, which stays stored`() = runTest(testScheduler) {
        storeSession(TrackingState.Tracking(METRICS))
        val manager = managerOf()
        store.loadGate = CompletableDeferred()
        val viewModel = createViewModel(manager)

        // While the launch's own read still runs, as in a process that the Stop started.
        viewModel.onAction(SavedSessionOfferAction.StopSession)
        testScheduler.runCurrent()
        assertNull(viewModel.state.value.offer)
        store.loadGate?.complete(Unit)
        testScheduler.runCurrent()

        assertEquals(METRICS.path, assertIs<TrackingState.Paused>(manager.currentState.value).metrics.path)
        assertEquals(StopRequest(wasRecording = false), manager.stopRequest.value)
        assertEquals(
            SavedSessionOfferState(AppRoute.Tracking(FIRST_POINT, emptyList(), ActivityType.Cycling), offerNumber = 1),
            viewModel.state.value,
            "one offer, not one of the launch and one of the Stop"
        )
        assertEquals(0, store.clearCallCount)
    }

    @Test
    fun `StopSession with no session opens no request and offers nothing`() = runTest(testScheduler) {
        val manager = managerOf()
        val viewModel = createViewModel(manager)

        viewModel.onAction(SavedSessionOfferAction.StopSession)
        testScheduler.runCurrent()

        assertNull(viewModel.state.value.offer)
        assertNull(manager.stopRequest.value)
        assertEquals(TrackingState.Idle, manager.currentState.value)
    }

    @OptIn(ExperimentalCoroutinesApi::class) // UnconfinedTestDispatcher has no stable replacement
    @Test
    fun `a StopSession that cannot read the stored session says so once and keeps it`() = runTest(testScheduler) {
        storeSession(TrackingState.Paused(METRICS))
        store.loadFailure = IllegalStateException("unreadable")
        store.loadGate = CompletableDeferred()
        val manager = managerOf()
        val viewModel = createViewModel(manager)
        val events = mutableListOf<SavedSessionOfferEvent>()
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) { viewModel.events.toList(events) }

        viewModel.onAction(SavedSessionOfferAction.StopSession)
        store.loadGate?.complete(Unit)
        testScheduler.runCurrent()

        assertEquals(listOf<SavedSessionOfferEvent>(SavedSessionOfferEvent.RestoreFailed), events)
        assertTrue("IllegalStateException" in logger.messages.single())
        assertNull(viewModel.state.value.offer)
        assertEquals<TrackingState?>(TrackingState.Paused(METRICS), store.stored)
        assertEquals(0, store.clearCallCount)
    }

    private companion object {
        const val STARTED_AT = 1_000L
        val FIRST_POINT = Coordinates(47.0, 8.0)
        val PLAN = listOf(FIRST_POINT, Coordinates(47.002, 8.002), Coordinates(47.004, 8.004))
        val METRICS = TrackingMetrics(
            elapsedMillis = 60_000L,
            lastUpdateElapsedRealtimeMillis = 5_000L,
            distanceMeters = 150.0,
            path = listOf(FIRST_POINT, Coordinates(47.001, 8.001))
        )
    }
}
