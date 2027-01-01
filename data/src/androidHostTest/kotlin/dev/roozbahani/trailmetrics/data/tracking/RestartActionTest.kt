package dev.roozbahani.trailmetrics.data.tracking

import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.util.Logger
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

class RestartActionTest {

    private fun metrics(distanceMeters: Double) = TrackingMetrics(
        elapsedMillis = 60_000L,
        lastUpdateElapsedRealtimeMillis = 60_000L,
        distanceMeters = distanceMeters,
        path = listOf(Coordinates(51.336, 12.388))
    )

    @Test
    fun `no stored session stops silently`() {
        assertEquals(RestartAction.StopSilently, restartActionFor(TrackingState.Idle, isFollowed = false))
    }

    @Test
    fun `a paused session leaves the paused notice with its distance`() {
        val action = restartActionFor(TrackingState.Paused(metrics(850.4)), isFollowed = false)

        assertEquals(RestartAction.ShowNotice(RestartNotice.Paused(850.4)), action)
    }

    @Test
    fun `a finished session leaves the finished notice`() {
        val action = restartActionFor(TrackingState.Finished(metrics(5000.0)), isFollowed = false)

        assertEquals(RestartAction.ShowNotice(RestartNotice.Finished), action)
    }

    @Test
    fun `a session that is live in the process keeps the service`() {
        val live = TrackingState.Tracking(metrics(10.0))

        assertEquals(RestartAction.KeepTracking, restartActionFor(live, isFollowed = false))
        assertEquals(RestartAction.KeepTracking, restartActionFor(live, isFollowed = true))
    }

    @Test
    fun `a session the service already follows keeps the service while paused and leaves no notice at its end`() {
        val states = listOf(
            TrackingState.Paused(metrics(850.4)),
            TrackingState.Finished(metrics(5000.0)),
            TrackingState.Idle
        )

        assertEquals(
            listOf(RestartAction.KeepTracking, RestartAction.StopSilently, RestartAction.StopSilently),
            states.map { restartActionFor(it, isFollowed = true) }
        )
    }

    private class RecordingEffects : RestartEffects {
        val calls = mutableListOf<String>()

        override fun stopService() {
            calls += "stop"
        }

        override fun leaveNotice(notice: RestartNotice) {
            calls += "notice: $notice"
        }

        override fun keepTracking() {
            calls += "keep"
        }
    }

    private class RecordingLogger : Logger {
        val messages = mutableListOf<String>()

        override fun debug(tag: String, message: String) {
            messages += message
        }

        override fun error(tag: String, message: String) {
            messages += message
        }
    }

    @Test
    fun `an empty restore stops the service`() = runTest {
        val effects = RecordingEffects()

        handleRestart(isFollowed = false, { TrackingState.Idle }, RecordingLogger(), effects)

        assertEquals(listOf("stop"), effects.calls)
    }

    @Test
    fun `a paused restore leaves the one notice and nothing else`() = runTest {
        val effects = RecordingEffects()

        handleRestart(isFollowed = false, { TrackingState.Paused(metrics(850.0)) }, RecordingLogger(), effects)

        assertEquals(listOf("notice: ${RestartNotice.Paused(850.0)}"), effects.calls)
    }

    @Test
    fun `a live restore keeps tracking`() = runTest {
        val effects = RecordingEffects()

        handleRestart(isFollowed = false, { TrackingState.Tracking(metrics(10.0)) }, RecordingLogger(), effects)

        assertEquals(listOf("keep"), effects.calls)
    }

    @Test
    fun `a restore that throws is logged and leaves the restore-failed notice`() = runTest {
        val effects = RecordingEffects()
        val logger = RecordingLogger()

        handleRestart(isFollowed = false, { error("unreadable") }, logger, effects)

        assertEquals(listOf("notice: ${RestartNotice.RestoreFailed}"), effects.calls)
        assertTrue(
            "Restoring the session after a restart failed: IllegalStateException" in logger.messages,
            logger.messages.toString()
        )
    }

    @Test
    fun `a cancelled restore is not turned into a stop`() = runTest {
        val effects = RecordingEffects()

        assertFailsWith<CancellationException> {
            handleRestart(isFollowed = false, { throw CancellationException("cancelled") }, RecordingLogger(), effects)
        }
        assertEquals(emptyList(), effects.calls)
    }
}
