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
import kotlinx.coroutines.async
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestCoroutineScheduler
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertIs
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** What [TrackingSessionManager] writes to its [TrackingSessionStore], and what restore reads back. */
class TrackingSessionManagerPersistenceTest {

    private val point1 = Coordinates(51.336, 12.388)
    private val point2 = Coordinates(51.327, 12.394)
    private val testScheduler = TestCoroutineScheduler()
    private val testScope = TestScope(StandardTestDispatcher(testScheduler))
    private val store = FakeTrackingSessionStore()
    private val logger = FakeLogger()
    private val clock = FakeClock().also { it.setElapsedRealtimeValues(0L, 1_000L, 2_000L, 3_000L, 4_000L) }
    private val locationRepository = FakeLocationRepository()
    private val launcher = FakeTrackingServiceLauncher()
    private val updates = MutableSharedFlow<LocationUpdate>()
    private val manager = newManager()

    private fun newManager(
        locationRepository: FakeLocationRepository = this.locationRepository,
        launcher: FakeTrackingServiceLauncher = this.launcher
    ) = TrackingSessionManager(
        locationRepository = locationRepository,
        updateTrackingStateUseCase = UpdateTrackingStateUseCase(),
        trackingServiceLauncher = launcher,
        speedCalculator = SpeedCalculator(),
        clock = clock,
        logger = logger,
        trackingSessionStore = store,
        scope = testScope
    )

    @Test
    fun `every state the manager moves to is saved in order`() = runTest(testScheduler) {
        locationRepository.setUpdatesFlow(updates)
        val seen = mutableListOf<TrackingState>()

        manager.start(point1, ActivityType.Running)
        testScheduler.runCurrent()
        seen += manager.currentState.value
        emitFix(point2)
        seen += manager.currentState.value
        manager.pause()
        testScheduler.runCurrent()
        seen += manager.currentState.value
        manager.resume()
        testScheduler.runCurrent()
        seen += manager.currentState.value
        manager.stop()
        testScheduler.runCurrent()
        seen += manager.currentState.value

        assertEquals(seen, store.savedStates)
        assertIs<TrackingState.Finished>(store.savedStates.last())
    }

    @Test
    fun `Idle is never saved`() = runTest(testScheduler) {
        testScheduler.runCurrent()

        assertEquals(emptyList(), store.savedStates)
    }

    @Test
    fun `a second manager over the same store restores a tracking session as Paused with the same metrics`() =
        runTest(testScheduler) {
            locationRepository.setUpdatesFlow(updates)
            manager.start(point1, ActivityType.Running)
            testScheduler.runCurrent()
            emitFix(point2)
            val metrics = assertIs<TrackingState.Tracking>(manager.currentState.value).metrics
            val secondLocationRepository = FakeLocationRepository()
            val secondLauncher = FakeTrackingServiceLauncher()
            val restoredManager = newManager(secondLocationRepository, secondLauncher)

            val restored = restoredManager.restore()

            assertEquals(TrackingState.Paused(metrics), restored)
            assertEquals(restored, restoredManager.currentState.value)
            assertEquals(0, secondLocationRepository.observeCallCount)
            assertEquals(0, secondLauncher.startCallCount)
        }

    @Test
    fun `start saves the activity type and the start time with every state`() = runTest(testScheduler) {
        locationRepository.setUpdatesFlow(updates)
        clock.setWallClockValues(STARTED_AT)

        manager.start(point1, ActivityType.Cycling)
        testScheduler.runCurrent()
        emitFix(point2)
        manager.pause()
        testScheduler.runCurrent()

        assertEquals(SessionDetails(ActivityType.Cycling, STARTED_AT), manager.sessionDetails.value)
        assertEquals(ActivityType.Cycling, store.storedActivityType)
        assertEquals(STARTED_AT, store.storedStartedAtEpochMillis)
        assertEquals(3, store.savedStates.size)
    }

