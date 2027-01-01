package dev.roozbahani.trailmetrics.data.tracking

import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import org.junit.Test
import kotlin.test.assertEquals

class TrackingNotificationPaceTest {

    private val pace = TrackingNotificationPace()
    private val recording = TrackingState.Tracking(metrics(distanceMeters = 10.0))

    @Test
    fun `new metrics wait until the last post is 10 s old`() {
        pace.onPosted(recording, ActivityType.Running, nowMillis = 1_000L)

        val moved = TrackingState.Tracking(metrics(distanceMeters = 20.0))
        assertEquals(7_000L, pace.waitMillis(moved, ActivityType.Running, nowMillis = 4_000L))
        assertEquals(0L, pace.waitMillis(moved, ActivityType.Running, nowMillis = 11_000L))
        assertEquals(0L, pace.waitMillis(moved, ActivityType.Running, nowMillis = 60_000L))
    }

    @Test
    fun `what changes the buttons or the header does not wait`() {
        assertEquals(0L, pace.waitMillis(recording, ActivityType.Running, nowMillis = 0L))
        pace.onPosted(recording, ActivityType.Running, nowMillis = 0L)

        val paused = TrackingState.Paused(metrics(distanceMeters = 10.0))
        assertEquals(0L, pace.waitMillis(paused, ActivityType.Running, nowMillis = 1L))
        assertEquals(0L, pace.waitMillis(TrackingState.Idle, ActivityType.Running, nowMillis = 1L))
        assertEquals(0L, pace.waitMillis(recording, ActivityType.Cycling, nowMillis = 1L))
    }

    private fun metrics(distanceMeters: Double) = TrackingMetrics(
        elapsedMillis = 60_000L,
        lastUpdateElapsedRealtimeMillis = 60_000L,
        distanceMeters = distanceMeters,
        path = listOf(Coordinates(47.0, 8.0))
    )
}
