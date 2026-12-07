package dev.roozbahani.trailmetrics

import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.ViewModelStore
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import dev.roozbahani.trailmetrics.core.navigation.AppRoute
import dev.roozbahani.trailmetrics.core.testing.FakeLocationRepository
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import dev.roozbahani.trailmetrics.domain.usecase.UpdateTrackingStateUseCase
import dev.roozbahani.trailmetrics.domain.util.SpeedCalculator
import dev.roozbahani.trailmetrics.core.testing.FakeClock
import dev.roozbahani.trailmetrics.core.testing.FakeLogger
import dev.roozbahani.trailmetrics.core.testing.FakeTrackingServiceLauncher
import dev.roozbahani.trailmetrics.core.testing.FakeTrackingSessionStore
import dev.roozbahani.trailmetrics.feature.route.RouteState
import kotlinx.coroutines.CoroutineExceptionHandler
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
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
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** [SavedSessionOfferViewModel] over a stored session: what it offers, and that it offers it once. */
class SavedSessionOfferViewModelTest {

    private val testScheduler = TestCoroutineScheduler()
    private val store = FakeTrackingSessionStore()
    private val logger = FakeLogger()
    private val launcher = FakeTrackingServiceLauncher()
    private val uncaught = mutableListOf<Throwable>()

    // The process-wide scope of appModule, on the test scheduler. Without a handler an uncaught failure in it would
    // not fail the test: it is collected here.
    @OptIn(ExperimentalCoroutinesApi::class) // StandardTestDispatcher has no stable replacement
    private val applicationScope =
        CoroutineScope(SupervisorJob() + StandardTestDispatcher(testScheduler) + CoroutineExceptionHandler { _, e ->
            uncaught += e
        })

    @OptIn(ExperimentalCoroutinesApi::class) // setMain/UnconfinedTestDispatcher have no stable replacement
    @Before
    fun setUp() {
        Dispatchers.setMain(UnconfinedTestDispatcher(testScheduler))
    }

    @OptIn(ExperimentalCoroutinesApi::class) // resetMain has no stable replacement
    @After
    fun tearDown() {
        applicationScope.cancel()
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
        SavedSessionOfferViewModel(
            trackingSessionManager = manager,
            logger = logger,
            applicationScope = applicationScope
        )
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
    fun `a session stored without a type is offered with the route screen's default type`() = runTest(testScheduler) {
        storeSession(TrackingState.Paused(METRICS), activityType = null)

        val viewModel = createViewModel()

        assertEquals(RouteState().selectedActivityType, viewModel.state.value.offer?.selectedActivityType)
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

    @OptIn(ExperimentalCoroutinesApi::class) // setMain/StandardTestDispatcher have no stable replacement
    @Test
    fun `DiscardSession discards the session in the application scope, also when the ViewModel is cleared first`() =
        runTest(testScheduler) {
            val manager = managerOf()
            manager.start(FIRST_POINT, ActivityType.Walking)
            testScheduler.runCurrent()
            // Main queues here, as the main thread does: what this ViewModel launched in viewModelScope has not run
            // when the clear below cancels it. Only the application scope's work survives the clear.
            Dispatchers.setMain(StandardTestDispatcher(testScheduler))
            val viewModelStore = ViewModelStore()
            val factory = viewModelFactory {
                initializer { SavedSessionOfferViewModel(manager, logger, applicationScope) }
            }
            val viewModel = ViewModelProvider.create(viewModelStore, factory)[SavedSessionOfferViewModel::class]

            viewModel.onAction(SavedSessionOfferAction.DiscardSession)
            viewModelStore.clear() // the Activity is finished before the discard ran
            testScheduler.runCurrent()

            assertEquals(1, launcher.stopCalls)
            assertEquals(1, store.clearCallCount)
            assertTrue(uncaught.isEmpty())
        }

    @OptIn(ExperimentalCoroutinesApi::class) // UnconfinedTestDispatcher has no stable replacement
    @Test
    fun `a failing DiscardSession is logged, not thrown and emits DiscardFailed`() = runTest(testScheduler) {
        val manager = managerOf()
        manager.start(FIRST_POINT, ActivityType.Walking)
        testScheduler.runCurrent()
        launcher.stopFailure = IllegalStateException("service gone")
        val viewModel = createViewModel(manager)
        val events = mutableListOf<SavedSessionOfferEvent>()
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) { viewModel.events.toList(events) }

        viewModel.onAction(SavedSessionOfferAction.DiscardSession)
        testScheduler.runCurrent()

        assertEquals(1, launcher.stopCalls)
        assertTrue(uncaught.isEmpty())
        assertTrue("IllegalStateException" in logger.messages.single())
        assertEquals(listOf<SavedSessionOfferEvent>(SavedSessionOfferEvent.DiscardFailed), events)
    }

    @Test
    fun `DiscardSession drops the offer of the session it discards`() = runTest(testScheduler) {
        val manager = managerOf()
        manager.start(FIRST_POINT, ActivityType.Walking)
        testScheduler.runCurrent()
        // The restore at creation offers the live session (the service outlived the Activity) before the Root
        // forwards the notification's Stop.
        val viewModel = createViewModel(manager)
        checkNotNull(viewModel.state.value.offer) { "the live session was not offered" }

        viewModel.onAction(SavedSessionOfferAction.DiscardSession)
        testScheduler.runCurrent()

        assertNull(viewModel.state.value.offer)
        assertEquals(1, store.clearCallCount)
    }

    @OptIn(ExperimentalCoroutinesApi::class) // UnconfinedTestDispatcher has no stable replacement
    @Test
    fun `a DiscardSession that succeeds emits no event`() = runTest(testScheduler) {
        val manager = managerOf()
        manager.start(FIRST_POINT, ActivityType.Walking)
        testScheduler.runCurrent()
        val viewModel = createViewModel(manager)
        val events = mutableListOf<SavedSessionOfferEvent>()
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) { viewModel.events.toList(events) }

        viewModel.onAction(SavedSessionOfferAction.DiscardSession)
        testScheduler.runCurrent()

        assertEquals(1, store.clearCallCount)
        assertEquals(emptyList(), events)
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