    @Test
    fun `restore returns the stored type and start time and a second manager saves them again`() =
        runTest(testScheduler) {
            locationRepository.setUpdatesFlow(updates)
            clock.setWallClockValues(STARTED_AT)
            manager.start(point1, ActivityType.Walking)
            testScheduler.runCurrent()
            // The restored manager must take the start time from the store, not read the clock again.
            clock.setWallClockValues(STARTED_AT + 3_600_000)
            val restoredManager = newManager(FakeLocationRepository(), FakeTrackingServiceLauncher())

            restoredManager.restore()
            restoredManager.resume()
            testScheduler.runCurrent()

            assertEquals(SessionDetails(ActivityType.Walking, STARTED_AT), restoredManager.sessionDetails.value)
            assertIs<TrackingState.Tracking>(store.stored)
            assertEquals(ActivityType.Walking, store.storedActivityType)
            assertEquals(STARTED_AT, store.storedStartedAtEpochMillis)
        }

    @Test
    fun `start on a planned route keeps the plan in the details and saves it with every state`() =
        runTest(testScheduler) {
            locationRepository.setUpdatesFlow(updates)
            clock.setWallClockValues(STARTED_AT)
            val plan = listOf(point1, point2)
            // Halfway along the plan, about 500 m from its end, so the fix does not complete the session.
            val midway = Coordinates(51.3315, 12.391)

            manager.start(point1, ActivityType.Walking, plan)
            testScheduler.runCurrent()
            emitFix(midway)
            manager.pause()
            testScheduler.runCurrent()

            assertEquals(SessionDetails(ActivityType.Walking, STARTED_AT, plan), manager.sessionDetails.value)
            assertEquals(plan, store.storedPlannedRoute)
            assertEquals(3, store.savedStates.size)
        }

    @Test
    fun `restore returns the stored plan and a second manager saves it again`() = runTest(testScheduler) {
        locationRepository.setUpdatesFlow(updates)
        clock.setWallClockValues(STARTED_AT)
        val plan = listOf(point1, point2)
        manager.start(point1, ActivityType.Walking, plan)
        testScheduler.runCurrent()
        store.storedPlannedRoute = plan
        val restoredManager = newManager(FakeLocationRepository(), FakeTrackingServiceLauncher())

        restoredManager.restore()
        // The stored plan is cleared in the store so that only the restored manager can write it back.
        store.storedPlannedRoute = emptyList()
        restoredManager.resume()
        testScheduler.runCurrent()

        assertEquals(plan, restoredManager.sessionDetails.value?.plannedRoute)
        assertEquals(plan, store.storedPlannedRoute)
    }

    @Test
    fun `a session started without a plan has an empty plan`() = runTest(testScheduler) {
        locationRepository.setUpdatesFlow(updates)

        manager.start(point1, ActivityType.Walking)
        testScheduler.runCurrent()

        assertEquals(emptyList(), manager.sessionDetails.value?.plannedRoute)
        assertEquals(emptyList(), store.storedPlannedRoute)
    }

    @Test
    fun `a stored session without a type or start time restores with both null`() = runTest(testScheduler) {
        store.stored = TrackingState.Paused(metrics())

        manager.restore()

        assertEquals(SessionDetails(null, null), manager.sessionDetails.value)
    }

    @Test
    fun `restore without a stored session leaves the details null`() = runTest(testScheduler) {
        manager.restore()

        assertNull(manager.sessionDetails.value)
    }

    @Test
    fun `restore does not replace the details of a session started while it loads`() = runTest(testScheduler) {
        store.stored = TrackingState.Paused(metrics())
        store.storedActivityType = ActivityType.Walking
        store.storedStartedAtEpochMillis = STARTED_AT
        clock.setWallClockValues(STARTED_AT + 5)
        val gate = CompletableDeferred<Unit>()
        store.loadGate = gate
        val restoring = async { manager.restore() }
        testScheduler.runCurrent()

        manager.start(point1, ActivityType.Running)
        gate.complete(Unit)
        restoring.await()

        assertEquals(SessionDetails(ActivityType.Running, STARTED_AT + 5), manager.sessionDetails.value)
    }

