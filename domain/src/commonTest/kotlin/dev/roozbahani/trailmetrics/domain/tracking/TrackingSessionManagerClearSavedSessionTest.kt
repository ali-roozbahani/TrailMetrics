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
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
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
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** [clearSavedSession]: the end of a session whose activity was saved. */
class TrackingSessionManagerClearSavedSessionTest {

    private val point1 = Coordinates(51.336, 12.388)
    private val point2 = Coordinates(51.327, 12.394)
    private val plan = listOf(point1, Coordinates(51.3315, 12.391), point2)
    private val testScheduler = TestCoroutineScheduler()
    private val testScope = TestScope(StandardTestDispatcher(testScheduler))
    private val store = FakeTrackingSessionStore()
    private val logger = FakeLogger()
    private val launcher = FakeTrackingServiceLauncher()
    private val updates = MutableSharedFlow<LocationUpdate>()
    private val clock = FakeClock().also { it.setElapsedRealtimeValues(0L, 1_000L, 2_000L, 3_000L, 4_000L, 5_000L) }
    private val manager = newManager()

    private fun newManager() = TrackingSessionManager(
        locationRepository = FakeLocationRepository(updates),
        updateTrackingStateUseCase = UpdateTrackingStateUseCase(),
        trackingServiceLauncher = launcher,
        speedCalculator = SpeedCalculator(),
        clock = clock,
        logger = logger,
        trackingSessionStore = store,
        scope = testScope
    )

    /** A session on a plan with one fix, so it has details and progress to lose. */
    private suspend fun startWithOneFix() {
        manager.start(point1, ActivityType.Running, plan)
        testScheduler.runCurrent()
        updates.emit(LocationUpdate.Success(plan[1], speedMetersPerSecond = null, accuracyMeters = null))
        testScheduler.runCurrent()
    }

    @OptIn(ExperimentalCoroutinesApi::class)
    @Test
    fun `a Paused session goes straight to Idle and leaves nothing behind`() = runTest(testScheduler) {
        startWithOneFix()
        manager.requestStop()
        testScheduler.runCurrent()
        assertNotNull(manager.routeProgress.value)
        val seen = mutableListOf<TrackingState>()
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) { manager.currentState.toList(seen) }

        manager.clearSavedSession()
        testScheduler.runCurrent()

