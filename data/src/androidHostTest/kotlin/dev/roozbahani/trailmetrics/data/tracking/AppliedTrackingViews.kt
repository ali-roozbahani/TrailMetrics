package dev.roozbahani.trailmetrics.data.tracking

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.view.View
import android.widget.Chronometer
import android.widget.FrameLayout
import android.widget.TextView
import dev.roozbahani.trailmetrics.data.R
import org.robolectric.Shadows.shadowOf
import org.robolectric.util.ReflectionHelpers

/** The notification's custom views, applied as the system does it. */
internal class AppliedTrackingViews(private val context: Context, views: TrackingNotificationViews) {

    val expanded: View = views.expanded.apply(context, FrameLayout(context))
    val collapsed: View = views.collapsed.apply(context, FrameLayout(context))

    /** As the system does for a new notification of the same id. */
    fun reapply(views: TrackingNotificationViews) {
        views.expanded.reapply(context, expanded)
        views.collapsed.reapply(context, collapsed)
    }

    fun view(id: Int): View = expanded.findViewById(id) ?: collapsed.findViewById(id)

    fun text(id: Int): String = (view(id) as TextView).text.toString()

    fun isShown(id: Int): Boolean = view(id).visibility == View.VISIBLE

    fun isRunning(id: Int): Boolean = ReflectionHelpers.getField(view(id) as Chronometer, "mStarted")

    /** The texts of the buttons that are shown, in their order. */
    fun shownButtons(): List<String> = BUTTONS.filter(::isShown).map(::text)

    /** What a tap on the view sends, or null when it takes none. */
    fun tapIntent(id: Int): Intent? = tapPendingIntent(id)?.let { shadowOf(it).savedIntent }

    fun tapPendingIntent(id: Int): PendingIntent? {
        val view = view(id)
        val tag = view.resources.getIdentifier("pending_intent_tag", "id", "android")
        return view.getTag(tag) as? PendingIntent
    }

    private companion object {
        val BUTTONS = listOf(
            R.id.tracking_notification_pause,
            R.id.tracking_notification_pause_disabled,
            R.id.tracking_notification_resume,
            R.id.tracking_notification_stop
        )
    }
}
