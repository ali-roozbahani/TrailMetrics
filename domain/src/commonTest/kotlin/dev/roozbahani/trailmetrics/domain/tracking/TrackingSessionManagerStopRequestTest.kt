package dev.roozbahani.trailmetrics.domain.tracking

import dev.roozbahani.trailmetrics.domain.fakes.FakeLocationRepository
import dev.roozbahani.trailmetrics.domain.fakes.FakeLogger
import dev.roozbahani.trailmetrics.domain.fakes.FakeTrackingServiceLauncher
import dev.roozbahani.trailmetrics.domain.fakes.FakeTrackingSessionStore
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.model.SessionEndedByItself
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.usecase.UpdateTrackingStateUseCase
import dev.roozbahani.trailmetrics.domain.util.Clock
import dev.roozbahani.trailmetrics.domain.util.SpeedCalculator
import kotlinx.coroutines.CompletableDeferred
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
import kotlin.test.assertFailsWith
import kotlin.test.assertIs
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** [TrackingSessionManager.stopRequest]: what opens and closes it, and that it never outlives its Paused session. */
@OptIn(ExperimentalCoroutinesApi::class)
class TrackingSessionManagerStopRequestTest {

    private val testScheduler = TestCoroutineScheduler()
    private val testScope = TestScope(StandardTestDispatcher(testScheduler))
    private val store = FakeTrackingSessionStore()
    private val clock = HookedClock()
    private val updates = MutableSharedFlow<LocationUpdate>()
    private val locationRepository = FakeLocationRepository(updates)
    private val launcher = FakeTrackingServiceLauncher()
    private val manager = newManager(locationRepository, launcher)

    private fun newManager(locations: FakeLocationRepository, serviceLauncher: FakeTrackingServiceLauncher) =
        TrackingSessionManager(
            locationRepository = locations,
            updateTrackingStateUseCase = UpdateTrackingStateUseCase(),
            trackingServiceLauncher = serviceLauncher,
            speedCalculator = SpeedCalculator(),
            clock = clock,
            logger = FakeLogger(),
            trackingSessionStore = store,
            scope = testScope
        )

    // region requestStop

    @Test
    fun `a request while Tracking pauses the session and remembers that it was recording`() = runTest(testScheduler) {
        startOnRoute()

        manager.requestStop()

        assertIs<TrackingState.Paused>(manager.currentState.value)
        assertEquals(StopRequest(wasRecording = true), manager.stopRequest.value)
    }

    @Test
    fun `the session is already Paused when the request opens`() = runTest(testScheduler) {
        startOnRoute()
        val statesAtOpen = mutableListOf<TrackingState>()
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
            manager.stopRequest.collect { if (it != null) statesAtOpen += manager.currentState.value }
        }

        manager.requestStop()

