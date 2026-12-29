package dev.roozbahani.trailmetrics.domain.route

import dev.roozbahani.trailmetrics.domain.model.ActivityRecord
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.MAX_POINTS_PER_LINE
import dev.roozbahani.trailmetrics.domain.util.distanceTo
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue

class DrawnPathTest {

    private val corner = listOf(at(0, 0), at(0, 100), at(100, 100))

    @Test
    fun `without a plan the path is drawn as recorded`() {
        val path = listOf(at(0, 0), at(3, 10), at(5, 20))
        val drawn = DrawnPath.of(emptyList()).after(path, emptyList())

        assertEquals(listOf(path), drawn.points())
        assertEquals(path.last(), drawn.location)
        assertFalse(drawn.isOnRoute)
        assertEquals(drawn.travelDirection, drawn.pathDirection)
    }

    @Test
    fun `near the route the path and the location are drawn on it with its corner`() {
        val drawn = DrawnPath.of(corner).after(listOf(at(6, 80), at(8, 92), at(20, 109)), emptyList())

        assertTrue(drawn.isOnRoute)
        val line = drawn.points().single()
        assertTrue(line.any { it.distanceTo(at(0, 100)) < 0.1 }, "the line cuts the corner: $line")
        assertNear(at(20, 100), drawn.location)
        assertNear(at(0, 80), line.first())
        assertAngle(90.0, drawn.pathDirection)
    }

    @Test
    fun `away from the route everything is where it was recorded`() {
        val path = listOf(at(0, 10), at(0, 20), at(-26, 24), at(-40, 24))
        val drawn = DrawnPath.of(corner).after(path, emptyList())

        assertFalse(drawn.isOnRoute)
        assertEquals(path.takeLast(2), drawn.points().single().takeLast(2))
        assertEquals(path.last(), drawn.location)
        assertAngle(270.0, drawn.pathDirection)
    }

    @Test
    fun `near the limit the drawing does not go to and fro`() {
        val route = listOf(at(0, 0), at(0, 500))
        fun isOnRouteAfter(vararg offsets: Int): Boolean =
            DrawnPath.of(route)
                .after(offsets.mapIndexed { index, east -> at(east, 10 + index * 8) }, emptyList())
                .isOnRoute

        assertTrue(isOnRouteAfter(10, 18, 22, 19, 23))
        assertFalse(isOnRouteAfter(10, 26))
        assertFalse(isOnRouteAfter(10, 26, 22, 18, 23))
        assertTrue(isOnRouteAfter(10, 26, 22, 16))
    }

    @Test
    fun `a loop begins at its start and not at its end`() {
        val loop = listOf(at(0, 0), at(0, 200), at(200, 200), at(200, 0), at(0, 0))
        val drawn = DrawnPath.of(loop).after(listOf(at(2, 0), at(3, 9), at(2, 20)), emptyList())

        assertNear(at(0, 20), drawn.location)
        assertAngle(0.0, drawn.pathDirection)
    }

    @Test
    fun `a crossing does not take the drawing over to the other way`() {
        // North through the crossing at (0, 100), round, and back west to east through it.
        val eight = listOf(at(0, 0), at(0, 200), at(-100, 200), at(-100, 100), at(200, 100))
        val walk = (0..190 step 5).map { north -> at(if (north % 10 == 0) 6 else -6, north) }
        val route = DrawnPath.of(eight)

        walk.indices.drop(1).forEach { index ->
            val drawn = route.after(walk.take(index + 1), emptyList())
            assertNear(meters(0.0, walk[index].northMeters()), drawn.location, "after ${index + 1} points")
            if (index > 1) assertAngle(0.0, drawn.pathDirection)
        }
    }

    @Test
    fun `the way back on the same street points back`() {
        val outAndBack = listOf(at(0, 0), at(0, 100), at(0, 0))
        val out = (0..100 step 10).map { at(2, it) }
        val back = (90 downTo 20 step 10).map { at(-2, it) }
        val drawn = DrawnPath.of(outAndBack).after(out + back, emptyList())

        assertNear(at(0, 20), drawn.location)
        assertAngle(180.0, drawn.pathDirection)
    }

    @Test
    fun `against the route the arrow points the way the user goes`() {
        val drawn = DrawnPath.of(corner).after((90 downTo 40 step 10).map { at(3, it) }, emptyList())

        assertNear(at(0, 40), drawn.location)
        assertAngle(180.0, drawn.pathDirection)
    }

    @Test
    fun `after a detour the path joins the route further on and is not drawn along what was left out`() {
        val spur = listOf(at(0, 0), at(0, 100), at(150, 100), at(150, 200), at(0, 200), at(0, 300))
        val path = listOf(at(0, 80), at(0, 98), at(-40, 130), at(-40, 170), at(0, 215), at(0, 225))
        val drawn = DrawnPath.of(spur).after(path, emptyList())

        assertNear(at(0, 225), drawn.location)
        assertTrue(drawn.points().single().none { it.eastMeters() > 5 }, "drawn along the part that was left out")
    }

    @Test
    fun `a Pause leaves a gap also on the route`() {
        val path = listOf(at(2, 0), at(2, 20), at(3, 60), at(3, 80))
        val drawn = DrawnPath.of(corner).after(path, segmentStarts = listOf(2))

        assertEquals(2, drawn.lines.size)
        assertNear(at(0, 20), drawn.points()[0].last())
        assertNear(at(0, 60), drawn.points()[1].first())
    }