        assertIs<TrackingState.Paused>(seen.first())
        assertEquals(listOf(TrackingState.Idle), seen.drop(1))
        assertNull(store.stored)
        assertNull(manager.sessionDetails.value)
        assertNull(manager.routeProgress.value)
        assertNull(manager.stopRequest.value)
        assertEquals(1, launcher.stopCallCount)
        assertEquals(TrackingState.Idle, manager.restore())
    }

    @Test
    fun `the unsaved warning of a Paused session ends with it`() = runTest(testScheduler) {
        store.saveFailure = IllegalStateException("disk full")
        startWithOneFix()
        manager.requestStop()
        testScheduler.runCurrent()
        assertTrue(manager.unsavedSessionWarning.isRaised.value)

        manager.clearSavedSession()

        assertFalse(manager.unsavedSessionWarning.isRaised.value)
    }

    @Test
    fun `a save still pending when a Paused session is cleared does not bring it back`() = runTest(testScheduler) {
        startWithOneFix()
        manager.requestStop()

        // The collector has not saved the Paused state yet.
        manager.clearSavedSession()
        testScheduler.runCurrent()

        assertNull(store.stored)
    }

    @Test
    fun `a pause saved while the clear runs does not bring the session back`() = runTest(testScheduler) {
        startWithOneFix()
        manager.requestStop()
        val gate = CompletableDeferred<Unit>()
        store.clearGate = gate
        val clearing = testScope.launch(start = CoroutineStart.UNDISPATCHED) {
            manager.clearSavedSession()
        }
        testScheduler.runCurrent()

        gate.complete(Unit)
        testScheduler.runCurrent()

        assertTrue(clearing.isCompleted)
        assertEquals(TrackingState.Idle, manager.currentState.value)
        assertNull(store.stored)
    }

    @Test
    fun `a Finished session goes to Idle without stopping the service a second time`() = runTest(testScheduler) {
        startWithOneFix()
        manager.stop()
        testScheduler.runCurrent()

        manager.clearSavedSession()

        assertEquals(TrackingState.Idle, manager.currentState.value)
        assertNull(store.stored)
        assertEquals(1, launcher.stopCallCount)
    }

    @Test
    fun `a Tracking session is not touched in memory or in the store`() = runTest(testScheduler) {
        startWithOneFix()
        val tracking = manager.currentState.value

        manager.clearSavedSession()
        testScheduler.runCurrent()

        assertEquals(tracking, manager.currentState.value)
        assertEquals(tracking, store.stored)
        assertEquals(0, store.clearCallCount)
        assertEquals(0, launcher.stopCallCount)
    }

    @Test
    fun `a session resumed while the clear runs goes on and is stored again`() = runTest(testScheduler) {
        startWithOneFix()
        manager.requestStop()
        testScheduler.runCurrent()
        val gate = CompletableDeferred<Unit>()
        store.clearGate = gate
        val clearing = launch { manager.clearSavedSession() }
        testScheduler.runCurrent()

        manager.resume()
        gate.complete(Unit)
        testScheduler.runCurrent()

        assertTrue(clearing.isCompleted)
        assertIs<TrackingState.Tracking>(manager.currentState.value)
        assertEquals(manager.currentState.value, store.stored)
        assertEquals(ActivityType.Running, manager.sessionDetails.value?.activityType)
        assertEquals(0, launcher.stopCallCount)
    }

    @Test
    fun `a failing clear is logged and the session still ends in this process`() = runTest(testScheduler) {
        startWithOneFix()
        manager.requestStop()
        testScheduler.runCurrent()
        store.clearFailure = IllegalStateException("disk full")

        manager.clearSavedSession()

        assertEquals(TrackingState.Idle, manager.currentState.value)
        assertTrue(
            logger.loggedMessages.any { it.second == "Clearing the stored session failed: IllegalStateException" },
            logger.loggedMessages.toString()
        )
        assertEquals(TrackingState.Idle, manager.restore(), "the saved session came back")
    }

    @Test
    fun `a restore that waits for the clear does not bring the session back when the clear fails`() =
        runTest(testScheduler) {
            startWithOneFix()
            manager.requestStop()
            testScheduler.runCurrent()
            val gate = CompletableDeferred<Unit>()
            store.clearGate = gate
            store.clearFailure = IllegalStateException("disk full")
            val clearing = launch { manager.clearSavedSession() }
            testScheduler.runCurrent()
            val restoring = async { manager.restore() }
            testScheduler.runCurrent()

            gate.complete(Unit)
            testScheduler.runCurrent()

            assertTrue(clearing.isCompleted)
            restoring.await()
            assertEquals(TrackingState.Idle, manager.currentState.value)
        }

    @Test
    fun `the clear completes when its caller is cancelled`() = runTest(testScheduler) {
        startWithOneFix()
        manager.requestStop()
        testScheduler.runCurrent()
        val gate = CompletableDeferred<Unit>()
        store.clearGate = gate
        val clearing = launch { manager.clearSavedSession() }
        testScheduler.runCurrent()

        clearing.cancel()
        gate.complete(Unit)
        testScheduler.runCurrent()

        assertEquals(TrackingState.Idle, manager.currentState.value)
        assertNull(store.stored)
    }

    @Test
    fun `a new session can start and is stored after a saved one was cleared`() = runTest(testScheduler) {
        startWithOneFix()
        manager.requestStop()
        manager.clearSavedSession()
        testScheduler.runCurrent()

        manager.start(point2, ActivityType.Cycling)
        testScheduler.runCurrent()

        assertIs<TrackingState.Tracking>(manager.currentState.value)
        assertIs<TrackingState.Tracking>(store.stored)
        assertEquals(ActivityType.Cycling, store.storedActivityType)
    }
}
