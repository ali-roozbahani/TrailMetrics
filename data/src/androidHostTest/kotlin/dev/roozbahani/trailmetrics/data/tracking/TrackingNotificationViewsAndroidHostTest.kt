package dev.roozbahani.trailmetrics.data.tracking

import android.app.Notification
import android.content.Context
import android.os.SystemClock
import android.view.View
import android.widget.TextView
import androidx.test.core.app.ApplicationProvider
import dev.roozbahani.trailmetrics.data.R
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import org.robolectric.shadows.ShadowSystemClock
import org.robolectric.util.ReflectionHelpers
import java.time.Duration
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** The expanded and the collapsed layout of `design/notification/spec.md`, drawn from the views of each state. */
internal open class TrackingNotificationViewsFixture {

    protected val context: Context = ApplicationProvider.getApplicationContext()
    protected val launcher = TestLauncherActivity(context)

    @Before
    fun setUp() {
        launcher.register()
        ShadowSystemClock.advanceBy(Duration.ofHours(3))
    }

    /** Recorded up to this moment. */
    protected fun metrics(elapsedMillis: Long = 872_000L, path: List<Coordinates> = listOf(START, END)) =
        TrackingMetrics(
            elapsedMillis = elapsedMillis,
            lastUpdateElapsedRealtimeMillis = SystemClock.elapsedRealtime(),
            distanceMeters = 2410.0,
            path = path
        )

    protected fun waiting() = TrackingState.Tracking(metrics(elapsedMillis = 0L, path = listOf(START)))

    protected val metricTexts = FakeNotificationMetricTexts("2.41 km", "14:32", "10.1 km/h")

    protected fun remoteViews(state: TrackingState, texts: NotificationMetricTexts = metricTexts) =
        SystemClock.elapsedRealtime().let { now ->
            val content = trackingNotificationContent(context, state, ActivityType.Running, texts, now)
            trackingNotificationViews(context, content, now)
        }

    protected fun views(state: TrackingState) = AppliedTrackingViews(context, remoteViews(state))

    protected fun notification(state: TrackingState): Notification =
        buildTrackingNotification(context, "channel", state, ActivityType.Running, metricTexts)

    protected companion object {
        val START = Coordinates(51.336, 12.388)
        val END = Coordinates(51.338, 12.388)
        val CELLS = listOf(
            R.id.tracking_notification_distance_cell,
            R.id.tracking_notification_time_cell,
            R.id.tracking_notification_speed_cell
        )
    }
}