    @Test
    fun `a segment of one point draws no line`() {
        val path = listOf(at(0, 0), at(0, 10), at(0, 40), at(0, 80), at(0, 90))
        val drawn = DrawnPath.of(emptyList()).after(path, segmentStarts = listOf(2, 3))

        assertEquals(listOf(path.take(2), path.drop(3)), drawn.points())
    }

    @Test
    fun `a segment longer than one line is cut into lines that share their end points`() {
        val path = List(MAX_POINTS_PER_LINE * 2) { at(0, it * 10) }

        val lines = DrawnPath.of(emptyList()).after(path, emptyList()).points()

        // 0..255, 255..510, 510..511.
        assertEquals(listOf(MAX_POINTS_PER_LINE, MAX_POINTS_PER_LINE, 2), lines.map { it.size })
        lines.zipWithNext { line, next -> assertEquals(line.last(), next.first()) }
        assertEquals(path, lines.first() + lines.drop(1).flatMap { it.drop(1) })
    }

    @Test
    fun `point by point gives the same lines as at once and keeps the unchanged ones`() {
        val route = (0..90).map { onCircle(it * 4.0) }
        val path = (0..900).map { onCircle(it * 0.4, radius = 400.0 + (it % 9)) }
        var drawn = DrawnPath.of(route)
        path.indices.forEach { index ->
            val before = drawn
            drawn = drawn.after(path.take(index + 1), emptyList())
            before.lines.dropLast(1).forEachIndexed { line, kept -> assertSame(kept, drawn.lines[line]) }
        }

        assertEquals(DrawnPath.of(route).after(path, emptyList()).points(), drawn.points())
        assertTrue(drawn.lines.size > 3)
        drawn.points().zipWithNext { line, next -> assertEquals(line.last(), next.first(), "a gap between two lines") }
        assertSame(drawn, drawn.after(path, emptyList()))
    }

    @Test
    fun `a line that a Pause ends stays the same instance`() {
        val path = listOf(at(2, 0), at(2, 20), at(3, 60), at(3, 80))
        val before = DrawnPath.of(corner).after(path.take(2), emptyList())

        val after = before.after(path, segmentStarts = listOf(2))

        assertSame(before.lines.single(), after.lines.first())
    }

    @Test
    fun `another session's path is drawn from its beginning`() {
        val drawn = DrawnPath.of(emptyList()).after(listOf(at(0, 0), at(0, 10)), emptyList())
        val other = listOf(at(50, 0), at(60, 0), at(70, 0))

        assertEquals(listOf(other), drawn.after(other, emptyList()).points())
        assertNull(drawn.after(emptyList(), emptyList()).location)
    }

    @Test
    fun `before the first fix there is no location and no line`() {
        val drawn = DrawnPath.of(corner).after(listOf(at(0, 0)), emptyList())

        assertNull(drawn.location)
        assertNull(drawn.travelDirection)
        assertTrue(drawn.lines.isEmpty())
    }

    @Test
    fun `a plan of one place is no route to draw on`() {
        val drawn = DrawnPath.of(listOf(at(0, 0), at(0, 0))).after(listOf(at(0, 0), at(0, 10)), emptyList())

        assertFalse(drawn.isOnRoute)
        assertNear(at(0, 10), drawn.location)
    }

    @Test
    fun `a saved activity is drawn as the live map drew it`() {
        val path = listOf(at(6, 80), at(8, 92), at(20, 109), at(22, 104), at(45, 103))
        val live = DrawnPath.of(corner).after(path, listOf(3))

        val lines = activity(corner, path, listOf(3)).drawnLines()

        assertEquals(live.points(), lines.map { it.points })
        val withoutPlan = activity(emptyList(), path, listOf(3)).drawnLines()
        assertEquals(listOf(path.take(3), path.drop(3)), withoutPlan.map { it.points })
    }

    private fun DrawnPath.points() = lines.map { it.points }

    private fun activity(plan: List<Coordinates>, path: List<Coordinates>, starts: List<Int>) = ActivityRecord(
        id = 1L, activityType = ActivityType.Walking, startedAtEpochMillis = 0L, endedAtEpochMillis = 1L,
        distanceMeters = 1.0, durationMillis = 1L, averageSpeedMetersPerSecond = null, calories = null,
        plannedRoutePoints = plan, actualPath = path, snapshotFilePath = null, actualPathSegmentStarts = starts
    )

    private fun assertNear(expected: Coordinates, actual: Coordinates?, message: String = "") {
        val distance = expected.distanceTo(assertNotNull(actual, message))
        assertTrue(distance < 0.5, "$distance m from the expected place $message")
    }

    private fun assertAngle(expected: Double, actual: Double?) {
        val off = (assertNotNull(actual) - expected + 540.0).mod(360.0) - 180.0
        assertEquals(0.0, off, absoluteTolerance = 1.0)
    }

    private fun onCircle(degrees: Double, radius: Double = 400.0): Coordinates =
        meters(radius * sin(degrees * PI / 180), radius * cos(degrees * PI / 180))

    private fun at(east: Int, north: Int) = meters(east.toDouble(), north.toDouble())

    private fun meters(east: Double, north: Double) =
        Coordinates(52.0 + north / METERS_PER_DEGREE, 13.0 + east / (METERS_PER_DEGREE * cos(52.0 * PI / 180)))

    private fun Coordinates.northMeters() = (latitude - 52.0) * METERS_PER_DEGREE

    private fun Coordinates.eastMeters() = (longitude - 13.0) * METERS_PER_DEGREE * cos(52.0 * PI / 180)

    private companion object {
        const val METERS_PER_DEGREE = 111_194.93
    }
}
