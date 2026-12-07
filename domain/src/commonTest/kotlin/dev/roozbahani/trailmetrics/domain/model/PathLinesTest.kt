package dev.roozbahani.trailmetrics.domain.model

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotSame
import kotlin.test.assertSame

class PathLinesTest {

    private fun point(index: Int) = Coordinates(latitude = index / 1000.0, longitude = index / 1000.0)

    private fun metrics(pointCount: Int, segmentStarts: List<Int> = emptyList()) = TrackingMetrics(
        elapsedMillis = 0,
        lastUpdateElapsedRealtimeMillis = 0,
        distanceMeters = 0.0,
        path = List(pointCount) { point(it) },
        pathSegmentStarts = segmentStarts
    )

    @Test
    fun `a segment longer than one line is cut into lines that share their end points`() {
        val count = MAX_POINTS_PER_LINE * 2

        val lines = metrics(count).pathLines(emptyList())

        // 0..255, 255..510, 510..511.
        assertEquals(listOf(MAX_POINTS_PER_LINE, MAX_POINTS_PER_LINE, 2), lines.map { it.points.size })
        assertEquals(lines[0].points.last(), lines[1].points.first())
        assertEquals(lines[1].points.last(), lines[2].points.first())
        val joined = lines.first().points + lines.drop(1).flatMap { it.points.drop(1) }
        assertEquals(List(count) { point(it) }, joined)
    }

    @Test
    fun `a new point keeps every line but the last`() {
        val count = MAX_POINTS_PER_LINE * 2
        val before = metrics(count).pathLines(emptyList())

        val after = metrics(count + 1).pathLines(before)

        assertSame(before[0], after[0])
        assertSame(before[1], after[1])
        assertNotSame(before[2], after[2])
        assertEquals(3, after[2].points.size)
    }

    @Test
    fun `the same path gives the same lines`() {
        val before = metrics(10, segmentStarts = listOf(5)).pathLines(emptyList())

        val after = metrics(10, segmentStarts = listOf(5)).pathLines(before)

        assertEquals(2, after.size)
        assertSame(before[0], after[0])
        assertSame(before[1], after[1])
    }

    @Test
    fun `a new segment adds a line and keeps the others`() {
        val before = metrics(5).pathLines(emptyList())

        val after = metrics(7, segmentStarts = listOf(5)).pathLines(before)

        assertEquals(2, after.size)
        assertSame(before[0], after[0])
        assertEquals(listOf(point(5), point(6)), after[1].points)
    }

    @Test
    fun `a line of another path is not reused`() {
        val before = metrics(5).pathLines(emptyList())
        val otherPath = TrackingMetrics(
            elapsedMillis = 0,
            lastUpdateElapsedRealtimeMillis = 0,
            distanceMeters = 0.0,
            path = List(5) { Coordinates(10.0 + it, 10.0) }
        )

        val after = otherPath.pathLines(before)

        assertNotSame(before[0], after[0])
        assertEquals(otherPath.path, after[0].points)
    }

    @Test
    fun `a segment of one point draws no line`() {
        assertEquals(emptyList(), metrics(1).pathLines(emptyList()))
    }
}
