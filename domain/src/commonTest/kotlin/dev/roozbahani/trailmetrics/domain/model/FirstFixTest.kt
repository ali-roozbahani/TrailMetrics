package dev.roozbahani.trailmetrics.domain.model

import dev.roozbahani.trailmetrics.domain.usecase.UpdateTrackingStateUseCase
import dev.roozbahani.trailmetrics.domain.util.distanceTo
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertTrue

/** [isWaitingForFirstFix], and the recorded time, which starts at the first fix. */
class FirstFixTest {

    private val start = Coordinates(52.0, 13.0)
    private val firstFix = Coordinates(52.001, 13.0)
    private val secondFix = Coordinates(52.002, 13.0)
    private val updateTrackingState = UpdateTrackingStateUseCase()
    private val waiting = updateTrackingState(TrackingState.Idle, TrackingEvent.Start(start, 10_000L))

    private fun TrackingState.after(event: TrackingEvent) = updateTrackingState(this, event)

    private fun fixAt(point: Coordinates, elapsedRealtimeMillis: Long) =
        TrackingEvent.LocationReceived(point, elapsedRealtimeMillis, speedMetersPerSecond = null)

    @Test
    fun `a session waits from its start to its first fix`() {
        assertTrue(waiting.isWaitingForFirstFix())
        assertFalse(waiting.after(fixAt(firstFix, 40_000L)).isWaitingForFirstFix())
    }

    @Test
    fun `only a Tracking session waits`() {
        assertFalse(TrackingState.Idle.isWaitingForFirstFix())
        assertFalse(waiting.after(TrackingEvent.Pause(20_000L)).isWaitingForFirstFix())
        assertFalse(waiting.after(TrackingEvent.Stop(20_000L)).isWaitingForFirstFix())
    }

    @Test
    fun `the shown time stands at 0 while waiting and runs from the first fix`() {
        assertEquals(0L, waiting.displayedElapsedMillis(39_000L))

        val recording = waiting.after(fixAt(firstFix, 40_000L))

        assertEquals(0L, recording.displayedElapsedMillis(40_000L))
        assertEquals(3_000L, recording.displayedElapsedMillis(43_000L))
    }

    @Test
    fun `the first fix records no time and its distance from the start and the second fix the time between them`() {
        val afterFirst = assertIs<TrackingState.Tracking>(waiting.after(fixAt(firstFix, 40_000L)))
        assertEquals(0L, afterFirst.metrics.elapsedMillis)
        assertEquals(40_000L, afterFirst.metrics.lastUpdateElapsedRealtimeMillis)
        assertEquals(start.distanceTo(firstFix), afterFirst.metrics.distanceMeters)

        val afterSecond = assertIs<TrackingState.Tracking>(afterFirst.after(fixAt(secondFix, 45_000L)))

        assertEquals(5_000L, afterSecond.metrics.elapsedMillis)
    }

    @Test
    fun `a pause and a stop while waiting record no time`() {
        val paused = assertIs<TrackingState.Paused>(waiting.after(TrackingEvent.Pause(20_000L)))
        val finished = assertIs<TrackingState.Finished>(waiting.after(TrackingEvent.Stop(20_000L)))

        assertEquals(0L, paused.metrics.elapsedMillis)
        assertEquals(0L, finished.metrics.elapsedMillis)
    }

    @Test
    fun `a session resumed before its first fix still waits and records from that fix`() {
        val resumed = waiting.after(TrackingEvent.Pause(20_000L)).after(TrackingEvent.Resume(30_000L))
        assertTrue(resumed.isWaitingForFirstFix())
        assertEquals(0L, resumed.displayedElapsedMillis(39_000L))

        val recording = resumed.after(fixAt(firstFix, 40_000L))

        assertFalse(recording.isWaitingForFirstFix())
        assertEquals(0L, recording.displayedElapsedMillis(40_000L))
        assertEquals(2_000L, recording.displayedElapsedMillis(42_000L))
    }

    @Test
    fun `a session resumed after its first fix does not wait and counts from the resume`() {
        val resumed = waiting.after(fixAt(firstFix, 40_000L))
            .after(TrackingEvent.Pause(41_000L))
            .after(TrackingEvent.Resume(50_000L))

        assertFalse(resumed.isWaitingForFirstFix())
        assertEquals(3_000L, resumed.displayedElapsedMillis(52_000L))
    }
}
