package dev.roozbahani.trailmetrics.domain.tracking

import dev.roozbahani.trailmetrics.domain.fakes.FakeClock
import dev.roozbahani.trailmetrics.domain.fakes.FakeLocationRepository
import dev.roozbahani.trailmetrics.domain.fakes.FakeLogger
import dev.roozbahani.trailmetrics.domain.fakes.FakeTrackingServiceLauncher
import dev.roozbahani.trailmetrics.domain.fakes.FakeTrackingSessionStore
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.usecase.UpdateTrackingStateUseCase
import dev.roozbahani.trailmetrics.domain.util.SpeedCalculator
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestCoroutineScheduler
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertIs

/** What a session makes of position noise: nothing but time (design/tracking/spec.md, "Recorded positions"). */
class TrackingSessionManagerNoiseTest {

    private val updates = MutableSharedFlow<LocationUpdate>()
    private val clock = FakeClock()
    private val testScheduler = TestCoroutineScheduler()
    private val testScope = TestScope(StandardTestDispatcher(testScheduler))
    private val manager = TrackingSessionManager(
        locationRepository = FakeLocationRepository().apply { setUpdatesFlow(updates) },
        updateTrackingStateUseCase = UpdateTrackingStateUseCase(),
        trackingServiceLauncher = FakeTrackingServiceLauncher(),
        speedCalculator = SpeedCalculator(),
        clock = clock,
        logger = FakeLogger(),
        trackingSessionStore = FakeTrackingSessionStore(),
        scope = testScope
    )

    @Test
    fun `the knot of positions around a standing user is not recorded and adds no distance`() = runTest(testScheduler) {
        start()
        fixAt(1, north(10.0), speed = 1.4f)
        val arrived = metrics()

        listOf(13.0, 8.0, 15.5, 6.0, 12.0).forEachIndexed { index, meters ->
            fixAt(4 + 3 * index, north(meters), speed = 0.1f)
        }

        assertEquals(arrived.path, metrics().path)
        assertEquals(arrived.distanceMeters, metrics().distanceMeters)
        assertEquals(16_000L - 1_000L, metrics().elapsedMillis, "the time of standing counts")
        assertEquals(0f, metrics().currentSpeedMetersPerSecond)
    }

    @Test
    fun `a jump and a fix with poor accuracy are not recorded and the way after them is`() = runTest(testScheduler) {
        start()
        fixAt(1, north(10.0), speed = 1.4f)
        fixAt(2, north(400.0), speed = 1.4f)
        fixAt(3, north(18.0), speed = 1.4f, accuracy = 80f)
        fixAt(5, north(15.0), speed = 1.5f)

        assertEquals(listOf(north(0.0), north(10.0), north(15.0)), metrics().path)
        assertEquals(15.0, metrics().distanceMeters, absoluteTolerance = 0.01)
        assertEquals(4_000L, metrics().elapsedMillis)
        assertEquals(1.5f, metrics().currentSpeedMetersPerSecond)
    }

    @Test
    fun `a session started away from the user records no way to him`() = runTest(testScheduler) {
        start()
        fixAt(1, north(150.0), speed = 1.4f)
        fixAt(4, north(155.0), speed = 1.4f)

        assertEquals(listOf(1), metrics().pathSegmentStarts)
        assertEquals(5.0, metrics().distanceMeters, absoluteTolerance = 0.01)
    }

    @Test
    fun `a route also ends where the user stands`() = runTest(testScheduler) {
        start(plan = listOf(north(0.0), north(40.0), north(80.0)))
        fixAt(20, north(30.0), speed = 1.4f)
        fixAt(38, north(54.0), speed = 1.4f)
        assertIs<TrackingState.Tracking>(manager.currentState.value)

        fixAt(41, north(56.0), speed = 0f)

        val finished = assertIs<TrackingState.Finished>(manager.currentState.value)
        assertEquals(54.0, finished.metrics.distanceMeters, absoluteTolerance = 0.01)
    }

    private fun start(plan: List<Coordinates> = emptyList()) {
        clock.setElapsedRealtimeValues(0L)
        manager.start(north(0.0), ActivityType.Walking, plan)
        testScheduler.runCurrent()
    }

    private suspend fun fixAt(second: Int, at: Coordinates, speed: Float, accuracy: Float = 5f) {
        clock.setElapsedRealtimeValues(second * 1_000L)
        updates.emit(LocationUpdate.Success(at, speedMetersPerSecond = speed, accuracyMeters = accuracy))
        testScheduler.runCurrent()
    }

    private fun metrics(): TrackingMetrics = assertIs<TrackingState.Tracking>(manager.currentState.value).metrics

    private fun north(meters: Double) = Coordinates(52.0 + meters / 111_195.0, 13.0)
}
