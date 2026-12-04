package dev.roozbahani.trailmetrics.domain.tracking

import dev.roozbahani.trailmetrics.domain.fakes.FakeClock
import dev.roozbahani.trailmetrics.domain.fakes.FakeLocationRepository
import dev.roozbahani.trailmetrics.domain.fakes.FakeLogger
import dev.roozbahani.trailmetrics.domain.fakes.FakeTrackingServiceLauncher
import dev.roozbahani.trailmetrics.domain.fakes.FakeTrackingSessionStore
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.model.SessionEndedByItself
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.usecase.UpdateTrackingStateUseCase
import dev.roozbahani.trailmetrics.domain.util.SpeedCalculator
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestCoroutineScheduler
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertTrue

/** The event the manager raises when it ends a planned session by itself, and every path that must not raise it. */
class TrackingSessionManagerSessionEndedByItselfTest {

    private val testScheduler = TestCoroutineScheduler()
    private val testScope = TestScope(StandardTestDispatcher(testScheduler))
    private val store = FakeTrackingSessionStore()
    private val locationRepository = FakeLocationRepository()
    private val updates = MutableSharedFlow<LocationUpdate>()
    private val manager = newManager(locationRepository)

    private fun newManager(locations: FakeLocationRepository) = TrackingSessionManager(
        locationRepository = locations,
        updateTrackingStateUseCase = UpdateTrackingStateUseCase(),
        trackingServiceLauncher = FakeTrackingServiceLauncher(),
        speedCalculator = SpeedCalculator(),
        clock = FakeClock(),
        logger = FakeLogger(),
        trackingSessionStore = store,
        scope = testScope
    )

    private fun collectEvents(of: TrackingSessionManager = manager): List<SessionEndedByItself> {
        val events = mutableListOf<SessionEndedByItself>()
        testScope.launch { of.sessionsEndedByItself.collect { events += it } }
        testScheduler.runCurrent()
        return events
    }

    private suspend fun fix(point: Coordinates) {
        updates.emit(LocationUpdate.Success(coordinates = point, speedMetersPerSecond = null, accuracyMeters = null))
        testScheduler.runCurrent()
    }

    private fun startPlanned() {
        locationRepository.setUpdatesFlow(updates)
        manager.start(ROUTE.first(), ActivityType.Running, ROUTE)
        testScheduler.runCurrent()
    }

    @Test
    fun `the route's end emits one event with the finished distance and time`() = runTest(testScheduler) {
        val events = collectEvents()
        startPlanned()

        ROUTE.drop(1).forEach { fix(it) }

        val finished = assertIs<TrackingState.Finished>(manager.currentState.value)
        assertTrue(finished.metrics.distanceMeters > 0.0)
        assertEquals(
            listOf(SessionEndedByItself(finished.metrics.distanceMeters, finished.metrics.elapsedMillis, finished)),
            events
        )
    }

    @Test
    fun `the event waits for a collector that starts after the end`() = runTest(testScheduler) {
        startPlanned()
        ROUTE.drop(1).forEach { fix(it) }
        val finished = assertIs<TrackingState.Finished>(manager.currentState.value)

        val events = collectEvents()

        assertEquals(
            listOf(SessionEndedByItself(finished.metrics.distanceMeters, finished.metrics.elapsedMillis, finished)),
            events
        )
    }

    @Test
    fun `a buffered event goes to the first collector only`() = runTest(testScheduler) {
        startPlanned()
        ROUTE.drop(1).forEach { fix(it) }

        val first = collectEvents()
        val second = collectEvents()

        assertEquals(1, first.size, "the first collector did not get the buffered event")
        assertEquals(emptyList(), second, "a second collector got the same event again")
    }

    @Test
    fun `the event carries the state its session finished in`() = runTest(testScheduler) {
        val events = collectEvents()
        startPlanned()

        ROUTE.drop(1).forEach { fix(it) }

        assertEquals(manager.currentState.value, events.single().finishedState)
    }

    @Test
    fun `stop emits nothing`() = runTest(testScheduler) {
        val events = collectEvents()
        startPlanned()
        fix(ROUTE[1])

        manager.stop()
        testScheduler.runCurrent()

        assertIs<TrackingState.Finished>(manager.currentState.value)
        assertEquals(emptyList(), events)
    }

    @Test
    fun `discard of a running session emits nothing`() = runTest(testScheduler) {
        val events = collectEvents()
        startPlanned()
        fix(ROUTE[1])

        manager.discard()
        testScheduler.runCurrent()

        assertIs<TrackingState.Idle>(manager.currentState.value)
        assertEquals(emptyList(), events)
    }

    @Test
    fun `discardLiveOrStored emits nothing`() = runTest(testScheduler) {
        val events = collectEvents()
        startPlanned()
        fix(ROUTE[1])

        manager.discardLiveOrStored()
        testScheduler.runCurrent()

        assertIs<TrackingState.Idle>(manager.currentState.value)
        assertEquals(emptyList(), events)
    }

    @Test
    fun `a plan-less session never emits`() = runTest(testScheduler) {
        val events = collectEvents()
        locationRepository.setUpdatesFlow(updates)
        manager.start(ROUTE.first(), ActivityType.Running)
        testScheduler.runCurrent()

        ROUTE.drop(1).forEach { fix(it) }

        assertIs<TrackingState.Tracking>(manager.currentState.value)
        assertEquals(emptyList(), events)
    }

    @Test
    fun `a restored finished session emits nothing`() = runTest(testScheduler) {
        startPlanned()
        ROUTE.drop(1).forEach { fix(it) }
        assertIs<TrackingState.Finished>(store.stored)
        val restoredManager = newManager(FakeLocationRepository())
        val events = collectEvents(restoredManager)

        restoredManager.restore()
        testScheduler.runCurrent()

        assertIs<TrackingState.Finished>(restoredManager.currentState.value)
        assertEquals(emptyList(), events)
    }

    @Test
    fun `later fixes after the end emit nothing more`() = runTest(testScheduler) {
        val events = collectEvents()
        startPlanned()
        ROUTE.drop(1).forEach { fix(it) }

        fix(ROUTE.last())
        fix(ROUTE.last())

        assertEquals(1, events.size)
    }

    @Test
    fun `a second planned session emits its own event`() = runTest(testScheduler) {
        val events = collectEvents()
        startPlanned()
        ROUTE.drop(1).forEach { fix(it) }
        manager.discard()

        startPlanned()
        ROUTE.drop(1).forEach { fix(it) }

        assertEquals(2, events.size)
    }

    private companion object {
        /** Eight points: five ~111 m apart, then three ~5.6 m apart; the last three count as the end. */
        val ROUTE = listOf(0.0, 0.001, 0.002, 0.003, 0.00400, 0.00405, 0.00410, 0.00415)
            .map { Coordinates(latitude = 52.0 + it, longitude = 13.0) }
    }
}
