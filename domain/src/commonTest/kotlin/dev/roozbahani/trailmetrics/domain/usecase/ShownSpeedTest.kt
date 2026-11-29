package dev.roozbahani.trailmetrics.domain.usecase

import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class ShownSpeedTest {

    private val path = listOf(Coordinates(51.336, 12.388), Coordinates(51.327, 12.394))

    @Test
    fun `Idle shows no speed`() {
        assertNull(TrackingState.Idle.shownSpeed())
    }

    @Test
    fun `Tracking shows the speed of the last fix`() {
        val state = TrackingState.Tracking(metrics(currentSpeed = 2.5f))

        assertEquals(ShownSpeed(SpeedKind.Current, 2.5f), state.shownSpeed())
    }

    @Test
    fun `Tracking before its first fix shows an unknown current speed`() {
        val state = TrackingState.Tracking(metrics(currentSpeed = null))

        assertEquals(ShownSpeed(SpeedKind.Current, null), state.shownSpeed())
    }

    @Test
    fun `Paused shows the recorded distance over the recorded time`() {
        // 400 m in 200 s: 2 m/s.
        val state = TrackingState.Paused(metrics(distance = 400.0, elapsed = 200_000L))

        assertEquals(ShownSpeed(SpeedKind.Average, 2.0f), state.shownSpeed())
    }

    @Test
    fun `Paused ignores a current speed and shows the average`() {
        val state = TrackingState.Paused(metrics(distance = 400.0, elapsed = 200_000L, currentSpeed = 9f))

        assertEquals(ShownSpeed(SpeedKind.Average, 2.0f), state.shownSpeed())
    }

    @Test
    fun `Finished shows the recorded distance over the recorded time`() {
        // 1500 m in 600 s: 2.5 m/s.
        val state = TrackingState.Finished(metrics(distance = 1_500.0, elapsed = 600_000L))

        assertEquals(ShownSpeed(SpeedKind.Average, 2.5f), state.shownSpeed())
    }

    @Test
    fun `Paused and Finished with no distance yet show an unknown average`() {
        val metrics = metrics(distance = 0.0, elapsed = 30_000L)

        assertEquals(ShownSpeed(SpeedKind.Average, null), TrackingState.Paused(metrics).shownSpeed())
        assertEquals(ShownSpeed(SpeedKind.Average, null), TrackingState.Finished(metrics).shownSpeed())
    }

    @Test
    fun `Paused and Finished with no time yet show an unknown average`() {
        val metrics = metrics(distance = 10.0, elapsed = 0L)

        assertEquals(ShownSpeed(SpeedKind.Average, null), TrackingState.Paused(metrics).shownSpeed())
        assertEquals(ShownSpeed(SpeedKind.Average, null), TrackingState.Finished(metrics).shownSpeed())
    }

    private fun metrics(distance: Double = 100.0, elapsed: Long = 50_000L, currentSpeed: Float? = null) =
        TrackingMetrics(
            elapsedMillis = elapsed,
            lastUpdateElapsedRealtimeMillis = elapsed,
            distanceMeters = distance,
            path = path,
            currentSpeedMetersPerSecond = currentSpeed
        )
}
