package dev.roozbahani.trailmetrics.data.tracking

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import dev.roozbahani.trailmetrics.data.R
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** What the tracking notification says in each state of `design/notification/spec.md`. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class TrackingNotificationContentAndroidHostTest {

    private val context: Context = ApplicationProvider.getApplicationContext()
    private val metricTexts = FakeNotificationMetricTexts()

    private fun metrics(path: List<Coordinates> = listOf(START, END)) = TrackingMetrics(
        elapsedMillis = 60_000L,
        lastUpdateElapsedRealtimeMillis = 100_000L,
        distanceMeters = if (path.size > 1) 240.0 else 0.0,
        currentSpeedMetersPerSecond = 3.5f,
        path = path
    )

    private fun contentOf(state: TrackingState, activityType: ActivityType? = ActivityType.Running) =
        trackingNotificationContent(context, state, activityType, metricTexts, nowElapsedRealtimeMillis = 105_000L)

    @Test
    fun `recording shows the running time, the current speed, Pause and no state text`() {
        val content = contentOf(TrackingState.Tracking(metrics()))

        assertEquals("Running", content.subText)
        assertEquals(listOf(240.0), metricTexts.distancesAsked)
        assertTrue(content.isTimeRunning)
        assertEquals(65_000L, content.elapsedMillis)
        assertEquals("Speed", content.speedLabel)
        assertEquals(listOf<Float?>(3.5f), metricTexts.speedsAsked)
        assertEquals(SessionButton.Pause, content.button)
    }

    @Test
    fun `paused shows a standing time, the average speed and Resume`() {
        val content = contentOf(TrackingState.Paused(metrics()))

        assertEquals("Running · Paused", content.subText)
        assertFalse(content.isTimeRunning)
        assertEquals(60_000L, content.elapsedMillis)
        assertEquals("Avg. speed", content.speedLabel)
        assertEquals(listOf<Float?>(4f), metricTexts.speedsAsked)
        assertEquals(SessionButton.Resume, content.button)
    }

    @Test
    fun `waiting for the first fix shows zeros, a standing time and a disabled Pause`() {
        val content = contentOf(TrackingState.Tracking(metrics(path = listOf(START)).copy(elapsedMillis = 0L)))

        assertEquals("Running · Finding your location…", content.subText)
        assertEquals(listOf(0.0), metricTexts.distancesAsked)
        assertEquals(listOf(0L), metricTexts.elapsedTimesAsked)
        assertEquals(listOf<Float?>(0f), metricTexts.speedsAsked)
        assertFalse(content.isTimeRunning)
        assertEquals("Speed", content.speedLabel)
        assertEquals(SessionButton.PauseDisabled, content.button)
    }

    @Test
    fun `before a session is known it is drawn as waiting`() {
        val content = contentOf(TrackingState.Idle, activityType = null)

        assertEquals("Finding your location…", content.subText)
        assertEquals(listOf<Float?>(0f), metricTexts.speedsAsked)
        assertFalse(content.isTimeRunning)
        assertEquals(SessionButton.PauseDisabled, content.button)
    }

    @Test
    fun `a finished session offers neither Pause nor Resume and its time stands still`() {
        val content = contentOf(TrackingState.Finished(metrics()))

        assertEquals("Running", content.subText)
        assertFalse(content.isTimeRunning)
        assertEquals(SessionButton.PauseDisabled, content.button)
    }

    @Test
    fun `a session without an activity type shows its state text only, or nothing`() {
        assertEquals("Paused", contentOf(TrackingState.Paused(metrics()), activityType = null).subText)
        assertNull(contentOf(TrackingState.Tracking(metrics()), activityType = null).subText)
    }

    @Test
    fun `each activity type has its name`() {
        val names = ActivityType.entries.map { contentOf(TrackingState.Tracking(metrics()), it).subText }

        assertEquals(listOf<String?>("Running", "Cycling", "Walking"), names)
    }

    @Test
    fun `an unknown speed is passed on as unknown`() {
        contentOf(TrackingState.Tracking(metrics().copy(currentSpeedMetersPerSecond = null)))

        assertEquals(listOf<Float?>(null), metricTexts.speedsAsked)
    }

    @Test
    fun `the title and the channel name keep their texts`() {
        assertEquals("TrailMetrics", context.getString(R.string.tracking_notification_title))
        assertEquals("Tracking", context.getString(R.string.tracking_notification_channel))
    }

    private companion object {
        val START = Coordinates(51.336, 12.388)
        val END = Coordinates(51.338, 12.388)
    }
}
