package dev.roozbahani.trailmetrics.feature.tracking

import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.viewModelScope
import dev.roozbahani.trailmetrics.core.error.RouteUiError
import dev.roozbahani.trailmetrics.core.testing.FakeActivityHistoryRepository
import dev.roozbahani.trailmetrics.core.testing.FakeClock
import dev.roozbahani.trailmetrics.core.testing.FakeCompassRepository
import dev.roozbahani.trailmetrics.core.testing.FakeLocationRepository
import dev.roozbahani.trailmetrics.core.testing.FakeLogger
import dev.roozbahani.trailmetrics.core.testing.FakeMapViewModeRepository
import dev.roozbahani.trailmetrics.core.testing.FakeSnapshotFileDeleter
import dev.roozbahani.trailmetrics.core.testing.FakeTrackingServiceLauncher
import dev.roozbahani.trailmetrics.core.testing.FakeTrackingSessionStore
import dev.roozbahani.trailmetrics.core.testing.FakeUserProfileRepository
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.model.UserProfile
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionStore
import dev.roozbahani.trailmetrics.domain.tracking.resumeFromNotification
import dev.roozbahani.trailmetrics.domain.usecase.SaveActivityUseCase
import dev.roozbahani.trailmetrics.domain.usecase.TrackingMetricsUseCase
import dev.roozbahani.trailmetrics.domain.usecase.UpdateTrackingStateUseCase
import dev.roozbahani.trailmetrics.domain.util.CalorieCalculator
import dev.roozbahani.trailmetrics.domain.util.SpeedCalculator
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.cancel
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

/** The answers to the stop sheet: close, Resume, Save ([TrackingAction.Finish]) and Discard of a Paused session. */
class TrackingViewModelStopSheetTest {

    private val testScheduler = TestCoroutineScheduler()
    private val locationRepository = FakeLocationRepository()
    private val trackingServiceLauncher = FakeTrackingServiceLauncher()
    private val clock = FakeClock(nowMillis = STARTED_AT, elapsedRealtimeMillis = START_ELAPSED_REALTIME)
    private val userProfileRepository = FakeUserProfileRepository(UserProfile(weightKg = 70.0))
    private val activityHistoryRepository = FakeActivityHistoryRepository()
    private val snapshotFileDeleter = FakeSnapshotFileDeleter()
    private val store = FakeTrackingSessionStore()
    private var clearGate: CompletableDeferred<Unit>? = null
    private val gatedStore = object : TrackingSessionStore by store {
        override suspend fun clear() {
            clearGate?.await()
            store.clear()
        }
    }
    private lateinit var sessionManager: TrackingSessionManager
    private val states = mutableListOf<TrackingScreenState>()
    private val events = mutableListOf<TrackingEvent>()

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

