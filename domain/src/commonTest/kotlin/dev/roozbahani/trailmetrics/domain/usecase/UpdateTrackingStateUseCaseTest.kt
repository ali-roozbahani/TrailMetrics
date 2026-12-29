package dev.roozbahani.trailmetrics.domain.usecase

import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.RecordedPath
import dev.roozbahani.trailmetrics.domain.model.TrackingEvent
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.util.distanceTo
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertSame
import kotlin.test.assertTrue

class UpdateTrackingStateUseCaseTest {

    private val useCase = UpdateTrackingStateUseCase()
    private val startPoint = Coordinates(51.337, 12.388)
    private val point1 = Coordinates(51.33636378506572, 12.388521734194189)
    private val point2 = Coordinates(51.3279709867728, 12.394637438461285)
    private val point3 = Coordinates(51.329, 12.395)
    private val point4 = Coordinates(51.330, 12.396)
    private val point5 = Coordinates(51.331, 12.397)

    @Test
    fun `start from Idle transitions to Tracking with fresh metrics`() {
        val idleState = TrackingState.Idle
        val startEvent = TrackingEvent.Start(point1, 0)

        val newState = useCase(idleState, startEvent)
        assertIs<TrackingState.Tracking>(newState)

        val expectedPath = listOf(point1)
        assertTrue(newState.metrics.path.size == expectedPath.size && newState.metrics.path.containsAll(expectedPath))
        assertEquals(0, newState.metrics.elapsedMillis)
        assertEquals(0, newState.metrics.lastUpdateElapsedRealtimeMillis)
        assertEquals(0.0, newState.metrics.distanceMeters, absoluteTolerance = 1.0)
    }

    @Test
    fun `start from Finished transitions to Tracking with fresh metrics`() {
        val currentState = TrackingState.Finished(sampleMetrics())
        val startEvent = TrackingEvent.Start(point1, 0)

        val newState = useCase(currentState, startEvent)
        assertIs<TrackingState.Tracking>(newState)

        val expectedPath = listOf(point1)
        assertTrue(newState.metrics.path.size == expectedPath.size && newState.metrics.path.containsAll(expectedPath))
        assertEquals(0, newState.metrics.elapsedMillis)
        assertEquals(0, newState.metrics.lastUpdateElapsedRealtimeMillis)
        assertEquals(0.0, newState.metrics.distanceMeters, absoluteTolerance = 1.0)
    }

    @Test
    fun `pause from Tracking transitions to Paused and counts the time up to the pause`() {
        val metrics = sampleMetrics()
        val currentState = TrackingState.Tracking(metrics = metrics)
        val pauseEvent = TrackingEvent.Pause(elapsedRealtimeMillis = 15)

        val newState = useCase(currentState, pauseEvent)
        assertIs<TrackingState.Paused>(newState)

        // 10 ms recorded + the 5 ms from the last update (10) to the Pause (15); nothing else changes.
        assertEquals(metrics.copy(elapsedMillis = 15, lastUpdateElapsedRealtimeMillis = 15), newState.metrics)
    }

    @Test
    fun `pause clears the current speed and keeps every other metric`() {
        // Paused at the last update's own time (10), so no time is added and only the speed changes.
        val metrics = sampleMetrics().copy(currentSpeedMetersPerSecond = 3.1f)

        val newState = useCase(TrackingState.Tracking(metrics), TrackingEvent.Pause(elapsedRealtimeMillis = 10))

        assertEquals(TrackingState.Paused(metrics.copy(currentSpeedMetersPerSecond = null)), newState)
    }

    @Test
    fun `a session stopped while paused finishes without a current speed`() {
        // Paused at the last update's own time (10), so no time is added and only the speed changes.
        val metrics = sampleMetrics().copy(currentSpeedMetersPerSecond = 3.1f)
        val paused = useCase(TrackingState.Tracking(metrics), TrackingEvent.Pause(elapsedRealtimeMillis = 10))

        val finished = useCase(paused, TrackingEvent.Stop(elapsedRealtimeMillis = 20))

        assertEquals(TrackingState.Finished(metrics.copy(currentSpeedMetersPerSecond = null)), finished)
    }