    @Test
    fun `a paused session is restored as Paused`() = runTest(testScheduler) {
        // No speed: a paused session has none (the cases below restore one that was stored with a speed).
        val metrics = metrics().copy(currentSpeedMetersPerSecond = null)
        store.stored = TrackingState.Paused(metrics)

        assertEquals(TrackingState.Paused(metrics), manager.restore())
    }

    @Test
    fun `a paused session stored with a speed is restored without one`() = runTest(testScheduler) {
        val metrics = metrics().copy(currentSpeedMetersPerSecond = 3.1f)
        store.stored = TrackingState.Paused(metrics)

        assertEquals(TrackingState.Paused(metrics.copy(currentSpeedMetersPerSecond = null)), manager.restore())
    }

    @Test
    fun `a tracking session stored with a speed is restored as Paused without one`() = runTest(testScheduler) {
        val metrics = metrics().copy(currentSpeedMetersPerSecond = 3.1f)
        store.stored = TrackingState.Tracking(metrics)

        assertEquals(TrackingState.Paused(metrics.copy(currentSpeedMetersPerSecond = null)), manager.restore())
    }

    @Test
    fun `a finished session stays Finished and starts nothing`() = runTest(testScheduler) {
        // No speed: a finished session has none (the case below restores one that was stored with a speed).
        val metrics = metrics().copy(currentSpeedMetersPerSecond = null)
        store.stored = TrackingState.Finished(metrics)

        val restored = manager.restore()

        assertEquals(TrackingState.Finished(metrics), restored)
        assertEquals(TrackingState.Finished(metrics), manager.currentState.value)
        assertEquals(0, locationRepository.observeCallCount)
        assertEquals(0, launcher.startCallCount)
    }

    @Test
    fun `a finished session stored with a speed is restored without one`() = runTest(testScheduler) {
        val metrics = metrics().copy(currentSpeedMetersPerSecond = 3.1f)
        store.stored = TrackingState.Finished(metrics)

        assertEquals(TrackingState.Finished(metrics.copy(currentSpeedMetersPerSecond = null)), manager.restore())
    }

    @Test
    fun `restore without a stored session is Idle`() = runTest(testScheduler) {
        assertEquals(TrackingState.Idle, manager.restore())
        assertEquals(TrackingState.Idle, manager.currentState.value)
    }

    @Test
    fun `restore does not replace a session that is already running`() = runTest(testScheduler) {
        store.stored = TrackingState.Finished(metrics())
        manager.start(point1, ActivityType.Running)
        testScheduler.runCurrent()
        val running = manager.currentState.value

        assertEquals(running, manager.restore())
        assertEquals(running, manager.currentState.value)
    }

    @Test
    fun `a session started while restore loads is not replaced`() = runTest(testScheduler) {
        store.stored = TrackingState.Finished(metrics())
        val gate = CompletableDeferred<Unit>()
        store.loadGate = gate
        val restoring = async { manager.restore() }
        testScheduler.runCurrent()

        manager.start(point1, ActivityType.Running)
        gate.complete(Unit)
        val result = restoring.await()

        assertIs<TrackingState.Tracking>(result)
        assertEquals(result, manager.currentState.value)
    }

    @Test
    fun `a failing load propagates out of restore and leaves the state Idle`() = runTest(testScheduler) {
        store.loadFailure = IllegalStateException("unreadable")

        assertFailsWith<IllegalStateException> { manager.restore() }
        assertEquals(TrackingState.Idle, manager.currentState.value)
    }

    @Test
    fun `clearSession clears the store`() = runTest(testScheduler) {
        store.stored = TrackingState.Finished(metrics())

        manager.clearSession()

        assertEquals(1, store.clearCallCount)
        assertEquals(null, store.stored)
    }

