package dev.roozbahani.trailmetrics.domain.model

import kotlin.test.Test
import kotlin.test.assertEquals

class PathSegmentsTest {

    private val a = Coordinates(51.0, 12.0)
    private val b = Coordinates(51.1, 12.1)
    private val c = Coordinates(51.2, 12.2)
    private val d = Coordinates(51.3, 12.3)
    private val e = Coordinates(51.4, 12.4)

    @Test
    fun `no starts give the whole path as one segment`() {
        assertEquals(listOf(listOf(a, b, c)), pathSegmentsOf(listOf(a, b, c), emptyList()))
    }

    @Test
    fun `no points give no segment whatever the starts`() {
        assertEquals(emptyList(), pathSegmentsOf(emptyList(), listOf(1, 2)))
    }

    @Test
    fun `each start begins a segment`() {
        assertEquals(
            listOf(listOf(a, b), listOf(c, d), listOf(e)),
            pathSegmentsOf(listOf(a, b, c, d, e), listOf(2, 4))
        )
    }

    @Test
    fun `starts that are not increasing or out of range are ignored`() {
        // 0 and a repeated 2 and a 1 after 2 are not increasing; 5 and -1 are outside 1..lastIndex.
        assertEquals(
            listOf(listOf(a, b), listOf(c, d, e)),
            pathSegmentsOf(listOf(a, b, c, d, e), listOf(0, -1, 2, 2, 1, 5))
        )
    }

    @Test
    fun `a one-point segment is kept but not drawn`() {
        val metrics = TrackingMetrics(
            elapsedMillis = 0,
            lastUpdateElapsedRealtimeMillis = 0,
            distanceMeters = 0.0,
            path = listOf(a, b, c),
            pathSegmentStarts = listOf(1)
        )

        assertEquals(listOf(listOf(a), listOf(b, c)), metrics.pathSegments)
        assertEquals(listOf(listOf(b, c)), metrics.pathSegmentsToDraw)
    }

    @Test
    fun `a path of one point is one segment and draws nothing`() {
        val metrics = TrackingMetrics(
            elapsedMillis = 0,
            lastUpdateElapsedRealtimeMillis = 0,
            distanceMeters = 0.0,
            path = listOf(a)
        )

        assertEquals(listOf(listOf(a)), metrics.pathSegments)
        assertEquals(emptyList(), metrics.pathSegmentsToDraw)
    }

    @Test
    fun `an activity follows its starts and one stored without starts is one segment`() {
        val withStarts = activity(listOf(a, b, c, d), listOf(2))
        val withoutStarts = activity(listOf(a, b, c, d), emptyList())

        assertEquals(listOf(listOf(a, b), listOf(c, d)), withStarts.actualPathSegments)
        assertEquals(listOf(listOf(a, b), listOf(c, d)), withStarts.actualPathSegmentsToDraw)
        assertEquals(listOf(listOf(a, b, c, d)), withoutStarts.actualPathSegments)
    }

    @Test
    fun `an activity with an empty path has no segment to draw`() {
        assertEquals(emptyList(), activity(emptyList(), emptyList()).actualPathSegmentsToDraw)
    }

    private fun activity(path: List<Coordinates>, starts: List<Int>) = ActivityRecord(
        id = 1,
        activityType = ActivityType.Running,
        startedAtEpochMillis = 0,
        endedAtEpochMillis = 0,
        distanceMeters = 0.0,
        durationMillis = 0,
        averageSpeedMetersPerSecond = null,
        calories = null,
        plannedRoutePoints = emptyList(),
        actualPath = path,
        snapshotFilePath = null,
        actualPathSegmentStarts = starts
    )
}