    @Test
    fun `resume from Paused transitions to Tracking and updates lastUpdateElapsedRealtimeMillis`() {
        val pausedStateMetrics = sampleMetrics()
        val pausedState = TrackingState.Paused(pausedStateMetrics)

        val resumeEvent = TrackingEvent.Resume(20)
        val newState = useCase(pausedState, resumeEvent)
        assertIs<TrackingState.Tracking>(newState)

        assertEquals(resumeEvent.elapsedRealtimeMillis, newState.metrics.lastUpdateElapsedRealtimeMillis)
        assertEquals(pausedStateMetrics.path, newState.metrics.path)
        assertEquals(pausedStateMetrics.elapsedMillis, newState.metrics.elapsedMillis)
        assertEquals(pausedState.metrics.distanceMeters, newState.metrics.distanceMeters)
    }

    @Test
    fun `pause is ignored when current state is Idle`() {
        val idleState = TrackingState.Idle

        val newState = useCase(idleState, TrackingEvent.Pause(10))
        assertEquals(TrackingState.Idle, newState)
    }

    @Test
    fun `locationReceived is ignored when current state is Paused`() {
        val pausedMetrics = sampleMetrics()
        val currentState = TrackingState.Paused(pausedMetrics)
        val locationReceivedEvent = TrackingEvent.LocationReceived(
            coordinates = point2,
            elapsedRealtimeMillis = 15,
            speedMetersPerSecond = null
        )

        val newState = useCase(currentState, locationReceivedEvent)

        assertIs<TrackingState.Paused>(newState)
        assertEquals(pausedMetrics, newState.metrics)
    }

    @Test
    fun `locationReceived from Tracking updates distance and elapsed time and path`() {
        val currentState = TrackingState.Tracking(sampleMetrics())
        val newUpdateEvent = TrackingEvent.LocationReceived(
            coordinates = point2,
            elapsedRealtimeMillis = 20,
            speedMetersPerSecond = null
        )
        val distanceMeters = currentState.metrics.path.last().distanceTo(newUpdateEvent.coordinates)
        val deltaTime = newUpdateEvent.elapsedRealtimeMillis - currentState.metrics.lastUpdateElapsedRealtimeMillis

        val newState = useCase(currentState, newUpdateEvent)
        assertIs<TrackingState.Tracking>(newState)

        assertEquals(currentState.metrics.distanceMeters + distanceMeters, newState.metrics.distanceMeters)
        assertEquals(currentState.metrics.elapsedMillis + deltaTime, newState.metrics.elapsedMillis)
        assertEquals(listOf(startPoint, point1, point2), newState.metrics.path)
        assertEquals(newUpdateEvent.elapsedRealtimeMillis, newState.metrics.lastUpdateElapsedRealtimeMillis)
    }

    @Test
    fun `a location adds its point to the path without copying the points before it`() {
        var state: TrackingState = useCase(TrackingState.Idle, TrackingEvent.Start(point1, elapsedRealtimeMillis = 0))
        val afterStart = assertIs<TrackingState.Tracking>(state).metrics.path
        listOf(point2, point3).forEachIndexed { index, point ->
            state = useCase(state, TrackingEvent.LocationReceived(point, elapsedRealtimeMillis = index + 1L, null))
        }

        val path = assertIs<TrackingState.Tracking>(state).metrics.path
        // A RecordedPath adds a point by sharing the earlier ones (RecordedPathTest); the earlier state keeps its path.
        assertIs<RecordedPath>(path)
        assertEquals(listOf(point1, point2, point3), path)
        assertEquals(listOf(point1), afterStart)
    }