    @Test
    fun `a save still pending when the session is cleared does not bring it back`() = runTest(testScheduler) {
        manager.start(point1, ActivityType.Running)
        manager.stop()

        manager.clearSession()
        testScheduler.runCurrent()

        assertEquals(null, store.stored)
    }

    @Test
    fun `a new session after clearSession is saved again`() = runTest(testScheduler) {
        manager.start(point1, ActivityType.Running)
        manager.stop()
        manager.clearSession()
        testScheduler.runCurrent()

        manager.start(point2, ActivityType.Running)
        testScheduler.runCurrent()

        assertIs<TrackingState.Tracking>(store.stored)
    }

    @Test
    fun `clearSession returns a Finished session to Idle and drops the details`() = runTest(testScheduler) {
        manager.start(point1, ActivityType.Running)
        manager.stop()
        testScheduler.runCurrent()
        assertIs<TrackingState.Finished>(manager.currentState.value)

        manager.clearSession()
        testScheduler.runCurrent()

        assertEquals(TrackingState.Idle, manager.currentState.value)
        assertNull(manager.sessionDetails.value)
        assertNull(store.stored)
    }

    @Test
    fun `clearSession returns a restored Finished session to Idle`() = runTest(testScheduler) {
        store.stored = TrackingState.Finished(metrics())
        store.storedActivityType = ActivityType.Walking
        store.storedStartedAtEpochMillis = STARTED_AT
        manager.restore()

        manager.clearSession()

        assertEquals(TrackingState.Idle, manager.currentState.value)
        assertNull(manager.sessionDetails.value)
    }

    @Test
    fun `clearSession leaves a Tracking or Paused session alone`() = runTest(testScheduler) {
        manager.start(point1, ActivityType.Running)
        testScheduler.runCurrent()
        val tracking = manager.currentState.value
        val details = manager.sessionDetails.value

        manager.clearSession()
        assertEquals(tracking, manager.currentState.value)
        assertEquals(details, manager.sessionDetails.value)

        manager.pause()
        testScheduler.runCurrent()
        val paused = manager.currentState.value
        manager.clearSession()

        assertIs<TrackingState.Paused>(paused)
        assertEquals(paused, manager.currentState.value)
        assertEquals(details, manager.sessionDetails.value)
    }

    @Test
    fun `a second session can start and is saved after the first was cleared`() = runTest(testScheduler) {
        manager.start(point1, ActivityType.Running)
        manager.stop()
        manager.clearSession()
        testScheduler.runCurrent()

        manager.start(point2, ActivityType.Cycling)
        testScheduler.runCurrent()

        assertIs<TrackingState.Tracking>(manager.currentState.value)
        assertEquals(ActivityType.Cycling, manager.sessionDetails.value?.activityType)
        assertEquals(ActivityType.Cycling, store.storedActivityType)
    }

    @Test
    fun `a failing clear still returns a Finished session to Idle and a second session can start`() =
        runTest(testScheduler) {
            manager.start(point1, ActivityType.Running)
            manager.stop()
            testScheduler.runCurrent()
            store.clearFailure = IllegalStateException("disk full")

            manager.clearSession()
            testScheduler.runCurrent()

            assertEquals(TrackingState.Idle, manager.currentState.value)
            assertNull(manager.sessionDetails.value)
            assertTrue(
                logger.loggedMessages.any { it.second == "Clearing the stored session failed: IllegalStateException" },
                logger.loggedMessages.toString()
            )
            // The stored row stays, to be offered again by the next restore.
            assertIs<TrackingState.Finished>(store.stored)

            store.clearFailure = null
            manager.start(point2, ActivityType.Cycling)
            testScheduler.runCurrent()
            assertIs<TrackingState.Tracking>(manager.currentState.value)
            assertEquals(ActivityType.Cycling, manager.sessionDetails.value?.activityType)
        }