/** What the expanded layout shows in each state, and what its buttons send. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
internal class TrackingNotificationViewsAndroidHostTest : TrackingNotificationViewsFixture() {

    @Test
    fun `recording shows the three metrics, a running time, Pause and Stop`() {
        val views = views(TrackingState.Tracking(metrics()))

        assertEquals("2.41 km", views.text(R.id.tracking_notification_distance))
        assertEquals("10.1 km/h", views.text(R.id.tracking_notification_speed))
        assertEquals("Speed", views.text(R.id.tracking_notification_speed_label))
        assertTrue(views.isShown(R.id.tracking_notification_running_time))
        assertTrue(views.isRunning(R.id.tracking_notification_running_time))
        assertEquals("14:32", views.text(R.id.tracking_notification_running_time))
        assertFalse(views.isShown(R.id.tracking_notification_time))
        assertEquals(listOf("Pause", "Stop"), views.shownButtons())
    }

    @Test
    fun `paused shows a standing time, the average speed, Resume and Stop`() {
        val views = views(TrackingState.Paused(metrics()))

        assertEquals("Avg. speed", views.text(R.id.tracking_notification_speed_label))
        assertFalse(views.isShown(R.id.tracking_notification_running_time))
        assertFalse(views.isRunning(R.id.tracking_notification_running_time))
        assertTrue(views.isShown(R.id.tracking_notification_time))
        assertEquals("14:32", views.text(R.id.tracking_notification_time))
        assertEquals(listOf("Resume", "Stop"), views.shownButtons())
    }

    @Test
    fun `a pause drawn again later shows the same time`() {
        val paused = remoteViews(TrackingState.Paused(metrics()))

        ShadowSystemClock.advanceBy(Duration.ofMinutes(10))

        val views = AppliedTrackingViews(context, paused)
        assertEquals("14:32", views.text(R.id.tracking_notification_time))
        assertEquals("2.41 km · 14:32 · 10.1 km/h", views.text(R.id.tracking_notification_line))
    }

    @Test
    fun `a recording drawn again later shows the time of then`() {
        val recording = remoteViews(TrackingState.Tracking(metrics()))

        ShadowSystemClock.advanceBy(Duration.ofMinutes(10))

        val views = AppliedTrackingViews(context, recording)
        assertEquals("24:32", views.text(R.id.tracking_notification_running_time))
        assertEquals("2.41 km · 24:32 · 10.1 km/h", views.text(R.id.tracking_notification_running_line))
    }

    @Test
    fun `an hour and more is shown with the hours`() {
        val views = views(TrackingState.Tracking(metrics(elapsedMillis = 3_723_000L)))

        assertEquals("1:02:03", views.text(R.id.tracking_notification_running_time))
    }

    @Test
    fun `waiting shows Pause faded, without a tap, and Stop enabled`() {
        val views = views(waiting())

        assertEquals(listOf("Pause", "Stop"), views.shownButtons())
        assertFalse(views.isShown(R.id.tracking_notification_pause))
        val pause = views.view(R.id.tracking_notification_pause_disabled)
        assertEquals(0.38f, pause.alpha)
        assertFalse(pause.isEnabled)
        assertFalse(pause.isClickable)
        assertNull(views.tapIntent(R.id.tracking_notification_pause_disabled))
        assertTrue(views.view(R.id.tracking_notification_stop).isEnabled)
        assertFalse(views.isRunning(R.id.tracking_notification_running_time))
        assertFalse(views.isRunning(R.id.tracking_notification_running_line))
    }

    @Test
    fun `views drawn for one state take on the next one completely`() {
        val states = listOf(waiting(), TrackingState.Tracking(metrics()), TrackingState.Paused(metrics()))
        states.forEach { before ->
            states.forEach { after ->
                val views = views(before)

                views.reapply(remoteViews(after))

                val fresh = views(after)
                val message = "from ${before::class.simpleName} to ${after::class.simpleName}"
                assertEquals(fresh.shownButtons(), views.shownButtons(), message)
                RUNNING_AND_STANDING.forEach { assertEquals(fresh.isShown(it), views.isShown(it), message) }
                CELLS.forEach {
                    assertEquals(fresh.view(it).contentDescription, views.view(it).contentDescription, message)
                }
                assertEquals(
                    fresh.isRunning(R.id.tracking_notification_running_time),
                    views.isRunning(R.id.tracking_notification_running_time),
                    message
                )
            }
        }
    }

    @Test
    fun `Pause and Resume start the service itself, each with its own action and never an Activity`() {
        val pause = views(TrackingState.Tracking(metrics())).tapPendingIntent(R.id.tracking_notification_pause)
        val resume = views(TrackingState.Paused(metrics())).tapPendingIntent(R.id.tracking_notification_resume)

        listOf(
            pause to "dev.roozbahani.trailmetrics.action.PAUSE_TRACKING",
            resume to "dev.roozbahani.trailmetrics.action.RESUME_TRACKING"
        ).forEach { (pendingIntent, action) ->
            val sent = shadowOf(assertNotNull(pendingIntent, action))
            assertTrue(sent.isForegroundService, action)
            assertTrue(sent.isImmutable, action)
            assertEquals(action, sent.savedIntent.action)
            assertEquals(TrackingService::class.java.name, sent.savedIntent.component?.className)
        }
    }

    @Test
    fun `the Stop button opens the app with the authorized stop action in every state`() {
        listOf(waiting(), TrackingState.Tracking(metrics()), TrackingState.Paused(metrics())).forEach { state ->
            val stop = assertNotNull(views(state).tapPendingIntent(R.id.tracking_notification_stop), "$state")

            val sent = shadowOf(stop)
            assertTrue(sent.isActivity)
            assertTrue(sent.isImmutable)
            assertEquals(TrackingService.ACTION_STOP_TRACKING, sent.savedIntent.action)
            assertTrue(StopTrackingAuthorization.isAuthorized(sent.savedIntent))
        }
    }

    @Test
    fun `a finished session has no Pause and no Resume to tap`() {
        val views = views(TrackingState.Finished(metrics()))

        assertNull(views.tapIntent(R.id.tracking_notification_pause))
        assertNull(views.tapIntent(R.id.tracking_notification_resume))
        assertEquals(listOf("Pause", "Stop"), views.shownButtons())
    }

    private companion object {
        val RUNNING_AND_STANDING = listOf(
            R.id.tracking_notification_running_time,
            R.id.tracking_notification_time,
            R.id.tracking_notification_running_line,
            R.id.tracking_notification_line,
            R.id.tracking_notification_line_description
        )
    }
}

/** The collapsed line, what is read out, and what the notification around the views has. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
internal class TrackingNotificationLineAndroidHostTest : TrackingNotificationViewsFixture() {

    @Test
    fun `the collapsed form is one line without buttons`() {
        val paused = views(TrackingState.Paused(metrics()))
        assertTrue(paused.isShown(R.id.tracking_notification_line))
        assertEquals("2.41 km · 14:32 · 10.1 km/h", paused.text(R.id.tracking_notification_line))
        assertNull(paused.collapsed.findViewById(R.id.tracking_notification_stop))

        val recording = views(TrackingState.Tracking(metrics()))
        assertFalse(recording.isShown(R.id.tracking_notification_line))
        assertTrue(recording.isRunning(R.id.tracking_notification_running_line))
        assertEquals("2.41 km · 14:32 · 10.1 km/h", recording.text(R.id.tracking_notification_running_line))
    }

    @Test
    fun `a new distance is in the running line at once, not with the next second`() {
        val views = views(TrackingState.Tracking(metrics()))

        val further = FakeNotificationMetricTexts("2.42 km", "14:32", "9.8 km/h")
        views.reapply(remoteViews(TrackingState.Tracking(metrics()), further))

        assertEquals("2.42 km · 14:32 · 9.8 km/h", views.text(R.id.tracking_notification_running_line))
    }

    @Test
    fun `a percent sign in a metric does not break the running line`() {
        val texts = FakeNotificationMetricTexts("2.41 %s", "14:32", "10 %d")
        val views = AppliedTrackingViews(context, remoteViews(TrackingState.Tracking(metrics()), texts))

        assertEquals("2.41 %s · 14:32 · 10 %d", views.text(R.id.tracking_notification_running_line))
    }

    @Test
    fun `the notification puts its custom views into the system's decorated style`() {
        val extras = notification(TrackingState.Tracking(metrics())).extras

        assertEquals(
            Notification.DecoratedCustomViewStyle::class.java.name,
            extras.getString(Notification.EXTRA_TEMPLATE)
        )
        assertTrue(extras.getBoolean("android.contains.customView"))
    }

    @Test
    fun `surfaces that ignore the custom views get the title and the line`() {
        val extras = notification(TrackingState.Tracking(metrics())).extras

        assertEquals("TrailMetrics", extras.getCharSequence(Notification.EXTRA_TITLE).toString())
        assertEquals("2.41 km · 14:32 · 10.1 km/h", extras.getCharSequence(Notification.EXTRA_TEXT).toString())
        assertFalse(extras.getBoolean(Notification.EXTRA_SHOW_CHRONOMETER), "a second time in the header")
    }

    // Without this the system may hold the notification back for 10 s: it has no action buttons of its own.
    @Test
    fun `the notification asks to be shown at once`() {
        val notification = notification(waiting())

        // The SDK has no getter for it.
        val behavior = ReflectionHelpers.getField<Int>(notification, "mFgsDeferBehavior")
        assertEquals(Notification.FOREGROUND_SERVICE_IMMEDIATE, behavior)
    }

    @Test
    fun `each metric is read as its label and value`() {
        val paused = views(TrackingState.Paused(metrics()))
        assertEquals(
            listOf("Distance: 2.41 km", "Time: 14:32", "Avg. speed: 10.1 km/h"),
            CELLS.map { paused.view(it).contentDescription }
        )

        val recording = views(TrackingState.Tracking(metrics()))
        // The running time speaks for itself, with the label next to it.
        assertNull(recording.view(R.id.tracking_notification_time_cell).contentDescription)
        assertTrue(recording.isShown(R.id.tracking_notification_line_description))
        assertEquals(
            "Distance: 2.41 km, Speed: 10.1 km/h",
            recording.view(R.id.tracking_notification_line_description).contentDescription
        )
    }
}

/** The colors and the sizes of the layout. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE) // the texts are measured, to see them shrink
@Config(sdk = [35])
internal class TrackingNotificationLookAndroidHostTest : TrackingNotificationViewsFixture() {

    @Test
    fun `the buttons have the light colors of the design tokens`() = assertButtonColors(
        pause = 0xFF7A5900,
        resume = 0xFF1B6D24,
        stop = 0xFFBA1A1A
    )

    @Test
    @Config(qualifiers = "night")
    fun `the buttons have the dark colors of the design tokens`() = assertButtonColors(
        pause = 0xFFFFDF99,
        resume = 0xFF88D982,
        stop = 0xFFFFB4AB
    )

    @Test
    @Config(sdk = [26, 35])
    fun `the buttons are at least 48 dp high and wide and stand on their own centered row`() {
        val views = views(TrackingState.Tracking(metrics()))
        val root = views.expanded.laidOut()

        val minimum = (48 * context.resources.displayMetrics.density).toInt()
        val pause = views.view(R.id.tracking_notification_pause)
        val stop = views.view(R.id.tracking_notification_stop)
        listOf(pause, stop).forEach {
            assertTrue(it.height >= minimum, "height ${it.height}")
            assertTrue(it.width >= minimum, "width ${it.width}")
        }
        val row = stop.parent as View
        assertEquals(row.width.toFloat(), (pause.left + stop.right).toFloat(), absoluteTolerance = 2f)
        assertTrue(root.height > 0)
    }

    @Test
    fun `with large text the values shrink to stay on one line and the buttons stay`() {
        val normal = views(TrackingState.Paused(metrics())).also { it.expanded.laidOut() }
        RuntimeEnvironment.setFontScale(2f)
        val large = views(TrackingState.Paused(metrics())).also {
            it.expanded.laidOut()
            it.collapsed.laidOut()
        }

        val full = (normal.view(R.id.tracking_notification_speed) as TextView).textSize * 2
        val speed = large.view(R.id.tracking_notification_speed) as TextView
        assertTrue(speed.textSize < full, "${speed.textSize} of $full")
        listOf(speed, large.view(R.id.tracking_notification_line) as TextView).forEach {
            assertEquals(1, it.lineCount, "${it.text} at ${it.textSize}")
        }
        assertEquals(listOf("Resume", "Stop"), large.shownButtons())
        val resume = large.view(R.id.tracking_notification_resume) as TextView
        assertEquals(1, resume.lineCount)
        assertEquals(0, resume.layout.getEllipsisCount(0))
    }

    private fun assertButtonColors(pause: Long, resume: Long, stop: Long) {
        val views = views(waiting())
        fun colorOf(id: Int) = (views.view(id) as TextView).currentTextColor.toUInt().toString(16)

        assertEquals(pause.toUInt().toString(16), colorOf(R.id.tracking_notification_pause))
        assertEquals(pause.toUInt().toString(16), colorOf(R.id.tracking_notification_pause_disabled))
        assertEquals(resume.toUInt().toString(16), colorOf(R.id.tracking_notification_resume))
        assertEquals(stop.toUInt().toString(16), colorOf(R.id.tracking_notification_stop))
    }

    /** Laid out in the width a phone of 360 dp gives a notification. */
    private fun View.laidOut(): View = apply {
        val width = (328 * context.resources.displayMetrics.density).toInt()
        measure(
            View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY),
            View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED)
        )
        layout(0, 0, measuredWidth, measuredHeight)
    }
}
