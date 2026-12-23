package dev.roozbahani.trailmetrics.domain.route

import dev.roozbahani.trailmetrics.domain.model.ActivityRecord
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.tracking.RouteCompletionTracker
import dev.roozbahani.trailmetrics.domain.util.distanceTo
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class RepeatedRouteTest {

    // region the line

    @Test
    fun `the planned route wins over the recorded path and keeps its corners length and type`() {
        val planned = listOf(at(0.0, 0.0), at(0.0, 1_000.0), at(800.0, 1_000.0))

        val repeated = assertNotNull(
            activity(planned = planned, recorded = listOf(at(0.0, 0.0), at(5.0, 5.0)), type = ActivityType.Cycling)
                .toRepeatedRoute()
        )

        assertEquals(ActivityType.Cycling, repeated.activityType)
        assertTrue(repeated.line.containsAll(planned))
        assertEquals(planned.first(), repeated.line.first())
        assertEquals(planned.last(), repeated.line.last())
        assertEquals(1_800.0, repeated.route.distanceMeters, absoluteTolerance = 1.0)
        assertEquals(repeated.line.indices.toList(), repeated.route.points.map { it.order })
    }

    @Test
    fun `without a planned route the recorded segments are joined in order the gap of a pause as a straight piece`() {
        val recorded = listOf(at(0.0, 0.0), at(300.0, 0.0), at(300.0, 400.0), at(0.0, 400.0))

        val repeated = assertNotNull(
            activity(recorded = recorded, segmentStarts = listOf(2)).toRepeatedRoute()
        )

        assertTrue(repeated.line.containsAll(recorded))
        assertEquals(1_000.0, repeated.route.distanceMeters, absoluteTolerance = 1.0)
    }

    @Test
    fun `a line of fewer than two different points cannot be repeated`() {
        listOf(emptyList(), listOf(HOME), listOf(HOME, HOME, HOME)).forEach { recorded ->
            val activity = activity(recorded = recorded)

            assertFalse(activity.canBeRepeated)
            assertNull(activity.toRepeatedRoute())
        }
        assertTrue(activity(recorded = listOf(HOME, HOME, at(10.0, 0.0))).canBeRepeated)
        assertTrue(activity(planned = listOf(HOME), recorded = listOf(HOME, at(10.0, 0.0))).canBeRepeated)
    }

    @Test
    fun `a long recording has at most 1000 points and stays within the tolerance of its path`() {
        val recorded = (0..36_000).map { second -> at(second * 2.5, 60 * sin(second / 40.0)) }

        val line = assertNotNull(activity(recorded = recorded).toRepeatedRoute()).line

        assertTrue(line.size <= 1_000, "${line.size} points")
        assertEquals(recorded.first(), line.first())
        assertEquals(recorded.last(), line.last())
    }

    @Test
    fun `a short recording changes by at most 5 m`() {
        val recorded = (0..1_200).map { second -> at(second * 2.5, 60 * sin(second / 40.0)) }

        val line = assertNotNull(activity(recorded = recorded).toRepeatedRoute()).line

        assertTrue(line.size < recorded.size / 4, "${line.size} points")
        recorded.forEach { point ->
            assertTrue(assertNotNull(nearestPointOnLine(line, point)).distanceMeters <= 5.01)
        }
    }

    @Test
    fun `repeating a repeated route does not add points`() {
        val once = assertNotNull(activity(planned = SQUARE).toRepeatedRoute()).line
        val twice = assertNotNull(activity(planned = once).toRepeatedRoute()).line

        assertEquals(once, twice)
    }

    // endregion

    // region what is tracked

    @Test
    fun `an open line is tracked as it is wherever the user stands`() {
        val line = lineOf(listOf(at(0.0, 0.0), at(0.0, 1_000.0), at(51.0, 0.0)))

        assertEquals(line, repeatedLineToTrack(line, location = at(0.0, 500.0)))
    }

    @Test
    fun `a loop begins at its point nearest to the user goes on in its own direction and ends there`() {
        val line = lineOf(SQUARE)

        val tracked = repeatedLineToTrack(line, location = at(530.0, 130.0))

        assertTrue(tracked.first().distanceTo(at(500.0, 130.0)) < 0.1)
        assertEquals(tracked.first(), tracked.last())
        assertEquals(CORNERS_FROM_THE_SECOND_SIDE, tracked.filter { it in SQUARE })
        assertEquals(2_000.0, tracked.zipWithNext { from, to -> from.distanceTo(to) }.sum(), absoluteTolerance = 1.0)
    }

    @Test
    fun `a line whose ends are within 50 m is a loop and the gap is part of the way round`() {
        val almostClosed = lineOf(SQUARE.dropLast(1) + at(0.0, 45.0))

        val tracked = repeatedLineToTrack(almostClosed, location = at(500.0, 250.0))

        assertEquals(tracked.first(), tracked.last())
        assertTrue(tracked.containsAll(listOf(at(0.0, 45.0), at(0.0, 0.0))))
    }

    @Test
    fun `an out-and-back starts outward`() {
        val line = lineOf(listOf(at(0.0, 0.0), at(0.0, 1_000.0), at(0.0, 0.0)))

        val tracked = repeatedLineToTrack(line, location = at(20.0, 300.0))

        assertTrue(tracked[1].distanceTo(at(0.0, 1_000.0)) < tracked[0].distanceTo(at(0.0, 1_000.0)))
    }

    @Test
    fun `a loop does not count as completed at the start and does after one round`() {
        val circle = (0..600).map { at(800 * sin(it * PI / 300), 800 - 800 * cos(it * PI / 300)) }
        val outAndBack = listOf(at(0.0, 0.0), at(0.0, 1_000.0), at(0.0, 0.0))
        val loops = listOf(
            activity(recorded = circle),
            activity(recorded = outAndBack),
            activity(planned = SQUARE),
            activity(planned = SQUARE.dropLast(1) + at(0.0, 45.0))
        )
        loops.forEach { activity ->
            val line = assertNotNull(activity.toRepeatedRoute()).line
            listOf(0.0, 0.25, 0.5, 0.75, 0.95, 1.0).forEach { fraction ->
                val start = line[(line.lastIndex * fraction).toInt()]
                val tracked = repeatedLineToTrack(line, start)
                val tracker = RouteCompletionTracker(tracked)

                // The first fixes wander around the start, also backwards along the loop.
                val wander = listOf(start, tracked[tracked.lastIndex - 1], start, tracked[1], start)
                wander.forEach { assertFalse(tracker.isReachedAt(it), "completed at the start, from $fraction") }
                val reachedAt = tracked.indexOfFirst { tracker.isReachedAt(it) }
                assertTrue(reachedAt >= tracked.size - 3, "completed at $reachedAt of ${tracked.size}, from $fraction")
            }
        }
    }

    // endregion

    private fun RouteCompletionTracker.isReachedAt(location: Coordinates): Boolean = update(
        location,
        TrackingState.Tracking(
            TrackingMetrics(
                elapsedMillis = 1_000L,
                lastUpdateElapsedRealtimeMillis = 1_000L,
                distanceMeters = 0.0,
                path = listOf(location)
            )
        )
    ).reachedNow

    private fun lineOf(planned: List<Coordinates>): List<Coordinates> =
        assertNotNull(activity(planned = planned).toRepeatedRoute()).line

    private val RepeatedRoute.line: List<Coordinates>
        get() = route.points.map { it.coordinates }

    private fun activity(
        planned: List<Coordinates> = emptyList(),
        recorded: List<Coordinates> = emptyList(),
        segmentStarts: List<Int> = emptyList(),
        type: ActivityType = ActivityType.Running
    ) = ActivityRecord(
        id = 1L,
        activityType = type,
        startedAtEpochMillis = 0L,
        endedAtEpochMillis = 1_000L,
        distanceMeters = 0.0,
        durationMillis = 1_000L,
        averageSpeedMetersPerSecond = null,
        calories = null,
        plannedRoutePoints = planned,
        actualPath = recorded,
        snapshotFilePath = null,
        actualPathSegmentStarts = segmentStarts
    )

    private companion object {
        val HOME = Coordinates(47.0, 8.0)
        val SQUARE =
            listOf(at(0.0, 0.0), at(500.0, 0.0), at(500.0, 500.0), at(0.0, 500.0), at(0.0, 0.0))
        val CORNERS_FROM_THE_SECOND_SIDE = listOf(at(500.0, 500.0), at(0.0, 500.0), at(0.0, 0.0), at(500.0, 0.0))

        fun at(northMeters: Double, eastMeters: Double) = metersFrom(HOME, northMeters, eastMeters)
    }
}
