package dev.roozbahani.trailmetrics.data.tracking

import android.app.Notification
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.SystemClock
import androidx.core.app.NotificationCompat
import dev.roozbahani.trailmetrics.data.R
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.TrackingState

/** The ongoing notification of [TrackingService] (`design/notification/spec.md`). */
internal fun buildTrackingNotification(
    context: Context,
    channelId: String,
    state: TrackingState,
    activityType: ActivityType?,
    metricTexts: NotificationMetricTexts
): Notification {
    val now = SystemClock.elapsedRealtime()
    val content = trackingNotificationContent(context, state, activityType, metricTexts, now)
    val views = trackingNotificationViews(context, content, now)
    return NotificationCompat.Builder(context, channelId)
        .setStyle(NotificationCompat.DecoratedCustomViewStyle())
        .setCustomContentView(views.collapsed)
        .setCustomBigContentView(views.expanded)
        .setSubText(content.subText)
        .setContentTitle(context.getString(R.string.tracking_notification_title))
        .setContentText(trackingNotificationLine(context, content))
        .setSmallIcon(R.drawable.ic_notif_location)
        .setContentIntent(buildOpenTrackingPendingIntent(context, OPEN_TRACKING_REQUEST_CODE))
        // From API 31 the system holds back a foreground service's notification for up to 10 s, unless it has action
        // buttons; the buttons of a custom view do not count.
        .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
        .setOngoing(true)
        .build()
}

internal fun trackingNotificationViews(
    context: Context,
    content: TrackingNotificationContent,
    nowElapsedRealtimeMillis: Long
): TrackingNotificationViews {
    val intents = TrackingNotificationIntents(
        pause = buildSessionPendingIntent(context, TrackingService.ACTION_PAUSE_TRACKING, PAUSE_REQUEST_CODE),
        resume = buildSessionPendingIntent(context, TrackingService.ACTION_RESUME_TRACKING, RESUME_REQUEST_CODE),
        stop = buildStopPendingIntent(context)
    )
    return TrackingNotificationViews(
        collapsed = collapsedTrackingViews(context, content, nowElapsedRealtimeMillis),
        expanded = expandedTrackingViews(context, content, nowElapsedRealtimeMillis, intents)
    )
}

/**
 * Pause and Resume go to the service itself, so the app is not opened. The service is not exported: unlike Stop, they
 * need no secret.
 */
private fun buildSessionPendingIntent(context: Context, action: String, requestCode: Int): PendingIntent =
    PendingIntent.getForegroundService(
        context,
        requestCode,
        Intent(context, TrackingService::class.java).setAction(action),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
    )

// Targets the app's launcher Activity (MainActivity, in the androidApp/app module, which `data` cannot name), not
// the service: Stop only pauses the session, and the stop sheet of the Tracking screen asks what becomes of it, so
// the app has to come to the front, whether it is in the foreground, in the background or not running at all.
// The service and its notification stay until the sheet is answered. That Activity is exported (it is the
// launcher), so the intent carries the secret of StopTrackingAuthorization: without it any app could send the same
// action.
private fun buildStopPendingIntent(context: Context): PendingIntent {
    val stopIntent = launchIntent(context).apply {
        action = TrackingService.ACTION_STOP_TRACKING
        flags = Intent.FLAG_ACTIVITY_NEW_TASK or
            Intent.FLAG_ACTIVITY_CLEAR_TOP or
            Intent.FLAG_ACTIVITY_SINGLE_TOP
    }
    StopTrackingAuthorization.authorize(stopIntent)
    return PendingIntent.getActivity(
        context, 0, stopIntent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
    )
}

// Not 0 (Stop), 1 (the restart notice's launcher intent) or 3 (the session-ended notification).
private const val OPEN_TRACKING_REQUEST_CODE = 2
private const val PAUSE_REQUEST_CODE = 4
private const val RESUME_REQUEST_CODE = 5
