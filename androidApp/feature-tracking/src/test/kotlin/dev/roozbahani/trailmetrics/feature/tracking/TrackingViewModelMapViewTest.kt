package dev.roozbahani.trailmetrics.feature.tracking

import androidx.lifecycle.SavedStateHandle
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
import dev.roozbahani.trailmetrics.domain.model.MapViewMode
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import dev.roozbahani.trailmetrics.domain.usecase.SaveActivityUseCase
import dev.roozbahani.trailmetrics.domain.usecase.TrackingMetricsUseCase
import dev.roozbahani.trailmetrics.domain.usecase.UpdateTrackingStateUseCase
import dev.roozbahani.trailmetrics.domain.util.CalorieCalculator
import dev.roozbahani.trailmetrics.domain.util.SpeedCalculator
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
import kotlin.test.assertNotNull
import kotlin.test.assertNull

/** The view of the map, 2D or 3D, and the direction of the path. */
class TrackingViewModelMapViewTest {

    private val testScheduler = TestCoroutineScheduler()
    private val locationRepository = FakeLocationRepository()
    private val mapViewModeRepository = FakeMapViewModeRepository()
    private val events = mutableListOf<TrackingEvent>()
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
            mapViewModeRepository = mapViewModeRepository,
            compassRepository = FakeCompassRepository(),
            savedStateHandle = SavedStateHandle()
        )
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) { viewModel.state.collect {} }
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) { viewModel.events.toList(events) }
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
    fun `the view is 2D until the stored one is read`() = runTest(testScheduler) {
        val viewModel = createStartedViewModel()
        assertNull(viewModel.state.value.knownMapViewMode)
        assertEquals(MapViewMode.TwoD, viewModel.state.value.mapViewMode)

        mapViewModeRepository.finishFirstRead(MapViewMode.ThreeD)
        testScheduler.runCurrent()

        assertEquals(MapViewMode.ThreeD, viewModel.state.value.mapViewMode)
    }

    @Test
    fun `SwitchMapView shows the other view at once and stores each choice in order`() = runTest(testScheduler) {
        val viewModel = createStartedViewModel()
        val gate = CompletableDeferred<Unit>()
        mapViewModeRepository.setMapViewModeGate = gate

        viewModel.onAction(TrackingAction.SwitchMapView)
        testScheduler.runCurrent()
        assertEquals(MapViewMode.ThreeD, viewModel.state.value.mapViewMode)
        assertEquals(emptyList(), mapViewModeRepository.savedModes)
        viewModel.onAction(TrackingAction.SwitchMapView)
        gate.complete(Unit)
        testScheduler.runCurrent()

        assertEquals(MapViewMode.TwoD, viewModel.state.value.mapViewMode)
        assertEquals(listOf(MapViewMode.ThreeD, MapViewMode.TwoD), mapViewModeRepository.savedModes)
        assertEquals(emptyList(), events)
    }

    @Test
    fun `a view that cannot be stored stays for this session and reports the error`() = runTest(testScheduler) {
        val viewModel = createStartedViewModel()
        mapViewModeRepository.setMapViewModeFailure = IllegalStateException("disk full")

        viewModel.onAction(TrackingAction.SwitchMapView)
        testScheduler.runCurrent()

        assertEquals(MapViewMode.ThreeD, viewModel.state.value.mapViewMode)
        assertEquals(listOf<TrackingEvent>(TrackingEvent.ShowError(RouteUiError.General)), events)
    }

    @Test
    fun `the direction follows the recorded path and stays while standing`() = runTest(testScheduler) {
        val viewModel = createStartedViewModel()
        receiveLocation(START, millisAfterStart = 0L)
        assertNull(viewModel.state.value.drawnPath.pathDirection)

        receiveLocation(Coordinates(START.latitude, START.longitude + 0.001), millisAfterStart = 3_000L)
        val east = assertNotNull(viewModel.state.value.drawnPath.pathDirection)
        assertEquals(90.0, east, 0.1)
        receiveLocation(Coordinates(START.latitude + 1e-5, START.longitude + 0.001), millisAfterStart = 6_000L)

        assertEquals(east, viewModel.state.value.drawnPath.pathDirection)
    }

    private companion object {
        const val START_ELAPSED_REALTIME = 5_000L
        val START = Coordinates(latitude = 52.000, longitude = 13.000)
    }
}
