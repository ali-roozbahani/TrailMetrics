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
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestCoroutineScheduler
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertIs
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * [TrackingSessionManager.discardLiveOrStored], the Live Activity's Stop (owner decision of 2026-11-28: it
 * discards the session, as the in-app Stop does). The manager's state collector runs on [testScope]; a test
 * runs it (`runCurrent`) before it asserts on the store, so a save it still had pending would show.
 */
class TrackingSessionManagerDiscardLiveOrStoredTest {

    private val point1 = Coordinates(51.336, 12.388)
    private val point2 = Coordinates(51.327, 12.394)
    private val point3 = Coordinates(51.320, 12.400)
    private val testScheduler = TestCoroutineScheduler()
    private val testScope = TestScope(StandardTestDispatcher(testScheduler))
    private val store = FakeTrackingSessionStore()
    private val clock = FakeClock().also { it.setElapsedRealtimeValues(0L, 1_000L, 2_000L, 3_000L, 4_000L) }
    private val updates = MutableSharedFlow<LocationUpdate>(extraBufferCapacity = 4)
    private val locationRepository = FakeLocationRepository(updates)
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

    @OptIn(ExperimentalCoroutinesApi::class)
    @Test
    fun `a live Tracking session is discarded straight to Idle and the store is empty`() = runTest(testScheduler) {
        manager.start(point1, ActivityType.Cycling)
        testScheduler.runCurrent()
        val seen = mutableListOf<TrackingState>()
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) { manager.currentState.toList(seen) }

        manager.discardLiveOrStored()
        testScheduler.runCurrent()