    /** Every state and event of the ViewModel is kept in [states] and [events]. */
    @OptIn(ExperimentalCoroutinesApi::class) // UnconfinedTestDispatcher has no stable replacement
    private fun TestScope.createViewModel(plannedRoutePoints: List<Coordinates> = emptyList()): TrackingViewModel {
        sessionManager = TrackingSessionManager(
            locationRepository = locationRepository,
            updateTrackingStateUseCase = UpdateTrackingStateUseCase(),
            trackingServiceLauncher = trackingServiceLauncher,
            speedCalculator = SpeedCalculator(),
            clock = clock,
            logger = FakeLogger(),
            trackingSessionStore = gatedStore,
            scope = backgroundScope
        )
        val viewModel = TrackingViewModel(
            trackingSessionManager = sessionManager,
            userProfileRepository = userProfileRepository,
            trackingMetricsUseCase = TrackingMetricsUseCase(CalorieCalculator()),
            saveActivityUseCase = SaveActivityUseCase(activityHistoryRepository, CalorieCalculator(), clock),
            activityType = ActivityType.Cycling,
            plannedRoutePoints = plannedRoutePoints,
            startPoint = START,
            clock = clock,
            snapshotFileDeleter = snapshotFileDeleter,
            mapViewModeRepository = FakeMapViewModeRepository(),
            compassRepository = FakeCompassRepository(),
            savedStateHandle = SavedStateHandle()
        )
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) { viewModel.state.toList(states) }
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) { viewModel.events.toList(events) }
        testScheduler.runCurrent()
        return viewModel
    }

    private fun act(viewModel: TrackingViewModel, action: TrackingAction) {
        viewModel.onAction(action)
        testScheduler.runCurrent()
    }

    private fun receiveLocation(coordinates: Coordinates, millisAfterStart: Long) {
        clock.elapsedRealtimeMillis = START_ELAPSED_REALTIME + millisAfterStart
        locationRepository.emit(LocationUpdate.Success(coordinates, speedMetersPerSecond = null, accuracyMeters = null))
        testScheduler.runCurrent()
    }

    /** A session recorded from [START] to [end] in one minute, with the stop sheet open over it. */
    private fun TestScope.createStoppedSession(end: Coordinates = SAVEABLE_END): TrackingViewModel {
        val viewModel = createViewModel()
        act(viewModel, TrackingAction.Start(START))
        receiveLocation(START, millisAfterStart = 0L)
        receiveLocation(end, millisAfterStart = 60_000L)
        act(viewModel, TrackingAction.Stop)
        assertSheetOpenOverStoredSession(viewModel)
        return viewModel
    }

    private fun assertSheetOpenOverStoredSession(viewModel: TrackingViewModel) {
        assertTrue(viewModel.state.value.isStopSheetShown)
        assertIs<TrackingState.Paused>(viewModel.state.value.trackingState)
        assertIs<TrackingState.Paused>(store.stored)
        assertEquals(0, store.clearCallCount)
    }

    private fun assertNoFinishCardEver() {
        assertTrue(states.none { it.canSave || it.trackingState is TrackingState.Finished }, "a Finish card was shown")
    }

    // region close and Resume

    @Test
    fun `closing the sheet of a session that was recording records on`() = runTest(testScheduler) {
        val viewModel = createStoppedSession()

        act(viewModel, TrackingAction.CloseStopSheet)

        assertFalse(viewModel.state.value.isStopSheetShown)
        assertIs<TrackingState.Tracking>(viewModel.state.value.trackingState)
        assertEquals(emptyList(), events)
    }

    @Test
    fun `closing the sheet of a session that was paused leaves it paused`() = runTest(testScheduler) {
        val viewModel = createStoppedSession()
        act(viewModel, TrackingAction.CloseStopSheet)
        act(viewModel, TrackingAction.Pause)
        act(viewModel, TrackingAction.Stop)

        act(viewModel, TrackingAction.CloseStopSheet)

        assertFalse(viewModel.state.value.isStopSheetShown)
        assertIs<TrackingState.Paused>(viewModel.state.value.trackingState)
    }

    @Test
    fun `Resume in the sheet records also when the session was paused before Stop`() = runTest(testScheduler) {
        val viewModel = createStoppedSession()
        act(viewModel, TrackingAction.CloseStopSheet)
        act(viewModel, TrackingAction.Pause)
        act(viewModel, TrackingAction.Stop)

        act(viewModel, TrackingAction.Resume)

        assertFalse(viewModel.state.value.isStopSheetShown)
        assertIs<TrackingState.Tracking>(viewModel.state.value.trackingState)
    }

    @Test
    fun `Stop on a completed route opens no sheet`() = runTest(testScheduler) {
        val viewModel = createViewModel(plannedRoutePoints = listOf(START, SAVEABLE_END))
        act(viewModel, TrackingAction.Start(START))
        receiveLocation(SAVEABLE_END, millisAfterStart = 60_000L)
        assertTrue(viewModel.state.value.canSave)

        act(viewModel, TrackingAction.Stop)

        assertFalse(viewModel.state.value.isStopSheetShown)
        assertTrue(viewModel.state.value.canSave)
    }

    // endregion

    // region Save

    @Test
    fun `Save saves the paused session as it is, leaves nothing stored and shows no Finish card`() =
        runTest(testScheduler) {
            val viewModel = createStoppedSession()
            val metrics = assertIs<TrackingState.Paused>(viewModel.state.value.trackingState).metrics

            act(viewModel, TrackingAction.Finish(PICTURE))

            val record = activityHistoryRepository.savedActivities.single()
            assertEquals(metrics.distanceMeters, record.distanceMeters)
            assertEquals(60_000L, record.durationMillis)
            assertEquals(metrics.path, record.actualPath)
            assertEquals(STARTED_AT, record.startedAtEpochMillis)
            assertEquals(PICTURE, record.snapshotFilePath)
            assertEquals(TrackingState.Idle, sessionManager.currentState.value)
            assertNull(store.stored)
            assertFalse(viewModel.state.value.isStopSheetShown)
            assertEquals(listOf<TrackingEvent>(TrackingEvent.Saved), events)
            assertEquals(1, trackingServiceLauncher.stopCalls)
            assertEquals(emptyList(), snapshotFileDeleter.requestedPaths)
            assertNoFinishCardEver()
        }

    @Test
    fun `the session stays stored until its activity is saved`() = runTest(testScheduler) {
        val viewModel = createStoppedSession()
        val saveGate = CompletableDeferred<Unit>()
        activityHistoryRepository.saveActivityGate = saveGate

        act(viewModel, TrackingAction.Finish(PICTURE))
        assertSheetOpenOverStoredSession(viewModel)

        saveGate.complete(Unit)
        testScheduler.runCurrent()
        assertNull(store.stored)
    }

    @Test
    fun `Save under 200 m saves nothing and deletes its picture`() = runTest(testScheduler) {
        val viewModel = createStoppedSession(end = NEAR_END)

        act(viewModel, TrackingAction.Finish(PICTURE))

        assertEquals(emptyList(), activityHistoryRepository.savedActivities)
        assertEquals(listOf<String?>(PICTURE), snapshotFileDeleter.completedPaths)
        assertSheetOpenOverStoredSession(viewModel)
        assertEquals(emptyList(), events)
    }

    @Test
    fun `while a save runs a second Save, Resume, Discard, Stop and closing the sheet do nothing`() =
        runTest(testScheduler) {
            val viewModel = createStoppedSession()
            val saveGate = CompletableDeferred<Unit>()
            activityHistoryRepository.saveActivityGate = saveGate
            act(viewModel, TrackingAction.Finish(PICTURE))
            assertTrue(viewModel.state.value.isSaveStarted)

            listOf(
                TrackingAction.Finish(OTHER_PICTURE),
                TrackingAction.Resume,
                TrackingAction.Discard,
                TrackingAction.Stop,
                TrackingAction.CloseStopSheet
            ).forEach { action ->
                act(viewModel, action)
                assertSheetOpenOverStoredSession(viewModel)
            }
            assertEquals(emptyList(), events)

            saveGate.complete(Unit)
            testScheduler.runCurrent()
            assertEquals(PICTURE, activityHistoryRepository.savedActivities.single().snapshotFilePath)
            assertEquals(listOf<String?>(OTHER_PICTURE), snapshotFileDeleter.completedPaths)
            assertEquals(listOf<TrackingEvent>(TrackingEvent.Saved), events)
        }

    @Test
    fun `a failed save keeps the sheet, the stored session and the picture, and a retry saves them`() =
        runTest(testScheduler) {
            val viewModel = createStoppedSession()
            activityHistoryRepository.saveActivityFailure = IllegalStateException("disk full")

            act(viewModel, TrackingAction.Finish(PICTURE))

            assertSheetOpenOverStoredSession(viewModel)
            assertEquals(RouteUiError.General, viewModel.state.value.stopSheetError)
            assertFalse(viewModel.state.value.isSaveStarted)
            assertEquals(PICTURE, viewModel.state.value.retainedSnapshotPath)
            assertEquals(emptyList(), snapshotFileDeleter.requestedPaths)
            assertEquals(emptyList(), events)

            activityHistoryRepository.saveActivityFailure = null
            act(viewModel, TrackingAction.Finish(PICTURE))

            assertEquals(PICTURE, activityHistoryRepository.savedActivities.single().snapshotFilePath)
            assertNull(viewModel.state.value.stopSheetError)
            assertNull(store.stored)
            assertEquals(listOf<TrackingEvent>(TrackingEvent.Saved), events)
            assertNoFinishCardEver()
        }

    @Test
    fun `a Save without a profile shows the error in the sheet and can be retried`() = runTest(testScheduler) {
        userProfileRepository.userProfile = null
        val viewModel = createStoppedSession()

        act(viewModel, TrackingAction.Finish(PICTURE))

        assertSheetOpenOverStoredSession(viewModel)
        assertEquals(RouteUiError.General, viewModel.state.value.stopSheetError)

        userProfileRepository.userProfile = UserProfile(weightKg = 70.0)
        act(viewModel, TrackingAction.Finish(PICTURE))
        assertEquals(1, activityHistoryRepository.savedActivities.size)
    }

    // The kept picture shows the path up to the failed save only.
    @Test
    fun `a session that records on after a failed save drops the kept picture and the error`() =
        runTest(testScheduler) {
            val viewModel = createStoppedSession()
            activityHistoryRepository.saveActivityFailure = IllegalStateException("disk full")
            listOf(TrackingAction.Resume to PICTURE, TrackingAction.CloseStopSheet to OTHER_PICTURE)
                .forEach { (recordOn, picture) ->
                    act(viewModel, TrackingAction.Finish(picture))
                    assertEquals(picture, viewModel.state.value.retainedSnapshotPath)

                    act(viewModel, recordOn)

                    assertIs<TrackingState.Tracking>(viewModel.state.value.trackingState, "after $recordOn")
                    assertEquals(picture, snapshotFileDeleter.completedPaths.last(), "after $recordOn")
                    assertNull(viewModel.state.value.retainedSnapshotPath, "after $recordOn")
                    assertNull(viewModel.state.value.stopSheetError, "after $recordOn")
                    act(viewModel, TrackingAction.Stop)
                }
        }

    @Test
    fun `a session that stays paused when the sheet is closed after a failed save keeps the picture`() =
        runTest(testScheduler) {
            val viewModel = createStoppedSession()
            act(viewModel, TrackingAction.CloseStopSheet)
            act(viewModel, TrackingAction.Pause)
            act(viewModel, TrackingAction.Stop)
            activityHistoryRepository.saveActivityFailure = IllegalStateException("disk full")
            act(viewModel, TrackingAction.Finish(PICTURE))

            act(viewModel, TrackingAction.CloseStopSheet)

            assertEquals(PICTURE, viewModel.state.value.retainedSnapshotPath)
            assertNull(viewModel.state.value.stopSheetError)
        }

    // endregion

    // region the notification's Resume

    @Test
    fun `the notification's Resume closes the sheet and records on`() = runTest(testScheduler) {
        val viewModel = createStoppedSession()

        sessionManager.resumeFromNotification()
        testScheduler.runCurrent()

        assertFalse(viewModel.state.value.isStopSheetShown)
        assertIs<TrackingState.Tracking>(viewModel.state.value.trackingState)
    }

    @Test
    fun `the notification's Resume after a failed save drops the kept picture and the error`() =
        runTest(testScheduler) {
            val viewModel = createStoppedSession()
            activityHistoryRepository.saveActivityFailure = IllegalStateException("disk full")
            act(viewModel, TrackingAction.Finish(PICTURE))
            assertEquals(RouteUiError.General, viewModel.state.value.stopSheetError)

            sessionManager.resumeFromNotification()
            testScheduler.runCurrent()

            assertIs<TrackingState.Tracking>(viewModel.state.value.trackingState)
            assertEquals(listOf<String?>(PICTURE), snapshotFileDeleter.completedPaths)
            assertNull(viewModel.state.value.retainedSnapshotPath)
            assertNull(viewModel.state.value.stopSheetError)
        }

    @Test
    fun `while a save runs the notification's Resume does nothing, and nothing is saved twice`() =
        runTest(testScheduler) {
            val viewModel = createStoppedSession()
            val saveGate = CompletableDeferred<Unit>()
            activityHistoryRepository.saveActivityGate = saveGate
            act(viewModel, TrackingAction.Finish(PICTURE))

            sessionManager.resumeFromNotification()
            testScheduler.runCurrent()
            assertSheetOpenOverStoredSession(viewModel)

            saveGate.complete(Unit)
            testScheduler.runCurrent()
            assertEquals(1, activityHistoryRepository.savedActivities.size)
            assertEquals(TrackingState.Idle, sessionManager.currentState.value)
            assertFalse(sessionManager.sessionSave.isRunning.value)
        }

    @Test
    fun `a save that is cancelled with its screen gives the notification's Resume back`() = runTest(testScheduler) {
        val viewModel = createStoppedSession()
        activityHistoryRepository.saveActivityGate = CompletableDeferred()
        act(viewModel, TrackingAction.Finish(PICTURE))
        assertTrue(sessionManager.sessionSave.isRunning.value)

        viewModel.viewModelScope.cancel()
        testScheduler.runCurrent()
        assertFalse(sessionManager.sessionSave.isRunning.value)

        sessionManager.resumeFromNotification()
        assertIs<TrackingState.Tracking>(sessionManager.currentState.value)
    }

    @Test
    fun `a save whose screen is gone before it starts gives the notification's Resume back`() =
        runTest(testScheduler) {
            val viewModel = createStoppedSession()
            viewModel.viewModelScope.cancel()

            act(viewModel, TrackingAction.Finish(PICTURE))

            assertFalse(sessionManager.sessionSave.isRunning.value)
        }

    // endregion

    // region Discard

    @Test
    fun `Discard in the sheet deletes the session, leaves once and shows no Finish card`() = runTest(testScheduler) {
        val viewModel = createStoppedSession()
        val gate = CompletableDeferred<Unit>()
        clearGate = gate

        act(viewModel, TrackingAction.Discard)

        // The manager holds the session as Finished until the store is cleared; the screen must not show that, and
        // what it still shows must not answer.
        assertIs<TrackingState.Finished>(sessionManager.currentState.value)
        val startCalls = trackingServiceLauncher.startCalls
        listOf(TrackingAction.Discard, TrackingAction.Finish(null), TrackingAction.Resume, TrackingAction.Stop)
            .forEach { act(viewModel, it) }
        assertIs<TrackingState.Paused>(viewModel.state.value.trackingState)
        assertFalse(viewModel.state.value.isStopSheetShown)
        assertEquals(startCalls, trackingServiceLauncher.startCalls)

        gate.complete(Unit)
        testScheduler.runCurrent()
        assertEquals(TrackingState.Idle, viewModel.state.value.trackingState)
        assertNull(store.stored)
        assertEquals(emptyList(), activityHistoryRepository.savedActivities)
        assertEquals(listOf<TrackingEvent>(TrackingEvent.Discarded), events)
        assertNoFinishCardEver()
    }

    @Test
    fun `Discard after a failed save deletes the kept picture`() = runTest(testScheduler) {
        val viewModel = createStoppedSession()
        activityHistoryRepository.saveActivityFailure = IllegalStateException("disk full")
        act(viewModel, TrackingAction.Finish(PICTURE))

        act(viewModel, TrackingAction.Discard)

        assertEquals(listOf<String?>(PICTURE), snapshotFileDeleter.completedPaths)
        assertNull(viewModel.state.value.retainedSnapshotPath)
        assertNull(store.stored)
    }

    @Test
    fun `a session completed after one was discarded in the sheet shows its Finish card`() = runTest(testScheduler) {
        val viewModel = createStoppedSession()
        act(viewModel, TrackingAction.Discard)
        act(viewModel, TrackingAction.Start(START))

        sessionManager.stop()
        testScheduler.runCurrent()

        assertIs<TrackingState.Finished>(viewModel.state.value.trackingState)
        assertTrue(viewModel.state.value.canSave)
    }

    // endregion

    private companion object {
        const val STARTED_AT = 1_000_000L
        const val START_ELAPSED_REALTIME = 5_000L
        const val PICTURE = "/snapshots/activity.png"
        const val OTHER_PICTURE = "/snapshots/other.png"
        val START = Coordinates(latitude = 52.000, longitude = 13.000)

        /** ~222 m from [START]. */
        val SAVEABLE_END = Coordinates(latitude = 52.002, longitude = 13.000)

        /** ~167 m from [START]. */
        val NEAR_END = Coordinates(latitude = 52.0015, longitude = 13.000)
    }
}