    @Test
    fun `first location after resume adds no distance for the jump made during the pause`() {
        val paused = TrackingState.Paused(sampleMetrics(distanceMeters = 100.0, path = listOf(startPoint, point1)))
        val resumed = useCase(paused, TrackingEvent.Resume(20))

        val afterFix = useCase(resumed, TrackingEvent.LocationReceived(point2, 30, 2f))

        assertIs<TrackingState.Tracking>(afterFix)
        assertEquals(100.0, afterFix.metrics.distanceMeters)
        assertEquals(listOf(startPoint, point1, point2), afterFix.metrics.path)
        assertEquals(listOf(2), afterFix.metrics.pathSegmentStarts)
        assertEquals(listOf(listOf(startPoint, point1), listOf(point2)), afterFix.metrics.pathSegments)
        assertEquals(10L + 10L, afterFix.metrics.elapsedMillis)
        assertEquals(30L, afterFix.metrics.lastUpdateElapsedRealtimeMillis)
        assertEquals(2f, afterFix.metrics.currentSpeedMetersPerSecond)
    }

    @Test
    fun `second location after resume adds distance again`() {
        val point3 = Coordinates(point2.latitude + 0.001, point2.longitude)
        val resumed = useCase(TrackingState.Paused(sampleMetrics(distanceMeters = 100.0)), TrackingEvent.Resume(20))
        val afterFirst = useCase(resumed, TrackingEvent.LocationReceived(point2, 30, null))

        val afterSecond = useCase(afterFirst, TrackingEvent.LocationReceived(point3, 40, null))

        assertIs<TrackingState.Tracking>(afterSecond)
        assertEquals(100.0 + point2.distanceTo(point3), afterSecond.metrics.distanceMeters, absoluteTolerance = 0.001)
    }

    @Test
    fun `every resume skips the distance of its own first location`() {
        val point3 = Coordinates(point2.latitude + 0.001, point2.longitude)
        var state: TrackingState = TrackingState.Tracking(sampleMetrics(distanceMeters = 100.0))
        state = useCase(state, TrackingEvent.Pause(15))
        state = useCase(state, TrackingEvent.Resume(20))
        state = useCase(state, TrackingEvent.LocationReceived(point2, 30, null))
        state = useCase(state, TrackingEvent.Pause(35))
        state = useCase(state, TrackingEvent.Resume(50))
        state = useCase(state, TrackingEvent.LocationReceived(point3, 60, null))

        assertIs<TrackingState.Tracking>(state)
        assertEquals(100.0, state.metrics.distanceMeters)
    }

    @Test
    fun `pause and resume with no fix between them create no segment`() {
        var state: TrackingState = TrackingState.Tracking(sampleMetrics(path = listOf(point1, point2)))
        state = useCase(state, TrackingEvent.Pause(15))
        state = useCase(state, TrackingEvent.Resume(20))
        state = useCase(state, TrackingEvent.Pause(25))
        state = useCase(state, TrackingEvent.Resume(30))
        assertEquals(emptyList(), assertIs<TrackingState.Tracking>(state).metrics.pathSegmentStarts)

        state = useCase(state, TrackingEvent.LocationReceived(point3, 40, null))

        val metrics = assertIs<TrackingState.Tracking>(state).metrics
        assertEquals(listOf(2), metrics.pathSegmentStarts)
        assertEquals(listOf(listOf(point1, point2), listOf(point3)), metrics.pathSegments)
    }

    @Test
    fun `three pauses with fixes give four segments`() {
        var state: TrackingState = TrackingState.Tracking(sampleMetrics(path = listOf(point1)))
        state = useCase(state, TrackingEvent.LocationReceived(point2, 20, null))
        listOf(point3, point4, point5).forEachIndexed { index, point ->
            val at = 100L * (index + 1)
            state = useCase(state, TrackingEvent.Pause(at))
            state = useCase(state, TrackingEvent.Resume(at + 10))
            state = useCase(state, TrackingEvent.LocationReceived(point, at + 20, null))
        }

        val metrics = assertIs<TrackingState.Tracking>(state).metrics
        assertEquals(listOf(2, 3, 4), metrics.pathSegmentStarts)
        assertEquals(
            listOf(listOf(point1, point2), listOf(point3), listOf(point4), listOf(point5)),
            metrics.pathSegments
        )
    }

