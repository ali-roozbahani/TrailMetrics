package dev.roozbahani.trailmetrics.data.tracking

import android.app.PendingIntent
import android.content.Context
import android.view.View
import android.widget.RemoteViews
import dev.roozbahani.trailmetrics.data.R

/** What a tap on each button of the expanded notification sends. */
internal class TrackingNotificationIntents(
    val pause: PendingIntent,
    val resume: PendingIntent,
    val stop: PendingIntent
)

/** The custom views inside the system's decorated template. */
internal class TrackingNotificationViews(val collapsed: RemoteViews, val expanded: RemoteViews)

/*
 * The system can apply a new notification's views onto the ones it already shows, so every property that differs
 * between two states is set in each of them.
 *
 * The running time is a Chronometer, which counts without a new notification. A standing time is a text instead: a
 * stopped Chronometer computes its text from its base again whenever the system draws the notification anew, and a
 * pause would then count as time.
 */

/** The layout of `design/notification/spec.md`. */
internal fun expandedTrackingViews(
    context: Context,
    content: TrackingNotificationContent,
    nowElapsedRealtimeMillis: Long,
    intents: TrackingNotificationIntents
): RemoteViews = RemoteViews(context.packageName, R.layout.tracking_notification_expanded).apply {
    setTextViewText(R.id.tracking_notification_distance, content.distance)
    setContentDescription(R.id.tracking_notification_distance_cell, distanceDescription(context, content))

    setTextViewText(R.id.tracking_notification_time, content.time)
    setChronometer(
        R.id.tracking_notification_running_time,
        nowElapsedRealtimeMillis - content.elapsedMillis,
        null,
        content.isTimeRunning
    )
    setVisible(R.id.tracking_notification_running_time, content.isTimeRunning)
    setVisible(R.id.tracking_notification_time, !content.isTimeRunning)
    setContentDescription(
        R.id.tracking_notification_time_cell,
        // A fixed description would go stale while the time runs: the Chronometer and its label are read instead.
        if (content.isTimeRunning) {
            null
        } else {
            metricDescription(context, context.getString(R.string.tracking_notification_label_time), content.time)
        }
    )

    setTextViewText(R.id.tracking_notification_speed, content.speed)
    setTextViewText(R.id.tracking_notification_speed_label, content.speedLabel)
    setContentDescription(
        R.id.tracking_notification_speed_cell,
        metricDescription(context, content.speedLabel, content.speed)
    )

    setVisible(R.id.tracking_notification_pause, content.button == SessionButton.Pause)
    setVisible(R.id.tracking_notification_pause_disabled, content.button == SessionButton.PauseDisabled)
    setVisible(R.id.tracking_notification_resume, content.button == SessionButton.Resume)
    when (content.button) {
        SessionButton.Pause -> setOnClickPendingIntent(R.id.tracking_notification_pause, intents.pause)
        SessionButton.Resume -> setOnClickPendingIntent(R.id.tracking_notification_resume, intents.resume)
        SessionButton.PauseDisabled -> Unit
    }
    setOnClickPendingIntent(R.id.tracking_notification_stop, intents.stop)
}

/** The one line the collapsed notification shows. */
internal fun collapsedTrackingViews(
    context: Context,
    content: TrackingNotificationContent,
    nowElapsedRealtimeMillis: Long
): RemoteViews = RemoteViews(context.packageName, R.layout.tracking_notification_collapsed).apply {
    setTextViewText(R.id.tracking_notification_line, trackingNotificationLine(context, content))
    // The Chronometer puts its time in the place of %s.
    val runningLine = context.getString(
        R.string.tracking_notification_line,
        content.distance.escapedForFormat(),
        "%s",
        content.speed.escapedForFormat()
    )
    // Before the base, and so not left to setChronometer, which sets the base first: only the base draws the text anew,
    // and the line would show without its distance and speed until the next second.
    setString(R.id.tracking_notification_running_line, "setFormat", runningLine)
    setChronometer(
        R.id.tracking_notification_running_line,
        nowElapsedRealtimeMillis - content.elapsedMillis,
        runningLine,
        content.isTimeRunning
    )
    setVisible(R.id.tracking_notification_running_line, content.isTimeRunning)
    setVisible(R.id.tracking_notification_line, !content.isTimeRunning)
    setVisible(R.id.tracking_notification_line_description, content.isTimeRunning)
    setContentDescription(
        R.id.tracking_notification_line_description,
        context.getString(
            R.string.tracking_notification_metrics_description,
            distanceDescription(context, content),
            metricDescription(context, content.speedLabel, content.speed)
        )
    )
}

/** The collapsed line with the time of this moment, also for the surfaces that ignore the custom views. */
internal fun trackingNotificationLine(context: Context, content: TrackingNotificationContent): String =
    context.getString(R.string.tracking_notification_line, content.distance, content.time, content.speed)

private fun distanceDescription(context: Context, content: TrackingNotificationContent): String =
    metricDescription(context, context.getString(R.string.tracking_notification_label_distance), content.distance)

private fun metricDescription(context: Context, label: String, value: String): String =
    context.getString(R.string.tracking_notification_metric_description, label, value)

private fun String.escapedForFormat(): String = replace("%", "%%")

private fun RemoteViews.setVisible(viewId: Int, isVisible: Boolean) =
    setViewVisibility(viewId, if (isVisible) View.VISIBLE else View.GONE)
