package dev.roozbahani.trailmetrics.domain.tracking

import dev.roozbahani.trailmetrics.domain.fakes.FakeClock
import dev.roozbahani.trailmetrics.domain.fakes.FakeLocationRepository
import dev.roozbahani.trailmetrics.domain.fakes.FakeLogger
import dev.roozbahani.trailmetrics.domain.fakes.FakeTrackingServiceLauncher
import dev.roozbahani.trailmetrics.domain.fakes.FakeTrackingSessionStore
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.usecase.UpdateTrackingStateUseCase
import dev.roozbahani.trailmetrics.domain.util.SpeedCalculator
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestCoroutineScheduler
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertIs
import kotlin.test.assertNull

/**
 * [TrackingSessionManager.stopAndSave], the Live Activity's Stop. No test advances the scheduler before it
 * asserts: the manager's state collector has not run, so what the store holds was written by the function itself.
 */
class TrackingSessionManagerStopAndSaveTest {

    private val point1 = Coordinates(51.336, 12.388)
    private val point2 = Coordinates(51.327, 12.394)
    private val testScheduler = TestCoroutineScheduler()
    private val testScope = TestScope(StandardTestDispatcher(testScheduler))
    private val store = FakeTrackingSessionStore()
    private val clock = FakeClock().also { it.setElapsedRealtimeValues(0L, 1_000L, 2_000L, 3_000L, 4_000L) }
    private val locationRepository = FakeLocationRepository()
    private val launcher = FakeTrackingServiceLauncher()
    private val manager = TrackingSessionManager(
        locationRepository = locationRepository,
        updateTrackingStateUseCase = UpdateTrackingStateUseCase(),
        trackingServiceLauncher = launcher,
        speedCalculator = SpeedCalculator(),
        clock = clock,
        logger = FakeLogger(),
        trackingSessionStore = store,
        scope = testScope
    )

    @Test
    fun `a live Tracking session is stopped and its Finished state is stored when the function returns`() =
        runTest(testScheduler) {
            clock.setWallClockValues(STARTED_AT)
            manager.start(point1, ActivityType.Cycling)
            val tracking = assertIs<TrackingState.Tracking>(manager.currentState.value)

            val result = manager.stopAndSave()

            // The Stop counts the time since the last update (#411): the clock reads 0 at Start and 1_000 at the Stop.
            val stopped = tracking.metrics.copy(elapsedMillis = 1_000L, lastUpdateElapsedRealtimeMillis = 1_000L)
            assertEquals(TrackingState.Finished(stopped), result)
            assertEquals(result, manager.currentState.value)
            assertEquals(listOf<TrackingState>(result), store.savedStates)
            assertEquals(ActivityType.Cycling, store.storedActivityType)
            assertEquals(STARTED_AT, store.storedStartedAtEpochMillis)
            assertEquals(1, launcher.stopCallCount)
        }

    @Test
    fun `a live Paused session is stopped and its Finished state is stored when the function returns`() =
        runTest(testScheduler) {
            manager.start(point1, ActivityType.Running)
            manager.pause()
            val paused = assertIs<TrackingState.Paused>(manager.currentState.value)

            val result = manager.stopAndSave()

            assertEquals(TrackingState.Finished(paused.metrics), result)
            assertEquals(listOf<TrackingState>(result), store.savedStates)
            assertEquals(1, launcher.stopCallCount)
        }

    @Test
    fun `an Idle manager restores a stored Tracking session and stores it as Finished`() = runTest(testScheduler) {
        val metrics = metrics()
        storeSession(TrackingState.Tracking(metrics))

        val result = manager.stopAndSave()

        // A restored session has no current speed (#404, #411).
        assertEquals(TrackingState.Finished(metrics.copy(currentSpeedMetersPerSecond = null)), result)
        assertEquals(result, manager.currentState.value)
        assertEquals(listOf<TrackingState>(result), store.savedStates)
        assertEquals(ActivityType.Walking, store.storedActivityType)
        assertEquals(STARTED_AT, store.storedStartedAtEpochMillis)
        assertEquals(listOf(point1, point2), store.storedPlannedRoute)
        assertEquals(0, locationRepository.observeCallCount)
        assertEquals(0, launcher.startCallCount)
    }