    @Test
    fun `a second pause while paused changes nothing`() {
        val tracking = TrackingState.Tracking(sampleMetrics(path = listOf(point1, point2)))
        val paused = useCase(tracking, TrackingEvent.Pause(15))

        assertSame(paused, useCase(paused, TrackingEvent.Pause(20)))
    }

    @Test
    fun `a pause after the first fix keeps the start and the fix in the first segment`() {
        var state = useCase(TrackingState.Idle, TrackingEvent.Start(point1, 0))
        state = useCase(state, TrackingEvent.LocationReceived(point2, 10, null))
        state = useCase(state, TrackingEvent.Pause(15))
        state = useCase(state, TrackingEvent.Resume(20))
        state = useCase(state, TrackingEvent.LocationReceived(point3, 30, null))
        state = useCase(state, TrackingEvent.LocationReceived(point4, 40, null))

        val metrics = assertIs<TrackingState.Tracking>(state).metrics
        assertEquals(listOf(listOf(point1, point2), listOf(point3, point4)), metrics.pathSegments)
        assertEquals(listOf(listOf(point1, point2), listOf(point3, point4)), metrics.pathSegmentsToDraw)
    }

    @Test
    fun `a pause before the first fix leaves a one-point first segment`() {
        var state = useCase(TrackingState.Idle, TrackingEvent.Start(point1, 0))
        state = useCase(state, TrackingEvent.Pause(5))
        state = useCase(state, TrackingEvent.Resume(10))
        state = useCase(state, TrackingEvent.LocationReceived(point2, 20, null))
        state = useCase(state, TrackingEvent.LocationReceived(point3, 30, null))

        val metrics = assertIs<TrackingState.Tracking>(state).metrics
        assertEquals(listOf(listOf(point1), listOf(point2, point3)), metrics.pathSegments)
        assertEquals(listOf(listOf(point2, point3)), metrics.pathSegmentsToDraw)
    }

    @Test
    fun `the first fix after a resume on an empty path starts the path without a segment start`() {
        val resumed = useCase(TrackingState.Paused(sampleMetrics(path = emptyList())), TrackingEvent.Resume(20))

        val afterFix =
            assertIs<TrackingState.Tracking>(useCase(resumed, TrackingEvent.LocationReceived(point1, 30, null)))

        assertEquals(listOf(point1), afterFix.metrics.path)
        assertEquals(emptyList(), afterFix.metrics.pathSegmentStarts)
        assertEquals(100.0, afterFix.metrics.distanceMeters)
    }

    @Test
    fun `a fix on an empty path while tracking adds no distance and does not throw`() {
        val tracking = TrackingState.Tracking(sampleMetrics(path = emptyList()))

        val afterFix =
            assertIs<TrackingState.Tracking>(useCase(tracking, TrackingEvent.LocationReceived(point1, 30, null)))

        assertEquals(listOf(point1), afterFix.metrics.path)
        assertEquals(100.0, afterFix.metrics.distanceMeters)
    }

    @Test
    fun `stop right after a resume adds no segment`() {
        var state: TrackingState = TrackingState.Tracking(sampleMetrics(path = listOf(point1, point2)))
        state = useCase(state, TrackingEvent.Pause(15))
        state = useCase(state, TrackingEvent.Resume(20))
        state = useCase(state, TrackingEvent.Stop(25))

        val metrics = assertIs<TrackingState.Finished>(state).metrics
        assertEquals(emptyList(), metrics.pathSegmentStarts)
        assertEquals(listOf(listOf(point1, point2)), metrics.pathSegments)
    }

