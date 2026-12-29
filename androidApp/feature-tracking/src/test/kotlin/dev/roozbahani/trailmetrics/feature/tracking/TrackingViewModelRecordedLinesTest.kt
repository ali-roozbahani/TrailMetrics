package dev.roozbahani.trailmetrics.feature.tracking

import androidx.lifecycle.SavedStateHandle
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
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import dev.roozbahani.trailmetrics.domain.usecase.SaveActivityUseCase
import dev.roozbahani.trailmetrics.domain.usecase.TrackingMetricsUseCase
import dev.roozbahani.trailmetrics.domain.usecase.UpdateTrackingStateUseCase
import dev.roozbahani.trailmetrics.domain.util.CalorieCalculator
import dev.roozbahani.trailmetrics.domain.util.SpeedCalculator
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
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
import kotlin.test.assertNotSame
import kotlin.test.assertSame

/**
 * The lines the map draws of the recorded path: each state keeps the lines of the state before that did not change, so
 * a new location redraws one line, not the whole path (`domain`'s `DrawnPath`, `tm-robustness` P4).
 */
class TrackingViewModelRecordedLinesTest {

    private val testScheduler = TestCoroutineScheduler()
    private val locationRepository = FakeLocationRepository()
    private val clock = FakeClock(nowMillis = 1_000_000L, elapsedRealtimeMillis = START_ELAPSED_REALTIME)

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

    @OptIn(ExperimentalCoroutinesApi::class) // UnconfinedTestDispatcher has no stable replacement
    private fun TestScope.createStartedViewModel(): TrackingViewModel {
        val sessionManager = TrackingSessionManager(
            locationRepository = locationRepository,
            updateTrackingStateUseCase = UpdateTrackingStateUseCase(),
            trackingServiceLauncher = FakeTrackingServiceLauncher(),
            speedCalculator = SpeedCalculator(),
            clock = clock,
            logger = FakeLogger(),
            trackingSessionStore = FakeTrackingSessionStore(),
            scope = backgroundScope
        )
        val viewModel = TrackingViewModel(
            trackingSessionManager = sessionManager,
            userProfileRepository = FakeUserProfileRepository(),
            trackingMetricsUseCase = TrackingMetricsUseCase(CalorieCalculator()),
            saveActivityUseCase = SaveActivityUseCase(FakeActivityHistoryRepository(), CalorieCalculator(), clock),
            activityType = ActivityType.Running,
            plannedRoutePoints = emptyList(),
            startPoint = START,
            clock = clock,
            snapshotFileDeleter = FakeSnapshotFileDeleter(),
            mapViewModeRepository = FakeMapViewModeRepository(),
            compassRepository = FakeCompassRepository(),
            savedStateHandle = SavedStateHandle()
        )
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) { viewModel.state.collect {} }
        testScheduler.runCurrent()
        viewModel.onAction(TrackingAction.Start(START))
        testScheduler.runCurrent()
        return viewModel
    }

    private fun receiveLocation(coordinates: Coordinates, millisAfterStart: Long) {
        clock.elapsedRealtimeMillis = START_ELAPSED_REALTIME + millisAfterStart
        locationRepository.emit(LocationUpdate.Success(coordinates, speedMetersPerSecond = null, accuracyMeters = null))
        testScheduler.runCurrent()
    }

    @Test
    fun `a new location gives the map one new line and keeps the lines before it`() = runTest(testScheduler) {
        val viewModel = createStartedViewModel()
        // More points than one line holds (256), so the path is drawn as two lines.
        repeat(300) { receiveLocation(Coordinates(START.latitude + it * 1e-5, START.longitude), (it + 1) * 1_000L) }
        val before = viewModel.state.value.drawnPath.lines
        assertEquals(2, before.size)

        receiveLocation(Coordinates(START.latitude + 1.0, START.longitude), millisAfterStart = 400_000L)

        val after = viewModel.state.value.drawnPath.lines
        assertEquals(2, after.size)
        assertSame(before[0], after[0])
        assertNotSame(before[1], after[1])
        assertEquals(viewModel.state.value.currentPath.last(), after[1].points.last())
    }

    @Test
    fun `the lines join the whole recorded path`() = runTest(testScheduler) {
        val viewModel = createStartedViewModel()
        repeat(300) { receiveLocation(Coordinates(START.latitude + it * 1e-5, START.longitude), (it + 1) * 1_000L) }

        val lines = viewModel.state.value.drawnPath.lines
        // Each line after the first begins at the last point of the one before.
        val joined = lines.first().points + lines.drop(1).flatMap { it.points.drop(1) }
        assertEquals(viewModel.state.value.currentPath, joined)
    }

    private companion object {
        const val START_ELAPSED_REALTIME = 5_000L
        val START = Coordinates(latitude = 52.000, longitude = 13.000)
    }
}