    @Test
    fun `after a failing clear this manager does not restore the row but the next process does`() =
        runTest(testScheduler) {
            manager.start(point1, ActivityType.Running)
            manager.stop()
            testScheduler.runCurrent()
            store.clearFailure = IllegalStateException("disk full")
            manager.clearSession()

            assertEquals(TrackingState.Idle, manager.restore())
            assertEquals(TrackingState.Idle, manager.currentState.value)

            val nextProcess = newManager(FakeLocationRepository(), FakeTrackingServiceLauncher())
            assertIs<TrackingState.Finished>(nextProcess.restore())
        }

    @Test
    fun `a failing clear leaves a Tracking session alone`() = runTest(testScheduler) {
        manager.start(point1, ActivityType.Running)
        testScheduler.runCurrent()
        val tracking = manager.currentState.value
        store.clearFailure = IllegalStateException("disk full")

        manager.clearSession()

        assertEquals(tracking, manager.currentState.value)
        assertEquals(ActivityType.Running, manager.sessionDetails.value?.activityType)
    }

    @Test
    fun `resume after restore starts the location observation and the service once`() =
        runTest(testScheduler) {
            manager.start(point1, ActivityType.Running)
            testScheduler.runCurrent()
            val secondLocationRepository = FakeLocationRepository().also { it.setUpdatesFlow(updates) }
            val secondLauncher = FakeTrackingServiceLauncher()
            val restoredManager = newManager(secondLocationRepository, secondLauncher)
            restoredManager.restore()
            assertEquals(0, secondLocationRepository.observeCallCount)

            restoredManager.resume()
            testScheduler.runCurrent()
            emitFix(point2)

            assertEquals(1, secondLocationRepository.observeCallCount)
            val tracking = assertIs<TrackingState.Tracking>(restoredManager.currentState.value)
            assertEquals(listOf(point1, point2), tracking.metrics.path)
            assertEquals(1, secondLauncher.startCallCount)
        }

    @Test
    fun `a restored session's resume starts a new segment at its first fix`() = runTest(testScheduler) {
        val point3 = Coordinates(51.328, 12.395)
        locationRepository.setUpdatesFlow(updates)
        manager.start(point1, ActivityType.Running)
        testScheduler.runCurrent()
        emitFix(point2)
        val restoredManager = newManager(
            FakeLocationRepository().also { it.setUpdatesFlow(updates) },
            FakeTrackingServiceLauncher()
        )
        restoredManager.restore()

        restoredManager.resume()
        testScheduler.runCurrent()
        emitFix(point3)

        val tracking = assertIs<TrackingState.Tracking>(restoredManager.currentState.value)
        assertEquals(listOf(point1, point2, point3), tracking.metrics.path)
        assertEquals(listOf(listOf(point1, point2), listOf(point3)), tracking.metrics.pathSegments)
    }

    @Test
    fun `discard stops a Tracking session and clears the store and returns to Idle`() = runTest(testScheduler) {
        manager.start(point1, ActivityType.Running)
        testScheduler.runCurrent()

        manager.discard()
        testScheduler.runCurrent()

        assertEquals(TrackingState.Idle, manager.currentState.value)
        assertNull(manager.sessionDetails.value)
        assertNull(store.stored)
        assertEquals(1, launcher.stopCallCount)
        assertEquals(1, store.clearCallCount)
    }

    @Test
    fun `discard stops a Paused session and clears the store and returns to Idle`() = runTest(testScheduler) {
        manager.start(point1, ActivityType.Running)
        manager.pause()
        testScheduler.runCurrent()

        manager.discard()
        testScheduler.runCurrent()

        assertEquals(TrackingState.Idle, manager.currentState.value)
        assertNull(store.stored)
        assertEquals(1, launcher.stopCallCount)
    }