    @Test
    fun `a location after stop changes neither the path nor its segments`() {
        val finished =
            TrackingState.Finished(sampleMetrics(path = listOf(point1, point2)).copy(pathSegmentStarts = listOf(1)))

        assertSame(finished, useCase(finished, TrackingEvent.LocationReceived(point3, 40, null)))
    }

    @Test
    fun `stop from Tracking transitions to Finished and counts the time up to the stop`() {
        val currentState = TrackingState.Tracking(sampleMetrics())
        val stopEvent = TrackingEvent.Stop(currentState.metrics.lastUpdateElapsedRealtimeMillis + 10)

        val newState = useCase(currentState, stopEvent)

        assertIs<TrackingState.Finished>(newState)
        // 10 ms recorded + the 10 ms from the last update to the Stop; nothing else changes.
        assertEquals(
            currentState.metrics.copy(elapsedMillis = 20, lastUpdateElapsedRealtimeMillis = 20),
            newState.metrics
        )
    }

    @Test
    fun `stop from Paused transitions to Finished`() {
        val currentState = TrackingState.Paused(sampleMetrics())
        val stopEvent = TrackingEvent.Stop(currentState.metrics.lastUpdateElapsedRealtimeMillis + 10)

        val newState = useCase(currentState, stopEvent)

        assertIs<TrackingState.Finished>(newState)
        assertEquals(currentState.metrics, newState.metrics)
    }

    @Test
    fun `start is ignored when current state is Tracking`() {
        val trackingState = TrackingState.Tracking(sampleMetrics())
        val startEvent = TrackingEvent.Start(point2, 30)

        val newState = useCase(trackingState, startEvent)

        assertEquals(trackingState, newState)
    }

    @Test
    fun `locationReceived is ignored when current state is Idle`() {
        val idleState = TrackingState.Idle
        val locationReceivedEvent = TrackingEvent.LocationReceived(
            coordinates = point1,
            elapsedRealtimeMillis = 10,
            speedMetersPerSecond = null
        )

        val newState = useCase(idleState, locationReceivedEvent)

        assertEquals(idleState, newState)
    }

    @Test
    fun `start is ignored when current state is Paused`() {
        val pausedState = TrackingState.Paused(sampleMetrics())

        assertSame(pausedState, useCase(pausedState, TrackingEvent.Start(point2, 30)))
    }

    @Test
    fun `pause is ignored when current state is not Tracking`() {
        listOf(TrackingState.Paused(sampleMetrics()), TrackingState.Finished(sampleMetrics())).forEach { state ->
            assertSame(state, useCase(state, TrackingEvent.Pause(30)), "Pause from $state")
        }
    }

    @Test
    fun `resume is ignored when current state is not Paused`() {
        val states = listOf(
            TrackingState.Idle,
            TrackingState.Tracking(sampleMetrics()),
            TrackingState.Finished(sampleMetrics())
        )

        states.forEach { state ->
            assertSame(state, useCase(state, TrackingEvent.Resume(30)), "Resume from $state")
        }
    }

    @Test
    fun `stop is ignored when current state is Idle or Finished`() {
        listOf(TrackingState.Idle, TrackingState.Finished(sampleMetrics())).forEach { state ->
            assertSame(state, useCase(state, TrackingEvent.Stop(30)), "Stop from $state")
        }
    }

    @Test
    fun `locationReceived is ignored when current state is Finished`() {
        val finishedState = TrackingState.Finished(sampleMetrics())
        val locationReceivedEvent = TrackingEvent.LocationReceived(
            coordinates = point2,
            elapsedRealtimeMillis = 30,
            speedMetersPerSecond = 2f
        )

        assertSame(finishedState, useCase(finishedState, locationReceivedEvent))
    }

