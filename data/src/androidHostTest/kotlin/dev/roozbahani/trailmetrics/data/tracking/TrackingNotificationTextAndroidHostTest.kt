package dev.roozbahani.trailmetrics.data.tracking

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import dev.roozbahani.trailmetrics.data.R
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import kotlin.test.assertEquals

/**
 * The tracking notification's texts come from the string resources of `data`, the same texts as before they
 * moved there.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class TrackingNotificationTextAndroidHostTest {

    private val context: Context = ApplicationProvider.getApplicationContext()

    private fun metrics(distanceMeters: Double) = TrackingMetrics(
        elapsedMillis = 60_000L,
        lastUpdateElapsedRealtimeMillis = 60_000L,
        distanceMeters = distanceMeters,
        path = listOf(Coordinates(51.336, 12.388))
    )

    @Test
    fun `a tracking session shows Tracking and the distance`() {
        val metricTexts = FakeNotificationMetricTexts(distanceText = "1.23 km")

        assertEquals(
            "Tracking · 1.23 km",
            trackingNotificationText(context, TrackingState.Tracking(metrics(1234.0)), metricTexts)
        )
        assertEquals(listOf(1234.0), metricTexts.distancesAsked)
    }

    @Test
    fun `a paused session shows Paused, the distance and the elapsed time`() {
        val metricTexts = FakeNotificationMetricTexts(distanceText = "850 m", elapsedTimeText = "01:00")

        assertEquals(
            "Paused · 850 m · 01:00",
            trackingNotificationText(context, TrackingState.Paused(metrics(850.4)), metricTexts)
        )
        assertEquals(listOf(850.4), metricTexts.distancesAsked)
        assertEquals(listOf(60_000L), metricTexts.elapsedTimesAsked)
    }

    @Test
    fun `an idle or finished session shows Setting up`() {
        val metricTexts = FakeNotificationMetricTexts()

        assertEquals("Setting up...", trackingNotificationText(context, TrackingState.Idle, metricTexts))
        assertEquals(
            "Setting up...",
            trackingNotificationText(context, TrackingState.Finished(metrics(10.0)), metricTexts)
        )
        assertEquals(emptyList<Double>(), metricTexts.distancesAsked)
    }

    @Test
    fun `the title, the Stop label and the channel name keep their texts`() {
        assertEquals("TrailMetrics", context.getString(R.string.tracking_notification_title))
        assertEquals("Stop", context.getString(R.string.tracking_notification_stop))
        assertEquals("Tracking", context.getString(R.string.tracking_notification_channel))
    }
}
