package dev.roozbahani.trailmetrics.data.tracking

import android.app.PendingIntent
import android.content.Context
import android.content.Intent

/**
 * The tap target of a notification that brings the session to the front: MainActivity reads ACTION_OPEN_TRACKING and
 * navigates to the Tracking screen. The action only navigates and changes no session, so, unlike Stop, it carries no
 * secret: any app sending it gets the screen of a session that exists, nothing more. SINGLE_TOP delivers it to a
 * running Activity (onNewIntent) instead of a second one.
 *
 * Each notification passes its own [requestCode], so their PendingIntents never replace each other: the foreground
 * body uses 2, the session-ended notification 3 (0 is Stop, 1 the restart notice's launcher intent).
 */
internal fun buildOpenTrackingPendingIntent(context: Context, requestCode: Int): PendingIntent {
    val openIntent = launchIntent(context).apply {
        action = TrackingService.ACTION_OPEN_TRACKING
        flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
    }
    return PendingIntent.getActivity(
        context,
        requestCode,
        openIntent,
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
    )
}
