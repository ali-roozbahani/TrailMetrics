package dev.roozbahani.trailmetrics.domain.tracking

import dev.roozbahani.trailmetrics.domain.fakes.FakeClock
import dev.roozbahani.trailmetrics.domain.fakes.FakeLocationRepository
import dev.roozbahani.trailmetrics.domain.fakes.FakeLogger
import dev.roozbahani.trailmetrics.domain.fakes.FakeTrackingServiceLauncher
import dev.roozbahani.trailmetrics.domain.fakes.FakeTrackingSessionStore
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.usecase.UpdateTrackingStateUseCase
import dev.roozbahani.trailmetrics.domain.util.SpeedCalculator
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestCoroutineScheduler
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * Nothing that was still under way when [TrackingSessionManager.discard] ran brings the session back, in memory or in
 * the store. What the discard itself does is in [TrackingSessionManagerPersistenceTest].
 */
class TrackingSessionManagerDiscardTest {

    private val point1 = Coordinates(51.336, 12.388)
    private val point2 = Coordinates(51.327, 12.394)
    private val testScheduler = TestCoroutineScheduler()
    private val testScope = TestScope(StandardTestDispatcher(testScheduler))
    private val store = FakeTrackingSessionStore()
    private val updates = MutableSharedFlow<LocationUpdate>(extraBufferCapacity = 4)
    private val manager = TrackingSessionManager(
        locationRepository = FakeLocationRepository(updates),
        updateTrackingStateUseCase = UpdateTrackingStateUseCase(),
        trackingServiceLauncher = FakeTrackingServiceLauncher(),
        speedCalculator = SpeedCalculator(),
        clock = FakeClock(),
        logger = FakeLogger(),
        trackingSessionStore = store,
        scope = testScope
    )

    @Test
    fun `a fix after the discard does not move the state`() = runTest(testScheduler) {
        manager.start(point1, ActivityType.Running)
        testScheduler.runCurrent()

        manager.discard()
        updates.emit(LocationUpdate.Success(point2, speedMetersPerSecond = null, accuracyMeters = null))
        testScheduler.runCurrent()

        assertEquals(TrackingState.Idle, manager.currentState.value)
        assertNull(store.stored)
    }

    @Test
    fun `a state the collector held while the discard cleared the store is not written back`() =
        runTest(testScheduler) {
            manager.start(point1, ActivityType.Running)
            testScheduler.runCurrent()
            val clearGate = CompletableDeferred<Unit>()
            store.clearGate = clearGate
            // The discard holds the store's lock while the clear is suspended.
            val discard = testScope.launch(start = CoroutineStart.UNDISPATCHED) { manager.discard() }
            // The collector takes the state the discard ended and waits for the lock with it.
            testScheduler.runCurrent()

            clearGate.complete(Unit)
            testScheduler.runCurrent()

            assertTrue(discard.isCompleted)
            assertEquals(TrackingState.Idle, manager.currentState.value)
            assertNull(store.stored, "the session came back")
        }

    // On two threads the discard can run wholly between the collector's read of a state and its save. A test
    // scheduler cannot stop the collector there, so this asks the saver itself.
    @Test
    fun `an older state than the discarded one is not saved after the clear`() = runTest(testScheduler) {
        manager.start(point1, ActivityType.Running)
        val older = manager.currentState.value
        val saver = SessionSaver(
            store,
            currentState = MutableStateFlow(TrackingState.Idle),
            sessionDetails = MutableStateFlow(null),
            unsavedSessionWarning = UnsavedSessionWarning(),
            logger = FakeLogger()
        )

        saver.persist(older)

        assertEquals(emptyList(), store.savedStates)
    }
}
