package dev.roozbahani.trailmetrics.domain.tracking

import dev.roozbahani.trailmetrics.domain.fakes.FakeLocationRepository
import dev.roozbahani.trailmetrics.domain.fakes.FakeLogger
import dev.roozbahani.trailmetrics.domain.fakes.FakeTrackingServiceLauncher
import dev.roozbahani.trailmetrics.domain.fakes.FakeTrackingSessionStore
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.model.isWaitingForFirstFix
import dev.roozbahani.trailmetrics.domain.usecase.UpdateTrackingStateUseCase
import dev.roozbahani.trailmetrics.domain.util.Clock
import dev.roozbahani.trailmetrics.domain.util.SpeedCalculator
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableSharedFlow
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

/** Pause and Resume of the notification and the Live Activity: each acts on the one state it fits and on no other. */
@OptIn(ExperimentalCoroutinesApi::class)
class TrackingSessionNotificationControlsTest {

    private val testScheduler = TestCoroutineScheduler()
    private val testScope = TestScope(StandardTestDispatcher(testScheduler))
    private val store = FakeTrackingSessionStore()
    private val updates = MutableSharedFlow<LocationUpdate>()
    private val locationRepository = FakeLocationRepository(updates)
    private val launcher = FakeTrackingServiceLauncher()
    private val manager = TrackingSessionManager(
        locationRepository = locationRepository,
        updateTrackingStateUseCase = UpdateTrackingStateUseCase(),
        trackingServiceLauncher = launcher,
        speedCalculator = SpeedCalculator(),
        clock = object : Clock {
            override fun nowMillis(): Long = 0L
            override fun elapsedRealtimeMillis(): Long = testScheduler.currentTime
        },
        logger = FakeLogger(),
        trackingSessionStore = store,
        scope = testScope
    )

    @Test
    fun `Pause pauses a recording session and a second Pause changes nothing`() = runTest(testScheduler) {
        startRecording()

        manager.pauseFromNotification()
        val paused = assertIs<TrackingState.Paused>(manager.currentState.value)
        manager.pauseFromNotification()

        assertEquals(paused, manager.currentState.value)
    }

    @Test
    fun `Pause does nothing while the first fix is waited for`() = runTest(testScheduler) {
        manager.start(START, ActivityType.Running)
        testScheduler.runCurrent()

        manager.pauseFromNotification()

        assertTrue(manager.currentState.value.isWaitingForFirstFix())
        fix(NEXT)
        assertTrue(!manager.currentState.value.isWaitingForFirstFix(), "the location updates still arrive")
    }

    @Test
    fun `Resume records on and a second Resume starts nothing again`() = runTest(testScheduler) {
        startRecording()
        manager.pauseFromNotification()

        manager.resumeFromNotification()
        testScheduler.runCurrent()
        manager.resumeFromNotification()
        testScheduler.runCurrent()

        assertIs<TrackingState.Tracking>(manager.currentState.value)
        assertEquals(2, locationRepository.observeCallCount, "Start and one Resume")
        assertEquals(2, launcher.startCallCount)
    }

    @Test
    fun `Resume answers an open stop request`() = runTest(testScheduler) {
        startRecording()
        manager.requestStop()

        manager.resumeFromNotification()

        assertIs<TrackingState.Tracking>(manager.currentState.value)
        assertNull(manager.stopRequest.value)
    }

    @Test
    fun `neither button does anything without a session or after it ended`() = runTest(testScheduler) {
        pressBoth()
        assertEquals(TrackingState.Idle, manager.currentState.value)
        assertEquals(0, launcher.startCallCount)

        startRecording()
        manager.stop()
        val finished = manager.currentState.value
        pressBoth()

        assertEquals(finished, manager.currentState.value)
        assertEquals(1, launcher.startCallCount)
        assertEquals(1, locationRepository.observeCallCount)
    }

    @Test
    fun `Resume does nothing while the session is saved and works again after a failed save`() =
        runTest(testScheduler) {
            startRecording()
            manager.requestStop()
            val paused = manager.currentState.value
            manager.sessionSave.begin()

            manager.resumeFromNotification()
            assertEquals(paused, manager.currentState.value)

            manager.sessionSave.end()
            manager.resumeFromNotification()
            assertIs<TrackingState.Tracking>(manager.currentState.value)
        }

    @Test
    fun `Resume in a launched process restores the stored session and records on`() = runTest(testScheduler) {
        store.stored = TrackingState.Paused(metrics())

        manager.resumeLiveOrStoredFromNotification()
        testScheduler.runCurrent()

        val tracking = assertIs<TrackingState.Tracking>(manager.currentState.value)
        assertEquals(metrics().distanceMeters, tracking.metrics.distanceMeters)
        assertEquals(1, locationRepository.observeCallCount)
        assertEquals(1, launcher.startCallCount)
    }

    @Test
    fun `Resume in a launched process with nothing stored or a Finished session starts nothing`() =
        runTest(testScheduler) {
            manager.resumeLiveOrStoredFromNotification()
            assertEquals(TrackingState.Idle, manager.currentState.value)

            store.stored = TrackingState.Finished(metrics())
            manager.resumeLiveOrStoredFromNotification()

            assertIs<TrackingState.Finished>(manager.currentState.value)
            assertEquals(0, launcher.startCallCount)
        }

    @Test
    fun `a failing load is thrown and the session stays stored`() = runTest(testScheduler) {
        store.stored = TrackingState.Paused(metrics())
        store.loadFailure = IllegalStateException("unreadable")

        assertFailsWith<IllegalStateException> { manager.resumeLiveOrStoredFromNotification() }

        assertEquals(TrackingState.Idle, manager.currentState.value)
        assertEquals(0, store.clearCallCount)
        assertEquals(0, launcher.startCallCount)
    }

    private suspend fun startRecording() {
        manager.start(START, ActivityType.Running)
        testScheduler.runCurrent()
        testScheduler.advanceTimeBy(60_000L)
        fix(NEXT)
        assertTrue(!manager.currentState.value.isWaitingForFirstFix())
    }

    private fun pressBoth() {
        manager.pauseFromNotification()
        manager.resumeFromNotification()
    }

    private suspend fun fix(point: Coordinates) {
        updates.emit(LocationUpdate.Success(coordinates = point, speedMetersPerSecond = null, accuracyMeters = null))
        testScheduler.runCurrent()
    }

    private fun metrics() = TrackingMetrics(
        elapsedMillis = 5_000L,
        lastUpdateElapsedRealtimeMillis = 9_000L,
        distanceMeters = 42.0,
        path = listOf(START, NEXT)
    )

    private companion object {
        val START = Coordinates(latitude = 52.0, longitude = 13.0)
        val NEXT = Coordinates(latitude = 52.001, longitude = 13.0)
    }
}