    @Test
    fun `discard of a Finished session skips the stop`() = runTest(testScheduler) {
        manager.start(point1, ActivityType.Running)
        manager.stop()
        testScheduler.runCurrent()
        assertEquals(1, launcher.stopCallCount)

        manager.discard()
        testScheduler.runCurrent()

        assertEquals(TrackingState.Idle, manager.currentState.value)
        assertNull(store.stored)
        assertEquals(1, launcher.stopCallCount)
    }

    @Test
    fun `discard of a restored Finished session clears it without stopping a service`() = runTest(testScheduler) {
        store.stored = TrackingState.Finished(metrics())
        manager.restore()

        manager.discard()

        assertEquals(TrackingState.Idle, manager.currentState.value)
        assertNull(store.stored)
        assertEquals(0, launcher.stopCallCount)
    }

    @Test
    fun `discard with a failing clear still ends Idle and does not throw`() = runTest(testScheduler) {
        manager.start(point1, ActivityType.Running)
        testScheduler.runCurrent()
        store.clearFailure = IllegalStateException("disk full")

        manager.discard()
        testScheduler.runCurrent()

        assertEquals(TrackingState.Idle, manager.currentState.value)
        assertNull(manager.sessionDetails.value)
        assertTrue(
            logger.loggedMessages.any { it.second == "Clearing the stored session failed: IllegalStateException" },
            logger.loggedMessages.toString()
        )
    }

    @Test
    fun `discard completes its clear when the caller is cancelled`() = runTest(testScheduler) {
        manager.start(point1, ActivityType.Running)
        testScheduler.runCurrent()
        val gate = CompletableDeferred<Unit>()
        store.clearGate = gate
        val discarding = launch { manager.discard() }
        testScheduler.runCurrent()

        discarding.cancel()
        gate.complete(Unit)
        testScheduler.runCurrent()

        assertNull(store.stored)
        assertEquals(TrackingState.Idle, manager.currentState.value)
    }

    @Test
    fun `resume in a live session starts the launcher again`() = runTest(testScheduler) {
        manager.start(point1, ActivityType.Running)
        manager.pause()
        manager.resume()

        assertEquals(2, launcher.startCallCount)
    }

    @Test
    fun `a failing clear is logged and does not throw`() = runTest(testScheduler) {
        store.clearFailure = IllegalStateException("disk full")

        manager.clearSession()

        assertTrue(
            logger.loggedMessages.any { it.second == "Clearing the stored session failed: IllegalStateException" },
            logger.loggedMessages.toString()
        )
    }

    @Test
    fun `a failing store does not stop tracking and a later save succeeds`() = runTest(testScheduler) {
        locationRepository.setUpdatesFlow(updates)
        store.saveFailure = IllegalStateException("disk full")

        manager.start(point1, ActivityType.Running)
        testScheduler.runCurrent()
        emitFix(point2)

        val tracking = assertIs<TrackingState.Tracking>(manager.currentState.value)
        assertEquals(listOf(point1, point2), tracking.metrics.path)
        assertTrue(
            logger.loggedMessages.any { it.second == "Saving the session failed: IllegalStateException" },
            logger.loggedMessages.toString()
        )
        assertEquals(emptyList(), store.savedStates)

        store.saveFailure = null
        manager.pause()
        testScheduler.runCurrent()

        // The Pause counts the time since the fix: the clock reads 1_000 at the fix (one read per fix, #408) and
        // 2_000 at the Pause.
        val pausedMetrics = tracking.metrics.copy(elapsedMillis = 2_000L, lastUpdateElapsedRealtimeMillis = 2_000L)
        assertEquals(TrackingState.Paused(pausedMetrics), store.stored)
    }

    private suspend fun emitFix(coordinates: Coordinates) {
        updates.emit(LocationUpdate.Success(coordinates, speedMetersPerSecond = null, accuracyMeters = null))
        testScheduler.advanceUntilIdle()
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
