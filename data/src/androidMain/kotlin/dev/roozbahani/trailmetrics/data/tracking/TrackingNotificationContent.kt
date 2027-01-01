package dev.roozbahani.trailmetrics.data.tracking

import android.content.Context
import dev.roozbahani.trailmetrics.data.R
import dev.roozbahani.trailmetrics.domain.model.TrackingState

/**
 * The text of the tracking notification for [state], from the string resources of `data`
 * (`tracking_notification_*`), with the metrics from [metricTexts].
 */
internal fun trackingNotificationText(
    context: Context,
    state: TrackingState,
    metricTexts: NotificationMetricTexts
): String = when (state) {
    is TrackingState.Tracking ->
        context.getString(R.string.tracking_notification_tracking, metricTexts.distance(state.metrics.distanceMeters))
    is TrackingState.Paused ->
        context.getString(
            R.string.tracking_notification_paused,
            metricTexts.distance(state.metrics.distanceMeters),
            metricTexts.elapsedTime(state.metrics.elapsedMillis)
        )
    is TrackingState.Idle, is TrackingState.Finished -> context.getString(R.string.tracking_notification_setting_up)
}