        assertIs<TrackingState.Paused>(statesAtOpen.single())
    }

    @Test
    fun `a request while Paused remembers that the session was not recording`() = runTest(testScheduler) {
        startOnRoute()
        manager.pause()
        val paused = manager.currentState.value

        manager.requestStop()

        assertEquals(StopRequest(wasRecording = false), manager.stopRequest.value)
        assertEquals(paused, manager.currentState.value)
    }

    @Test
    fun `a request while Idle or Finished opens nothing`() = runTest(testScheduler) {
        manager.requestStop()
        assertNull(manager.stopRequest.value)
        assertEquals(TrackingState.Idle, manager.currentState.value)

        startOnRoute()
        manager.stop()
        val finished = manager.currentState.value
        manager.requestStop()

        assertNull(manager.stopRequest.value)
        assertEquals(finished, manager.currentState.value)
    }

    @Test
    fun `a second request leaves the open one as it is`() = runTest(testScheduler) {
        startOnRoute()
        manager.requestStop()

        manager.requestStop()

        assertEquals(StopRequest(wasRecording = true), manager.stopRequest.value)
    }

    @Test
    fun `location updates stop at the request and start again on close and on resume`() = runTest(testScheduler) {
        startOnRoute()
        assertEquals(1, updates.subscriptionCount.value)

        manager.requestStop()
        testScheduler.runCurrent()
        assertEquals(0, updates.subscriptionCount.value, "still observing while the request is open")

        manager.closeStopRequest()
        testScheduler.runCurrent()
        assertEquals(1, updates.subscriptionCount.value, "after close")

        manager.requestStop()
        testScheduler.runCurrent()
        assertEquals(0, updates.subscriptionCount.value, "after the second request")
        manager.resume()
        testScheduler.runCurrent()
        assertEquals(1, updates.subscriptionCount.value, "after resume")
    }

    // endregion

    // region closing

    @Test
    fun `closing the request of a recording session records on and starts the service as resume does`() =
        runTest(testScheduler) {
            startOnRoute()
            manager.requestStop()

            manager.closeStopRequest()

            assertIs<TrackingState.Tracking>(manager.currentState.value)
            assertNull(manager.stopRequest.value)
            assertEquals(2, launcher.startCallCount)
        }

    @Test
    fun `closing the request of a paused session leaves it Paused`() = runTest(testScheduler) {
        startOnRoute()
        manager.pause()
        manager.requestStop()

        manager.closeStopRequest()
        testScheduler.runCurrent()

        assertIs<TrackingState.Paused>(manager.currentState.value)
        assertNull(manager.stopRequest.value)
        assertEquals(0, updates.subscriptionCount.value)
        assertEquals(1, launcher.startCallCount)
    }

    @Test
    fun `closing without an open request does nothing`() = runTest(testScheduler) {
        manager.closeStopRequest()
        assertEquals(TrackingState.Idle, manager.currentState.value)

        startOnRoute()
        manager.pause()
        manager.closeStopRequest()

        assertIs<TrackingState.Paused>(manager.currentState.value)
        assertEquals(1, launcher.startCallCount)
    }

    @Test
    fun `resume and stop and every discard and save close the request`() = runTest(testScheduler) {
        val answers = mapOf<String, suspend () -> Unit>(
            "resume" to { manager.resume() },
            "stop" to { manager.stop() },
            "discard" to { manager.discard() },
            "discardLiveOrStored" to { manager.discardLiveOrStored() },
            "clearSavedSession" to { manager.clearSavedSession() }
        )
        // discardLiveOrStored and clearSavedSession keep this manager from restoring, not from starting again.
        answers.forEach { (name, answer) ->
            startOnRoute()
            manager.requestStop()
            assertEquals(StopRequest(wasRecording = true), manager.stopRequest.value, "precondition of $name")

            answer()

            assertNull(manager.stopRequest.value, name)
            manager.discard()
        }
    }

    @Test
    fun `the request is closed before the session ends`() = runTest(testScheduler) {
        val requestsAtEnd = mutableListOf<StopRequest?>()
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
            manager.currentState.collect { state ->
                if (state is TrackingState.Idle || state is TrackingState.Finished) {
                    requestsAtEnd += manager.stopRequest.value
                }
            }
        }
        val endings = listOf<suspend () -> Unit>(
            { manager.stop() },
            { manager.discardLiveOrStored() },
            { manager.clearSavedSession() }
        )

        endings.forEach { end ->
            startOnRoute()
            manager.requestStop()
            end()
        }

        // The first Idle, then one end for each.
        assertEquals(listOf<StopRequest?>(null, null, null, null), requestsAtEnd)
    }

    @Test
    fun `a new session starts without a request`() = runTest(testScheduler) {
        startOnRoute()
        manager.requestStop()
        manager.stop()

        startOnRoute()

        assertIs<TrackingState.Tracking>(manager.currentState.value)
        assertNull(manager.stopRequest.value)
    }

    @Test
    fun `clearSession leaves the request of a Paused session open`() = runTest(testScheduler) {
        startOnRoute()
        manager.requestStop()

        manager.clearSession()

        assertIs<TrackingState.Paused>(manager.currentState.value)
        assertEquals(StopRequest(wasRecording = true), manager.stopRequest.value)
    }

    // endregion

    // region the stored session

    @Test
    fun `opening and closing a request never clears the stored session`() = runTest(testScheduler) {
        startOnRoute()

        manager.requestStop()
        testScheduler.runCurrent()
        assertIs<TrackingState.Paused>(store.stored)

        manager.closeStopRequest()
        testScheduler.runCurrent()
        assertIs<TrackingState.Tracking>(store.stored)
        assertEquals(0, store.clearCallCount)
    }

    @Test
    fun `after process death the session is Paused with no request`() = runTest(testScheduler) {
        startOnRoute()
        manager.requestStop()
        testScheduler.runCurrent()

        val nextProcess = newManager(FakeLocationRepository(), FakeTrackingServiceLauncher())
        nextProcess.restore()

        assertIs<TrackingState.Paused>(nextProcess.currentState.value)
        assertNull(nextProcess.stopRequest.value)
    }

    // endregion

    // region the route's end

    @Test
    fun `the route does not end while the request is open`() = runTest(testScheduler) {
        startOnRoute()
        fix(ROUTE[1])
        manager.requestStop()

        fix(ROUTE.last())

        assertIs<TrackingState.Paused>(manager.currentState.value)
        assertEquals(StopRequest(wasRecording = true), manager.stopRequest.value)
    }

    // The clock is read between the fix that reaches the end and the end itself, so the hook puts a Stop from another
    // thread exactly there.
    @Test
    fun `a request that pauses just before the route's end wins and the route ends after the close`() =
        runTest(testScheduler) {
            val events = mutableListOf<SessionEndedByItself>()
            backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
                manager.sessionsEndedByItself.toList(events)
            }
            startOnRoute()
            store.saveFailure = IllegalStateException("disk full")
            fix(ROUTE.first())
            assertTrue(manager.unsavedSessionWarning.isRaised.value, "precondition: a save failed")
            clock.onRead(2) { manager.requestStop() }

            fix(ROUTE.last())

            assertIs<TrackingState.Paused>(manager.currentState.value)
            assertEquals(StopRequest(wasRecording = true), manager.stopRequest.value)
            assertEquals(0, launcher.stopCallCount)
            assertEquals(emptyList(), events)
            assertTrue(manager.unsavedSessionWarning.isRaised.value, "the session goes on, and so does its warning")

            manager.closeStopRequest()
            testScheduler.runCurrent()
            fix(ROUTE.last())

            assertIs<TrackingState.Finished>(manager.currentState.value)
            assertEquals(1, launcher.stopCallCount)
            assertEquals(1, events.size)
        }

    @Test
    fun `a request opens nothing when the session finishes before it pauses`() = runTest(testScheduler) {
        startOnRoute()
        val requests = mutableListOf<StopRequest?>()
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) { manager.stopRequest.toList(requests) }
        clock.onRead(1) { manager.stop() }

        manager.requestStop()

        assertIs<TrackingState.Finished>(manager.currentState.value)
        assertEquals(listOf<StopRequest?>(null), requests)
    }

    // endregion

    // region requestStopLiveOrStored

    @Test
    fun `a request in a launched process restores the stored session first`() = runTest(testScheduler) {
        store.stored = TrackingState.Tracking(metrics())

        manager.requestStopLiveOrStored()
        testScheduler.runCurrent()

        val paused = assertIs<TrackingState.Paused>(manager.currentState.value)
        assertEquals(metrics().path, paused.metrics.path)
        assertEquals(StopRequest(wasRecording = false), manager.stopRequest.value)
        assertEquals(0, store.clearCallCount)
        assertEquals(0, locationRepository.observeCallCount)
        assertEquals(0, launcher.startCallCount)
    }

    @Test
    fun `a request with nothing stored does nothing`() = runTest(testScheduler) {
        manager.requestStopLiveOrStored()

        assertEquals(TrackingState.Idle, manager.currentState.value)
        assertNull(manager.stopRequest.value)
        assertEquals(emptyList(), store.savedStates)
    }

    @Test
    fun `a stored Finished session is restored without a request`() = runTest(testScheduler) {
        store.stored = TrackingState.Finished(metrics())

        manager.requestStopLiveOrStored()

        assertIs<TrackingState.Finished>(manager.currentState.value)
        assertNull(manager.stopRequest.value)
    }

    @Test
    fun `a request for a live session does not read the store`() = runTest(testScheduler) {
        startOnRoute()
        store.loadFailure = IllegalStateException("must not be read")

        manager.requestStopLiveOrStored()

        assertEquals(StopRequest(wasRecording = true), manager.stopRequest.value)
    }

    @Test
    fun `a failing load is thrown and loses nothing`() = runTest(testScheduler) {
        store.stored = TrackingState.Paused(metrics())
        store.loadFailure = IllegalStateException("unreadable")

        assertFailsWith<IllegalStateException> { manager.requestStopLiveOrStored() }

        assertEquals(TrackingState.Idle, manager.currentState.value)
        assertNull(manager.stopRequest.value)
        assertEquals(0, store.clearCallCount)
        store.loadFailure = null
        manager.requestStopLiveOrStored()
        assertEquals(StopRequest(wasRecording = false), manager.stopRequest.value)
    }

    @Test
    fun `a request while the launch's restore still reads waits for it and opens over its session`() =
        runTest(testScheduler) {
            store.stored = TrackingState.Paused(metrics())
            val loadGate = CompletableDeferred<Unit>()
            store.loadGate = loadGate
            val restore = async { manager.restore() }
            testScheduler.runCurrent()
            val request = launch { manager.requestStopLiveOrStored() }
            testScheduler.runCurrent()
            assertNull(manager.stopRequest.value)

            loadGate.complete(Unit)
            testScheduler.runCurrent()

            assertTrue(request.isCompleted)
            assertEquals(restore.await(), manager.currentState.value)
            assertIs<TrackingState.Paused>(manager.currentState.value)
            assertEquals(StopRequest(wasRecording = false), manager.stopRequest.value)
        }

    // endregion

    private fun startOnRoute() {
        manager.start(ROUTE.first(), ActivityType.Running, ROUTE)
        testScheduler.runCurrent()
    }

    private suspend fun fix(point: Coordinates) {
        updates.emit(LocationUpdate.Success(coordinates = point, speedMetersPerSecond = null, accuracyMeters = null))
        testScheduler.runCurrent()
    }

    private fun metrics() = TrackingMetrics(
        elapsedMillis = 5_000L,
        lastUpdateElapsedRealtimeMillis = 9_000L,
        distanceMeters = 42.0,
        path = ROUTE.take(2)
    )

    /** Runs a hook inside a read of the monotonic clock, where another thread's call could come in between. */
    private class HookedClock : Clock {
        private var readsUntilHook = 0
        private var hook: () -> Unit = {}

        /** [action] runs in the [read]th read from now, once. */
        fun onRead(read: Int, action: () -> Unit) {
            readsUntilHook = read
            hook = action
        }

        override fun nowMillis(): Long = 0L

        override fun elapsedRealtimeMillis(): Long {
            if (readsUntilHook > 0) {
                readsUntilHook--
                if (readsUntilHook == 0) hook()
            }
            return 0L
        }
    }

    private companion object {
        /** Four points ~111 m apart; the last one is the only one within 25 m of the end. */
        val ROUTE = listOf(0.0, 0.001, 0.002, 0.003).map { Coordinates(latitude = 52.0 + it, longitude = 13.0) }
    }
}
