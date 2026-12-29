package dev.roozbahani.trailmetrics.domain.tracking

import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import kotlin.test.Test
import kotlin.test.assertEquals

class PositionFilterTest {

    private val filter = PositionFilter(ActivityType.Walking, startedAtElapsedRealtimeMillis = 0L)
    private val recording = metrics(path = listOf(north(-50.0), north(0.0)))

    @Test
    fun `a step of a walking user is recorded`() {
        assertEquals(FixUse.Step, filter.use(fix(north(4.5), speed = 1.4f), 3_000L, recording))
    }

    @Test
    fun `a fix with poor accuracy is unusable even as the first one`() {
        assertEquals(FixUse.Step, filter.use(fix(north(20.0), speed = 1.4f, accuracy = 30f), 10_000L, recording))
        assertEquals(FixUse.Unusable, filter.use(fix(north(40.0), speed = 1.4f, accuracy = 30.5f), 20_000L, recording))
        val waiting = metrics(path = listOf(north(0.0)))
        assertEquals(FixUse.Unusable, filter.use(fix(north(1.0), accuracy = 65f), 21_000L, waiting))
    }

    @Test
    fun `a jump no walker makes is unusable and the same place is reachable later`() {
        assertEquals(FixUse.Unusable, filter.use(fix(north(60.0), speed = 1.4f), 1_000L, recording))
        assertEquals(FixUse.Step, filter.use(fix(north(60.0), speed = 1.4f), 8_000L, recording))
    }

    @Test
    fun `a jump is judged by the time since the user was last known to stand there`() {
        assertEquals(FixUse.Standing, filter.use(fix(north(1.0), speed = 0f), 600_000L, recording))
        assertEquals(FixUse.Unusable, filter.use(fix(north(200.0), speed = 1f), 601_000L, recording))
    }

    @Test
    fun `the limit of a jump is the activity's`() {
        val distance = fix(north(28.0), speed = 9f)
        assertEquals(FixUse.Unusable, filter.use(distance, 1_000L, recording))
        assertEquals(FixUse.Step, PositionFilter(ActivityType.Cycling, 0L).use(distance, 1_000L, recording))
        assertEquals(FixUse.Step, PositionFilter(null, 0L).use(distance, 1_000L, recording))
    }

    @Test
    fun `the jitter around a standing user is not a step`() {
        assertEquals(FixUse.Standing, filter.use(fix(north(9.0), speed = 0.1f), 3_000L, recording))
        assertEquals(FixUse.Standing, filter.use(fix(north(-14.0), speed = 0f, accuracy = 10f), 6_000L, recording))
        assertEquals(FixUse.Step, filter.use(fix(north(11.0), speed = 0.1f), 9_000L, recording))
    }

    @Test
    fun `without a speed a fix inside its own accuracy is not a step`() {
        assertEquals(FixUse.Standing, filter.use(fix(north(11.0), speed = null, accuracy = 12f), 9_000L, recording))
        assertEquals(FixUse.Step, filter.use(fix(north(13.0), speed = null, accuracy = 12f), 12_000L, recording))
    }

    @Test
    fun `the first fix is always recorded and is a step only when the user moved`() {
        val waiting = metrics(path = listOf(north(0.0)))
        assertEquals(FixUse.Step, filter.use(fix(north(6.0), speed = 1.4f), 4_000L, waiting))
        assertEquals(FixUse.NewSegment, filter.use(fix(north(2.0), speed = 1.4f), 4_000L, waiting))
        assertEquals(FixUse.NewSegment, filter.use(fix(north(150.0), speed = 1.4f), 5_000L, waiting))
    }

    @Test
    fun `the first fix after a Resume begins a segment wherever it is`() {
        val resumed = recording.copy(awaitingFirstFixAfterResume = true)
        assertEquals(FixUse.NewSegment, filter.use(fix(north(5_000.0)), 1_000L, resumed))
        assertEquals(FixUse.Unusable, filter.use(fix(north(5_000.0), accuracy = 200f), 1_000L, resumed))
    }

    @Test
    fun `a fix that does not say its accuracy is taken as it is`() {
        assertEquals(FixUse.Step, filter.use(fix(north(5_000.0), accuracy = null), 0L, recording))
    }

    private fun fix(at: Coordinates, speed: Float? = null, accuracy: Float? = 5f) =
        LocationUpdate.Success(at, speedMetersPerSecond = speed, accuracyMeters = accuracy)

    private fun metrics(path: List<Coordinates>) =
        TrackingMetrics(elapsedMillis = 0L, lastUpdateElapsedRealtimeMillis = 0L, distanceMeters = 0.0, path = path)

    private fun north(meters: Double) = Coordinates(52.0 + meters / 111_195.0, 13.0)
}