    @Test
    fun `locationReceived earlier than the last update adds no time and re-bases the last update`() {
        val currentState = TrackingState.Tracking(
            sampleMetrics(elapsedMillis = 5_000, lastUpdateElapsedRealtimeMillis = 10_000),
        )
        val earlierEvent = TrackingEvent.LocationReceived(
            coordinates = point2,
            elapsedRealtimeMillis = 7_000,
            speedMetersPerSecond = null
        )

        val rebased = useCase(currentState, earlierEvent)
        assertIs<TrackingState.Tracking>(rebased)
        assertEquals(5_000, rebased.metrics.elapsedMillis)
        assertEquals(7_000, rebased.metrics.lastUpdateElapsedRealtimeMillis)

        val nextEvent = TrackingEvent.LocationReceived(
            coordinates = point1,
            elapsedRealtimeMillis = 9_000,
            speedMetersPerSecond = null
        )
        val next = useCase(rebased, nextEvent)
        assertIs<TrackingState.Tracking>(next)
        // 5_000 + (9_000 - 7_000)
        assertEquals(7_000, next.metrics.elapsedMillis)
        assertEquals(9_000, next.metrics.lastUpdateElapsedRealtimeMillis)
    }

    @Test
    fun `a fix that is not recorded changes the time and the speed only`() {
        val metrics = sampleMetrics(elapsedMillis = 10_000, lastUpdateElapsedRealtimeMillis = 50_000)

        val next = useCase(TrackingState.Tracking(metrics), TrackingEvent.LocationNotRecorded(54_000, 0f))

        val expected = metrics.copy(
            elapsedMillis = 14_000, lastUpdateElapsedRealtimeMillis = 54_000, currentSpeedMetersPerSecond = 0f
        )
        assertEquals(TrackingState.Tracking(expected), next)
        val waiting = TrackingState.Tracking(sampleMetrics(path = listOf(startPoint)))
        assertEquals(waiting, useCase(waiting, TrackingEvent.LocationNotRecorded(54_000, 1f)))
    }

    @Test
    fun `every state has an explicit decision for every event`() {
        // `stateName` and `eventName` are `when` expressions with no `else`: a new TrackingState or
        // TrackingEvent does not compile here until it is added, and then the table below must decide it.
        val states = listOf(
            TrackingState.Idle,
            TrackingState.Tracking(sampleMetrics()),
            TrackingState.Paused(sampleMetrics()),
            TrackingState.Finished(sampleMetrics())
        )
        val events = listOf(
            TrackingEvent.Start(point1, 20),
            TrackingEvent.Pause(20),
            TrackingEvent.Resume(20),
            TrackingEvent.Stop(20),
            TrackingEvent.LocationReceived(point2, 20, 1f),
            TrackingEvent.LocationNotRecorded(20, 1f)
        )
        // Outcome per state, in the order of `events`: Start, Pause, Resume, Stop, LocationReceived,
        // LocationNotRecorded.
        val expected = mapOf(
            "Idle" to listOf("Tracking", "Idle", "Idle", "Idle", "Idle", "Idle"),
            "Tracking" to listOf("Tracking", "Paused", "Tracking", "Finished", "Tracking", "Tracking"),
            "Paused" to listOf("Paused", "Paused", "Tracking", "Finished", "Paused", "Paused"),
            "Finished" to listOf("Tracking", "Finished", "Finished", "Finished", "Finished", "Finished")
        )

        assertEquals(states.map(::stateName).toSet(), expected.keys, "every state has a row")
        states.forEach { state ->
            val row = expected.getValue(stateName(state))
            assertEquals(events.size, row.size, "${stateName(state)} has a decision for every event")
            events.forEachIndexed { index, event ->
                assertEquals(
                    row[index],
                    stateName(useCase(state, event)),
                    "${eventName(event)} from ${stateName(state)}"
                )
            }
        }
    }

    private fun stateName(state: TrackingState): String = when (state) {
        is TrackingState.Idle -> "Idle"
        is TrackingState.Tracking -> "Tracking"
        is TrackingState.Paused -> "Paused"
        is TrackingState.Finished -> "Finished"
    }

