package dev.roozbahani.trailmetrics.feature.tracking

import androidx.lifecycle.SavedStateHandle
import dev.roozbahani.trailmetrics.core.error.RouteUiError
import dev.roozbahani.trailmetrics.core.testing.FakeActivityHistoryRepository
import dev.roozbahani.trailmetrics.core.testing.FakeSnapshotFileDeleter
import dev.roozbahani.trailmetrics.core.testing.FakeLocationRepository
import dev.roozbahani.trailmetrics.core.testing.FakeUserProfileRepository
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.model.UserProfile
import dev.roozbahani.trailmetrics.domain.repository.StoredUserProfileUnreadableException
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import dev.roozbahani.trailmetrics.domain.usecase.SaveActivityUseCase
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

/**
 * Persistence failures in [TrackingViewModel]: each one is shown as a general error and never
 * escapes viewModelScope (runTest fails a test when one does). Kept apart from
 * [TrackingViewModelTest] so neither class outgrows Detekt's LargeClass limit.
 */
class TrackingViewModelFailureTest {

    private lateinit var sessionManager: TrackingSessionManager

    private val testScheduler = TestCoroutineScheduler()

    private val locationRepository = FakeLocationRepository()
    private val clock = FakeClock(nowMillis = STARTED_AT, elapsedRealtimeMillis = START_ELAPSED_REALTIME)
    private val userProfileRepository = FakeUserProfileRepository()
    private val activityHistoryRepository = FakeActivityHistoryRepository()
    private val sessionStore = FakeTrackingSessionStore()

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

    /** A real TrackingSessionManager built from fakes, with a state subscriber kept for the whole test. */
    @OptIn(ExperimentalCoroutinesApi::class) // UnconfinedTestDispatcher has no stable replacement
    private fun TestScope.createViewModel(): TrackingViewModel {
        createManager()
        return newViewModel()
    }

    private fun TestScope.createManager() {
        sessionManager = TrackingSessionManager(
            locationRepository = locationRepository,
            updateTrackingStateUseCase = UpdateTrackingStateUseCase(),
            trackingServiceLauncher = FakeTrackingServiceLauncher(),
            speedCalculator = SpeedCalculator(),
            clock = clock,
            logger = FakeLogger(),
            trackingSessionStore = sessionStore,
            scope = backgroundScope
        )
    }

