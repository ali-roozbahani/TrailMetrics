package dev.roozbahani.trailmetrics.feature.tracking

import androidx.lifecycle.SavedStateHandle
import dev.roozbahani.trailmetrics.core.testing.FakeActivityHistoryRepository
import dev.roozbahani.trailmetrics.core.testing.FakeSnapshotFileDeleter
import dev.roozbahani.trailmetrics.core.testing.FakeLocationRepository
import dev.roozbahani.trailmetrics.core.testing.FakeUserProfileRepository
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.model.RouteError
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.model.UserProfile
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import dev.roozbahani.trailmetrics.domain.usecase.SaveActivityUseCase
import dev.roozbahani.trailmetrics.domain.usecase.ShownSpeed
import dev.roozbahani.trailmetrics.domain.usecase.SpeedKind
import dev.roozbahani.trailmetrics.domain.usecase.TrackingMetricsUseCase
import dev.roozbahani.trailmetrics.domain.usecase.UpdateTrackingStateUseCase
import dev.roozbahani.trailmetrics.domain.util.CalorieCalculator
import dev.roozbahani.trailmetrics.domain.util.SpeedCalculator
import dev.roozbahani.trailmetrics.core.testing.FakeClock
import dev.roozbahani.trailmetrics.core.testing.FakeCompassRepository
import dev.roozbahani.trailmetrics.core.testing.FakeLogger
import dev.roozbahani.trailmetrics.core.testing.FakeMapViewModeRepository
import dev.roozbahani.trailmetrics.core.testing.FakeTrackingServiceLauncher
import dev.roozbahani.trailmetrics.core.testing.FakeTrackingSessionStore
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.Job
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
import kotlin.test.assertIs
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** How a screen of [TrackingViewModel] comes to a session, waits for its first fix, or shows why none runs. */
class TrackingViewModelRecordingStartTest {

    private lateinit var sessionManager: TrackingSessionManager

    private val testScheduler = TestCoroutineScheduler()

    private val locationRepository = FakeLocationRepository()
    private val trackingServiceLauncher = FakeTrackingServiceLauncher()
    private val clock = FakeClock(nowMillis = STARTED_AT, elapsedRealtimeMillis = START_ELAPSED_REALTIME)
    private val userProfileRepository = FakeUserProfileRepository()
    private val activityHistoryRepository = FakeActivityHistoryRepository()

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

    /**
     * A real TrackingSessionManager built from fakes, running in [TestScope.backgroundScope].
     * state is stateIn(WhileSubscribed), so by default a subscriber is kept for the whole test;
     * with [observeState] false the test manages its own subscribers.
     */
    @OptIn(ExperimentalCoroutinesApi::class) // UnconfinedTestDispatcher has no stable replacement
    private fun TestScope.createViewModel(
        plannedRoutePoints: List<Coordinates> = PLANNED_ROUTE,
        activityType: ActivityType = ActivityType.Cycling,
        observeState: Boolean = true
    ): TrackingViewModel {
        sessionManager = TrackingSessionManager(
            locationRepository = locationRepository,
            updateTrackingStateUseCase = UpdateTrackingStateUseCase(),
            trackingServiceLauncher = trackingServiceLauncher,
            speedCalculator = SpeedCalculator(),
            clock = clock,
            logger = FakeLogger(),
            trackingSessionStore = FakeTrackingSessionStore(),
            scope = backgroundScope
        )
        val viewModel = TrackingViewModel(
            trackingSessionManager = sessionManager,
            userProfileRepository = userProfileRepository,
            trackingMetricsUseCase = TrackingMetricsUseCase(CalorieCalculator()),
            saveActivityUseCase = SaveActivityUseCase(activityHistoryRepository, CalorieCalculator(), clock),
            activityType = activityType,
            plannedRoutePoints = plannedRoutePoints,
            startPoint = START,
            clock = clock,
            snapshotFileDeleter = FakeSnapshotFileDeleter(),
            mapViewModeRepository = FakeMapViewModeRepository(),
            compassRepository = FakeCompassRepository(),
            savedStateHandle = SavedStateHandle()
        )
        if (observeState) observeState(viewModel)
        testScheduler.runCurrent()
        return viewModel
    }