    private fun eventName(event: TrackingEvent): String = when (event) {
        is TrackingEvent.Start -> "Start"
        is TrackingEvent.Pause -> "Pause"
        is TrackingEvent.Resume -> "Resume"
        is TrackingEvent.Stop -> "Stop"
        is TrackingEvent.LocationReceived -> "LocationReceived"
        is TrackingEvent.LocationNotRecorded -> "LocationNotRecorded"
    }

    private fun sampleMetrics(
        elapsedMillis: Long = 10,
        lastUpdateElapsedRealtimeMillis: Long = 10,
        distanceMeters: Double = 100.0,
        // The start and a fix: the time runs from the first fix on.
        path: List<Coordinates> = listOf(startPoint, point1)
    ) = TrackingMetrics(
        elapsedMillis = elapsedMillis,
        lastUpdateElapsedRealtimeMillis = lastUpdateElapsedRealtimeMillis,
        distanceMeters = distanceMeters,
        path = path
    )

    @Test
    fun `pause counts the time since the last location fix`() {
        val metrics = sampleMetrics(elapsedMillis = 10_000, lastUpdateElapsedRealtimeMillis = 50_000)

        val paused = useCase(TrackingState.Tracking(metrics), TrackingEvent.Pause(elapsedRealtimeMillis = 54_000))

        val pausedMetrics = assertIs<TrackingState.Paused>(paused).metrics
        assertEquals(14_000, pausedMetrics.elapsedMillis)
        assertEquals(54_000, pausedMetrics.lastUpdateElapsedRealtimeMillis)
    }

    @Test
    fun `stop while tracking counts the time since the last location fix`() {
        val metrics = sampleMetrics(elapsedMillis = 10_000, lastUpdateElapsedRealtimeMillis = 50_000)

        val finished = useCase(TrackingState.Tracking(metrics), TrackingEvent.Stop(elapsedRealtimeMillis = 53_000))

        val finishedMetrics = assertIs<TrackingState.Finished>(finished).metrics
        assertEquals(13_000, finishedMetrics.elapsedMillis)
        assertEquals(53_000, finishedMetrics.lastUpdateElapsedRealtimeMillis)
    }

    @Test
    fun `a pause between two fixes is not counted and the time before it is`() {
        val start = TrackingState.Tracking(sampleMetrics(elapsedMillis = 0, lastUpdateElapsedRealtimeMillis = 0))
        val paused = useCase(start, TrackingEvent.Pause(elapsedRealtimeMillis = 4_000))
        val resumed = useCase(paused, TrackingEvent.Resume(elapsedRealtimeMillis = 64_000))

        val fix = TrackingEvent.LocationReceived(point2, elapsedRealtimeMillis = 66_000, speedMetersPerSecond = null)
        val afterFix = useCase(resumed, fix)

        // 4 s before the Pause + 2 s after the Resume; the 60 s pause is not counted.
        assertEquals(6_000, assertIs<TrackingState.Tracking>(afterFix).metrics.elapsedMillis)
    }

    @Test
    fun `pause with an event time before the last fix adds nothing`() {
        val metrics = sampleMetrics(elapsedMillis = 10_000, lastUpdateElapsedRealtimeMillis = 50_000)

        val paused = useCase(TrackingState.Tracking(metrics), TrackingEvent.Pause(elapsedRealtimeMillis = 49_000))

        assertEquals(10_000, assertIs<TrackingState.Paused>(paused).metrics.elapsedMillis)
    }

    @Test
    fun `stop while tracking finishes without a current speed`() {
        val metrics = sampleMetrics().copy(currentSpeedMetersPerSecond = 3.1f)

        val finished = useCase(TrackingState.Tracking(metrics), TrackingEvent.Stop(elapsedRealtimeMillis = 10))

        assertEquals(TrackingState.Finished(metrics.copy(currentSpeedMetersPerSecond = null)), finished)
    }
}