    /** A TrackingViewModel over the existing [sessionManager], as a screen opened later builds it. */
    @OptIn(ExperimentalCoroutinesApi::class) // UnconfinedTestDispatcher has no stable replacement
    private fun TestScope.newViewModel(): TrackingViewModel {
        val viewModel = TrackingViewModel(
            trackingSessionManager = sessionManager,
            userProfileRepository = userProfileRepository,
            trackingMetricsUseCase = TrackingMetricsUseCase(CalorieCalculator()),
            saveActivityUseCase = SaveActivityUseCase(activityHistoryRepository, CalorieCalculator(), clock),
            activityType = ActivityType.Cycling,
            plannedRoutePoints = PLANNED_ROUTE,
            startPoint = START,
            clock = clock,
            snapshotFileDeleter = FakeSnapshotFileDeleter(),
            mapViewModeRepository = FakeMapViewModeRepository(),
            compassRepository = FakeCompassRepository(),
            savedStateHandle = SavedStateHandle()
        )
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) { viewModel.state.collect {} }
        testScheduler.runCurrent()
        return viewModel
    }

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

    @Test
    fun `a failing profile load at init emits a general ShowError and leaves calories null`() =
        runTest(testScheduler) {
            userProfileRepository.userProfile = PROFILE
            userProfileRepository.getUserProfileFailure = IllegalStateException("database locked")
            val viewModel = createViewModel()
            val events = collectEvents(viewModel)
            testScheduler.runCurrent()

            viewModel.onAction(TrackingAction.Start(START))
            testScheduler.runCurrent()
            receiveLocation(NEXT, millisAfterStart = 60_000L)

            assertEquals(listOf<TrackingEvent>(TrackingEvent.ShowError(RouteUiError.General)), events)
            assertNull(viewModel.state.value.calories)
        }

    @Test
    fun `a Finish whose save throws emits a general ShowError, not Saved, and can be retried`() =
        runTest(testScheduler) {
            userProfileRepository.userProfile = PROFILE
            val viewModel = createViewModel()
            startAndStop(viewModel)
            val events = collectEvents(viewModel)
            activityHistoryRepository.saveActivityFailure = IllegalStateException("disk full")

            viewModel.onAction(TrackingAction.Finish(SNAPSHOT_PATH))
            testScheduler.runCurrent()

            assertEquals(listOf<TrackingEvent>(TrackingEvent.ShowError(RouteUiError.General)), events)
            assertEquals(emptyList(), activityHistoryRepository.savedActivities)

            activityHistoryRepository.saveActivityFailure = null
            viewModel.onAction(TrackingAction.Finish(SNAPSHOT_PATH))
            testScheduler.runCurrent()

            assertEquals(listOf(TrackingEvent.ShowError(RouteUiError.General), TrackingEvent.Saved), events)
            assertEquals(1, activityHistoryRepository.savedActivities.size)
        }

    @Test
    fun `a Finish without a loaded profile reads it again and saves once it is readable`() =
        runTest(testScheduler) {
            val viewModel = createViewModel()
            startAndStop(viewModel)
            val events = collectEvents(viewModel)
            userProfileRepository.userProfile = PROFILE

            viewModel.onAction(TrackingAction.Finish(SNAPSHOT_PATH))
            testScheduler.runCurrent()

            assertEquals(listOf<TrackingEvent>(TrackingEvent.Saved), events)
            assertEquals(1, activityHistoryRepository.savedActivities.size)
            assertEquals(2, userProfileRepository.getUserProfileCalls)
        }

    @Test
    fun `a Finish whose profile is still missing emits a general ShowError and keeps the session`() =
        runTest(testScheduler) {
            val viewModel = createViewModel()
            startAndStop(viewModel)
            val events = collectEvents(viewModel)

            viewModel.onAction(TrackingAction.Finish(SNAPSHOT_PATH))
            testScheduler.runCurrent()

            assertEquals(listOf<TrackingEvent>(TrackingEvent.ShowError(RouteUiError.General)), events)
            assertEquals(emptyList(), activityHistoryRepository.savedActivities)
            assertIs<TrackingState.Finished>(viewModel.state.value.trackingState)

            userProfileRepository.userProfile = PROFILE
            viewModel.onAction(TrackingAction.Finish(SNAPSHOT_PATH))
            testScheduler.runCurrent()

            assertEquals(listOf(TrackingEvent.ShowError(RouteUiError.General), TrackingEvent.Saved), events)
            assertEquals(1, activityHistoryRepository.savedActivities.size)
        }

    @Test
    fun `a Finish whose profile read fails emits a general ShowError and can be retried`() =
        runTest(testScheduler) {
            userProfileRepository.userProfile = PROFILE
            userProfileRepository.getUserProfileFailure = IllegalStateException("database locked")
            val viewModel = createViewModel()
            val events = collectEvents(viewModel)
            startAndStop(viewModel)

            viewModel.onAction(TrackingAction.Finish(SNAPSHOT_PATH))
            testScheduler.runCurrent()

            // One error for the failed load at init, one for the failed read on Finish.
            assertEquals(List(2) { TrackingEvent.ShowError(RouteUiError.General) }, events)
            assertEquals(emptyList(), activityHistoryRepository.savedActivities)
            assertEquals(2, userProfileRepository.getUserProfileCalls)

            userProfileRepository.getUserProfileFailure = null
            viewModel.onAction(TrackingAction.Finish(SNAPSHOT_PATH))
            testScheduler.runCurrent()

            assertEquals(TrackingEvent.Saved, events.last())
            assertEquals(1, activityHistoryRepository.savedActivities.size)
        }

    @Test
    fun `an unreadable stored profile is a failed profile read, at init and on Finish`() =
        runTest(testScheduler) {
            userProfileRepository.getUserProfileFailure = StoredUserProfileUnreadableException(cause = null)
            val viewModel = createViewModel()
            val events = collectEvents(viewModel)
            startAndStop(viewModel)

            viewModel.onAction(TrackingAction.Finish(SNAPSHOT_PATH))
            testScheduler.runCurrent()

            assertEquals(List(2) { TrackingEvent.ShowError(RouteUiError.General) }, events)
            assertNull(viewModel.state.value.calories)
            assertEquals(emptyList(), activityHistoryRepository.savedActivities)
            assertEquals(2, userProfileRepository.getUserProfileCalls)

            // The user saves a new profile elsewhere; the broken value is gone and Finish works.
            userProfileRepository.saveUserProfile(PROFILE)
            viewModel.onAction(TrackingAction.Finish(SNAPSHOT_PATH))
            testScheduler.runCurrent()

            assertEquals(TrackingEvent.Saved, events.last())
            assertEquals(1, activityHistoryRepository.savedActivities.size)
        }

    @Test
    fun `Finish tapped twice while the profile is read again reads and saves once`() =
        runTest(testScheduler) {
            val viewModel = createViewModel()
            startAndStop(viewModel)
            val events = collectEvents(viewModel)
            userProfileRepository.userProfile = PROFILE
            val profileGate = CompletableDeferred<Unit>()
            userProfileRepository.getUserProfileGate = profileGate

            viewModel.onAction(TrackingAction.Finish(SNAPSHOT_PATH))
            viewModel.onAction(TrackingAction.Finish(SNAPSHOT_PATH))
            testScheduler.runCurrent()
            profileGate.complete(Unit)
            testScheduler.runCurrent()

            assertEquals(listOf<TrackingEvent>(TrackingEvent.Saved), events)
            assertEquals(1, activityHistoryRepository.savedActivities.size)
            assertEquals(2, userProfileRepository.getUserProfileCalls)
        }

    @Test
    fun `a failing session save shows ShowSessionNotSaved once and tracking goes on`() = runTest(testScheduler) {
        val viewModel = createViewModel()
        val events = collectEvents(viewModel)
        sessionStore.saveFailure = IllegalStateException("disk full")

        viewModel.onAction(TrackingAction.Start(START))
        testScheduler.runCurrent()
        receiveLocation(NEXT, millisAfterStart = 1_000L)
        receiveLocation(START, millisAfterStart = 2_000L)

        assertEquals(listOf<TrackingEvent>(TrackingEvent.ShowSessionNotSaved), events)
        assertIs<TrackingState.Tracking>(viewModel.state.value.trackingState)
        // Queued, not yet shown: the warning stays raised until the screen reports that it showed it.
        assertEquals(true, sessionManager.unsavedSessionWarning.isRaised.value)

        viewModel.onAction(TrackingAction.SessionNotSavedShown)

        assertEquals(false, sessionManager.unsavedSessionWarning.isRaised.value)
    }

    @Test
    fun `a new collector of the same ViewModel gets the warning again while it is not shown`() =
        runTest(testScheduler) {
            sessionStore.saveFailure = IllegalStateException("disk full")
            val viewModel = createViewModel()
            val first = collectEvents(viewModel)
            viewModel.onAction(TrackingAction.Start(START))
            testScheduler.runCurrent()
            assertEquals(listOf<TrackingEvent>(TrackingEvent.ShowSessionNotSaved), first)

            // A recreated Activity: a new Root collects the events of the same ViewModel.
            val second = collectEvents(viewModel)
            testScheduler.runCurrent()

            assertEquals(listOf<TrackingEvent>(TrackingEvent.ShowSessionNotSaved), second)
        }

    @Test
    fun `a warning queued by a ViewModel whose screen never showed it is shown by the next ViewModel`() =
        runTest(testScheduler) {
            sessionStore.saveFailure = IllegalStateException("disk full")
            val first = createViewModel()
            first.onAction(TrackingAction.Start(START))
            testScheduler.runCurrent()
            receiveLocation(NEXT, millisAfterStart = 1_000L)
            // `first` queued ShowSessionNotSaved, but nothing collected its events: its screen is gone.

            val second = newViewModel()
            val events = collectEvents(second)
            testScheduler.runCurrent()

            assertEquals(listOf<TrackingEvent>(TrackingEvent.ShowSessionNotSaved), events)
        }

    @Test
    fun `a save that failed while no screen was open is shown by the next ViewModel`() = runTest(testScheduler) {
        // No screen is open: the service records with the manager alone.
        createManager()
        sessionStore.saveFailure = IllegalStateException("disk full")
        sessionManager.start(START, ActivityType.Cycling)
        testScheduler.runCurrent()
        receiveLocation(NEXT, millisAfterStart = 1_000L)
        assertEquals(true, sessionManager.unsavedSessionWarning.isRaised.value)

        val viewModel = newViewModel()
        val events = collectEvents(viewModel)
        testScheduler.runCurrent()

        assertEquals(listOf<TrackingEvent>(TrackingEvent.ShowSessionNotSaved), events)
        // Queued, not shown: raised until the screen sends SessionNotSavedShown.
        assertEquals(true, sessionManager.unsavedSessionWarning.isRaised.value)
    }

    private companion object {
        const val STARTED_AT = 1_000_000L

        /** The monotonic clock at Start; deliberately unrelated to the wall-clock [STARTED_AT]. */
        const val START_ELAPSED_REALTIME = 5_000L
        const val SNAPSHOT_PATH = "/snapshots/activity.png"

        val START = Coordinates(latitude = 52.000, longitude = 13.000)
        val NEXT = Coordinates(latitude = 52.001, longitude = 13.000)
        val PLANNED_ROUTE = listOf(
            Coordinates(latitude = 52.100, longitude = 13.100),
            Coordinates(latitude = 52.200, longitude = 13.200)
        )
        val PROFILE = UserProfile(weightKg = 70.0)
    }
}