    @Test
    fun `an Idle manager restores a stored Paused session and stores it as Finished`() = runTest(testScheduler) {
        val metrics = metrics()
        storeSession(TrackingState.Paused(metrics))

        val result = manager.stopAndSave()

        assertEquals(TrackingState.Finished(metrics.copy(currentSpeedMetersPerSecond = null)), result)
        assertEquals(listOf<TrackingState>(result), store.savedStates)
        assertEquals(ActivityType.Walking, store.storedActivityType)
        assertEquals(0, locationRepository.observeCallCount)
    }

    @Test
    fun `an Idle manager with nothing stored stays Idle and writes nothing`() = runTest(testScheduler) {
        val result = manager.stopAndSave()

        assertEquals(TrackingState.Idle, result)
        assertEquals(TrackingState.Idle, manager.currentState.value)
        assertEquals(emptyList(), store.savedStates)
        assertNull(store.stored)
        assertEquals(0, launcher.stopCallCount)
    }

    @Test
    fun `an already Finished session is returned unchanged and not written again`() = runTest(testScheduler) {
        manager.start(point1, ActivityType.Running)
        manager.stop()
        val finished = assertIs<TrackingState.Finished>(manager.currentState.value)

        val result = manager.stopAndSave()

        assertEquals(finished, result)
        assertEquals(finished, manager.currentState.value)
        assertEquals(emptyList(), store.savedStates)
        assertEquals(1, launcher.stopCallCount)
    }

    @Test
    fun `a stored Finished session is returned unchanged and not written again`() = runTest(testScheduler) {
        // As this version stores it: a Finished session has no current speed (#411).
        val finished = TrackingState.Finished(metrics().copy(currentSpeedMetersPerSecond = null))
        storeSession(finished)

        val result = manager.stopAndSave()

        assertEquals(finished, result)
        assertEquals(finished, store.stored)
        assertEquals(emptyList(), store.savedStates)
        assertEquals(0, launcher.stopCallCount)
    }

    @Test
    fun `a failing save is thrown and leaves the session Finished in memory`() = runTest(testScheduler) {
        manager.start(point1, ActivityType.Running)
        store.saveFailure = IllegalStateException("disk full")

        assertFailsWith<IllegalStateException> { manager.stopAndSave() }

        assertIs<TrackingState.Finished>(manager.currentState.value)
        assertEquals(emptyList(), store.savedStates)
    }

    @Test
    fun `a failing load is thrown and leaves the manager Idle`() = runTest(testScheduler) {
        store.loadFailure = IllegalStateException("unreadable")

        assertFailsWith<IllegalStateException> { manager.stopAndSave() }

        assertEquals(TrackingState.Idle, manager.currentState.value)
        assertEquals(emptyList(), store.savedStates)
    }

    @Test
    fun `the collector's later save of the same Finished state leaves the store Finished`() = runTest(testScheduler) {
        manager.start(point1, ActivityType.Running)
        val result = manager.stopAndSave()

        testScheduler.runCurrent()

        assertEquals(result, store.stored)
        assertEquals(result, store.savedStates.last())
    }

    private fun storeSession(state: TrackingState) {
        store.stored = state
        store.storedActivityType = ActivityType.Walking
        store.storedStartedAtEpochMillis = STARTED_AT
        store.storedPlannedRoute = listOf(point1, point2)
    }

    private fun metrics() = TrackingMetrics(
        elapsedMillis = 5_000L,
        lastUpdateElapsedRealtimeMillis = 9_000L,
        distanceMeters = 42.0,
        path = listOf(point1, point2),
        currentSpeedMetersPerSecond = 1.5f
    )

    private companion object {
        const val STARTED_AT = 1_700_000_000_000L
    }
}
