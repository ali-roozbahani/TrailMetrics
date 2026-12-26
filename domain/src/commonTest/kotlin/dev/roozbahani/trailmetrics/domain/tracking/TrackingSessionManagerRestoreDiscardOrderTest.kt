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
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.async
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestCoroutineScheduler
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * The launch's [TrackingSessionManager.restore] and a [TrackingSessionManager.discard] in one process (main's red run
 * 46202062189 on ff13900: the restore set the discarded session back in memory). A discarded session does not come
 * back: the manager ends Idle, with no session details, and the store is empty.
 */
class TrackingSessionManagerRestoreDiscardOrderTest {

    private val point1 = Coordinates(51.336, 12.388)
    private val point2 = Coordinates(51.327, 12.394)
    private val testScheduler = TestCoroutineScheduler()
    private val testScope = TestScope(StandardTestDispatcher(testScheduler))
    private val store = FakeTrackingSessionStore().also {
        it.stored = TrackingState.Paused(
            TrackingMetrics(
                elapsedMillis = 300_000L,
                lastUpdateElapsedRealtimeMillis = 300_000L,
                distanceMeters = 400.0,
                path = listOf(point1, point2)
            )
        )
        it.storedActivityType = ActivityType.Walking
        it.storedStartedAtEpochMillis = 1_700_000_000_000L
    }
    private val manager = TrackingSessionManager(
        locationRepository = FakeLocationRepository(),
        updateTrackingStateUseCase = UpdateTrackingStateUseCase(),
        trackingServiceLauncher = FakeTrackingServiceLauncher(),
        speedCalculator = SpeedCalculator(),
        clock = FakeClock(),
        logger = FakeLogger(),
        trackingSessionStore = store,
        scope = testScope
    )

    @Test
    fun `a restore that waits for a discard's clear finds nothing to restore`() = runTest(testScheduler) {
        val clearGate = CompletableDeferred<Unit>()
        store.clearGate = clearGate
        val discard = launch { manager.discard() }
        testScheduler.runCurrent()
        // The session is still in the store: a restore that did not wait for the store's lock would read it.
        val restore = async { manager.restore() }
        testScheduler.runCurrent()

        clearGate.complete(Unit)
        testScheduler.runCurrent()

        assertTrue(discard.isCompleted)
        assertEquals(TrackingState.Idle, restore.await())
        assertEquals(TrackingState.Idle, manager.currentState.value, "the discarded session came back")
        assertNull(manager.sessionDetails.value)
        assertNull(store.stored)
    }

    @Test
    fun `a discard after the launch's restore ends the restored session`() = runTest(testScheduler) {
        assertIs<TrackingState.Paused>(manager.restore())
        testScheduler.runCurrent()

        manager.discard()
        testScheduler.runCurrent()

        assertEquals(TrackingState.Idle, manager.currentState.value)
        assertNull(manager.sessionDetails.value)
        assertNull(store.stored)
        assertEquals(TrackingState.Idle, manager.restore(), "this process does not restore it again")
    }

    @Test
    fun `a discard before the launch's restore leaves nothing to restore`() = runTest(testScheduler) {
        manager.discard()
        testScheduler.runCurrent()

        assertEquals(TrackingState.Idle, manager.restore())
        assertNull(manager.sessionDetails.value)
        assertNull(store.stored)
    }
}