    @OptIn(ExperimentalCoroutinesApi::class) // UnconfinedTestDispatcher has no stable replacement
    private fun TestScope.observeState(viewModel: TrackingViewModel): Job =
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) { viewModel.state.collect {} }

    private fun startAndStop(viewModel: TrackingViewModel) {
        viewModel.onAction(TrackingAction.Start(START))
        testScheduler.runCurrent()
        sessionManager.stop()
        testScheduler.runCurrent()
    }

    @OptIn(ExperimentalCoroutinesApi::class) // UnconfinedTestDispatcher has no stable replacement
    private fun TestScope.collectEvents(viewModel: TrackingViewModel): List<TrackingEvent> {
        val events = mutableListOf<TrackingEvent>()
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) { viewModel.events.toList(events) }
        return events
    }

    private fun receiveLocation(coordinates: Coordinates, millisAfterStart: Long) {
        clock.elapsedRealtimeMillis = START_ELAPSED_REALTIME + millisAfterStart
        locationRepository.emit(LocationUpdate.Success(coordinates, speedMetersPerSecond = null, accuracyMeters = null))
        testScheduler.runCurrent()
    }

    /** Start with the first fix at [START] at once, so the recorded time runs from Start. */
    private fun startWithFirstFix(viewModel: TrackingViewModel) {
        viewModel.onAction(TrackingAction.Start(START))
        testScheduler.runCurrent()
        receiveLocation(START, millisAfterStart = 0L)
    }

    private fun receiveUnavailable(reason: RouteError) {
        locationRepository.emit(LocationUpdate.Unavailable(reason))
        testScheduler.runCurrent()
    }

    /** Returns how many times completion was signalled. */
    private fun TestScope.finish(viewModel: TrackingViewModel, snapshotFilePath: String?): Int {
        val events = collectEvents(viewModel)
        viewModel.onAction(TrackingAction.Finish(snapshotFilePath))
        testScheduler.runCurrent()
        return events.count { it == TrackingEvent.Saved }
    }

    @Test
    fun `the start is due once and over as soon as the session runs`() = runTest(testScheduler) {
        val viewModel = createViewModel()
        assertTrue(viewModel.state.value.isStartDue)
        assertEquals(TrackingState.Idle, viewModel.state.value.trackingState, "only the screen may start it")

        viewModel.onAction(TrackingAction.LocationPermissionGranted(START))
        viewModel.onAction(TrackingAction.LocationRequested)
        testScheduler.runCurrent()

        assertFalse(viewModel.state.value.isStartDue)
        assertNull(viewModel.state.value.notStartedReason)
        assertIs<TrackingState.Tracking>(viewModel.state.value.trackingState)
        assertEquals(1, trackingServiceLauncher.startCalls)
    }

    @Test
    fun `location asked for and not granted is the not-started state until Start gets it`() = runTest(testScheduler) {
        val viewModel = createViewModel()

        viewModel.onAction(TrackingAction.LocationRequested)
        testScheduler.runCurrent()

        assertFalse(viewModel.state.value.isStartDue)
        assertEquals(NotStartedReason.PermissionRefused, viewModel.state.value.notStartedReason)
        assertTrue(viewModel.state.value.canStart)
        assertFalse(viewModel.state.value.canStop, "Back leaves without a sheet")

        viewModel.onAction(TrackingAction.LocationPermissionGranted(START))
        testScheduler.runCurrent()

        assertIs<TrackingState.Tracking>(viewModel.state.value.trackingState)
        assertNull(viewModel.state.value.notStartedReason)
        assertFalse(viewModel.state.value.canStart)
    }

    @Test
    fun `a session waits with zeros and no Pause until its first fix`() = runTest(testScheduler) {
        val viewModel = createViewModel()
        viewModel.onAction(TrackingAction.Start(START))
        testScheduler.runCurrent()

        val waiting = viewModel.state.value
        assertTrue(waiting.isWaitingForFirstFix)
        assertFalse(waiting.isPauseEnabled)
        assertTrue(waiting.canStop)
        assertEquals(ShownSpeed(SpeedKind.Current, 0f), waiting.shownSpeed)
        assertEquals(0.0, waiting.shownCalories)

        receiveLocation(START, millisAfterStart = 0L)

        val recording = viewModel.state.value
        assertFalse(recording.isWaitingForFirstFix)
        assertTrue(recording.isPauseEnabled)
        assertEquals(ShownSpeed(SpeedKind.Current, null), recording.shownSpeed)
        assertNull(recording.shownCalories)
    }

    @Test
    fun `an unavailable location before the first fix ends the empty session and the screen stays`() =
        runTest(testScheduler) {
            val viewModel = createViewModel()
            val events = collectEvents(viewModel)
            viewModel.onAction(TrackingAction.Start(START))
            testScheduler.runCurrent()
            repeat(UNAVAILABLE_THRESHOLD - 1) { receiveUnavailable(RouteError.LocationUnavailable()) }
            assertIs<TrackingState.Tracking>(sessionManager.currentState.value, "under the threshold")

            receiveUnavailable(RouteError.LocationUnavailable())

            val state = viewModel.state.value
            assertEquals(TrackingState.Idle, state.trackingState)
            assertEquals(NotStartedReason.LocationUnavailable, state.notStartedReason)
            assertTrue(state.canStart)
            assertFalse(state.isSessionGone)
            assertEquals(1, trackingServiceLauncher.stopCalls)
            assertEquals(emptyList(), events)
            assertEquals(emptyList(), activityHistoryRepository.savedActivities)
        }

    // The screen is not visible, so nothing collects the state or the events; the service must not run on.
    @Test
    fun `an empty session ends also while nobody collects`() = runTest(testScheduler) {
        val viewModel = createViewModel(observeState = false)
        viewModel.onAction(TrackingAction.Start(START))
        testScheduler.runCurrent()

        repeat(UNAVAILABLE_THRESHOLD) { receiveUnavailable(RouteError.LocationUnavailable()) }

        assertEquals(TrackingState.Idle, sessionManager.currentState.value)
        assertEquals(1, trackingServiceLauncher.stopCalls)
    }

    @Test
    fun `a session ended elsewhere is left and a late permission starts nothing`() = runTest(testScheduler) {
        val viewModel = createViewModel()
        startWithFirstFix(viewModel)
        assertFalse(viewModel.state.value.isSessionGone)

        sessionManager.discard()
        testScheduler.runCurrent()

        assertTrue(viewModel.state.value.isSessionGone)
        assertFalse(viewModel.state.value.isStartDue)
        assertFalse(viewModel.state.value.canStart)
        viewModel.onAction(TrackingAction.LocationPermissionGranted(START))
        viewModel.onAction(TrackingAction.LocationRequested)
        testScheduler.runCurrent()
        assertEquals(TrackingState.Idle, viewModel.state.value.trackingState)
        assertNull(viewModel.state.value.notStartedReason)
        assertEquals(1, trackingServiceLauncher.startCalls)
    }

    @Test
    fun `the screen's own Save is not a session ended elsewhere`() = runTest(testScheduler) {
        userProfileRepository.userProfile = PROFILE
        val viewModel = createViewModel()
        startAndStop(viewModel)

        assertEquals(1, finish(viewModel, SNAPSHOT_PATH))

        assertEquals(TrackingState.Idle, viewModel.state.value.trackingState)
        assertFalse(viewModel.state.value.isSessionGone)
    }

    private companion object {
        const val STARTED_AT = 1_000_000L

        /** The monotonic clock at Start; deliberately unrelated to the wall-clock [STARTED_AT]. */
        const val START_ELAPSED_REALTIME = 5_000L
        const val SNAPSHOT_PATH = "/snapshots/activity.png"

        /** TrackingSessionManager reports a location issue after this many consecutive failures. */
        const val UNAVAILABLE_THRESHOLD = 3

        val START = Coordinates(latitude = 52.000, longitude = 13.000)
        val PLANNED_ROUTE = listOf(
            Coordinates(latitude = 52.100, longitude = 13.100),
            Coordinates(latitude = 52.200, longitude = 13.200)
        )
        val PROFILE = UserProfile(weightKg = 70.0)
    }
}