        assertEquals(TrackingState.Idle, manager.currentState.value)
        assertTrue(seen.none { it is TrackingState.Finished }, "passed through Finished: $seen")
        assertNull(store.stored)
        assertEquals(1, launcher.stopCallCount)
        assertNull(manager.sessionDetails.value)
        assertNull(manager.routeProgress.value)
    }

    @Test
    fun `a live Paused session is discarded and the store is empty`() = runTest(testScheduler) {
        manager.start(point1, ActivityType.Running)
        manager.pause()
        testScheduler.runCurrent()

        manager.discardLiveOrStored()
        testScheduler.runCurrent()

        assertEquals(TrackingState.Idle, manager.currentState.value)
        assertNull(store.stored)
        assertEquals(1, launcher.stopCallCount)
    }

    @Test
    fun `an Idle manager restores a stored Paused session and discards it and leaves nothing to restore`() =
        runTest(testScheduler) {
            storeSession(TrackingState.Paused(metrics()))

            manager.discardLiveOrStored()
            testScheduler.runCurrent()

            assertEquals(TrackingState.Idle, manager.currentState.value)
            assertNull(store.stored)
            assertEquals(0, locationRepository.observeCallCount)
            assertEquals(0, launcher.startCallCount)
            assertEquals(TrackingState.Idle, manager.restore())
            assertEquals(TrackingState.Idle, newManagerOnTheSameStore().restore())
        }

    @Test
    fun `an Idle manager restores a stored Tracking session and discards it`() = runTest(testScheduler) {
        storeSession(TrackingState.Tracking(metrics()))

        manager.discardLiveOrStored()
        testScheduler.runCurrent()

        assertEquals(TrackingState.Idle, manager.currentState.value)
        assertNull(store.stored)
        assertEquals(0, locationRepository.observeCallCount)
    }

    @Test
    fun `an Idle manager with nothing stored stays Idle and touches nothing`() = runTest(testScheduler) {
        manager.discardLiveOrStored()

        assertEquals(TrackingState.Idle, manager.currentState.value)
        assertEquals(0, store.clearCallCount)
        assertEquals(emptyList(), store.savedStates)
        assertEquals(0, launcher.stopCallCount)
    }

    @Test
    fun `a session that already finished by itself is discarded too`() = runTest(testScheduler) {
        manager.start(point1, ActivityType.Running)
        manager.stop()
        testScheduler.runCurrent()

        manager.discardLiveOrStored()
        testScheduler.runCurrent()

        assertEquals(TrackingState.Idle, manager.currentState.value)
        assertNull(store.stored)
        // The service was stopped when the session finished, and is not stopped a second time.
        assertEquals(1, launcher.stopCallCount)
    }

    @Test
    fun `a failing clear is thrown and leaves the restored session in memory and in the store`() =
        runTest(testScheduler) {
            val paused = TrackingState.Paused(metrics().copy(currentSpeedMetersPerSecond = null))
            storeSession(paused)
            store.clearFailure = IllegalStateException("disk full")

            assertFailsWith<IllegalStateException> { manager.discardLiveOrStored() }
            testScheduler.runCurrent()

            assertEquals(paused, manager.currentState.value)
            assertEquals(paused, store.stored)
            store.clearFailure = null
            assertEquals(paused, newManagerOnTheSameStore().restore())
        }

    @Test
    fun `a failing clear of a live session is thrown and the session goes on`() = runTest(testScheduler) {
        manager.start(point1, ActivityType.Running)
        testScheduler.runCurrent()
        store.clearFailure = IllegalStateException("disk full")

        assertFailsWith<IllegalStateException> { manager.discardLiveOrStored() }

        assertIs<TrackingState.Tracking>(manager.currentState.value)
        assertEquals(0, launcher.stopCallCount)
    }

    @Test
    fun `a failing load is thrown and leaves the manager Idle and the store as it was`() = runTest(testScheduler) {
        storeSession(TrackingState.Paused(metrics()))
        store.loadFailure = IllegalStateException("unreadable")

        assertFailsWith<IllegalStateException> { manager.discardLiveOrStored() }

        assertEquals(TrackingState.Idle, manager.currentState.value)
        assertEquals(0, store.clearCallCount)
    }

    @Test
    fun `a fix after the discard does not move the state`() = runTest(testScheduler) {
        manager.start(point1, ActivityType.Running)
        testScheduler.runCurrent()

        manager.discardLiveOrStored()
        updates.emit(fix(point2))
        testScheduler.runCurrent()

        assertEquals(TrackingState.Idle, manager.currentState.value)
        assertNull(store.stored)
    }

    @Test
    fun `an older state the collector held while the store was cleared is not written back`() =
        runTest(testScheduler) {
            manager.start(point1, ActivityType.Running)
            testScheduler.runCurrent()
            val clearGate = CompletableDeferred<Unit>()
            store.clearGate = clearGate
            // The discard holds the store's lock while the clear is suspended.
            val discard = testScope.launch { manager.discardLiveOrStored() }
            testScheduler.runCurrent()
            // A fix: the collector takes its state and waits for the lock with it.
            updates.emit(fix(point2))
            testScheduler.runCurrent()
            // A newer fix, which is the state the discard then ends.
            updates.emit(fix(point3))
            testScheduler.runCurrent()

            clearGate.complete(Unit)
            testScheduler.runCurrent()

            assertTrue(discard.isCompleted)
            assertEquals(TrackingState.Idle, manager.currentState.value)
            assertNull(store.stored, "the session came back: ${store.savedStates.last()}")
        }

    private fun newManagerOnTheSameStore() = TrackingSessionManager(
        locationRepository = FakeLocationRepository(),
        updateTrackingStateUseCase = UpdateTrackingStateUseCase(),
        trackingServiceLauncher = FakeTrackingServiceLauncher(),
        speedCalculator = SpeedCalculator(),
        clock = FakeClock(),
        logger = FakeLogger(),
        trackingSessionStore = store,
        scope = testScope
    )

    private fun fix(coordinates: Coordinates) =
        LocationUpdate.Success(coordinates = coordinates, speedMetersPerSecond = null, accuracyMeters = null)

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
