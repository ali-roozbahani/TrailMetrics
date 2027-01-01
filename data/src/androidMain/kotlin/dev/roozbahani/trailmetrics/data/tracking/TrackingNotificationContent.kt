package dev.roozbahani.trailmetrics.data.tracking

import android.content.Context
import androidx.annotation.StringRes
import dev.roozbahani.trailmetrics.data.R
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.model.displayedElapsedMillis
import dev.roozbahani.trailmetrics.domain.model.isWaitingForFirstFix
import dev.roozbahani.trailmetrics.domain.usecase.ShownSpeed
import dev.roozbahani.trailmetrics.domain.usecase.SpeedKind
import dev.roozbahani.trailmetrics.domain.usecase.sessionMetrics
import dev.roozbahani.trailmetrics.domain.usecase.shownSpeed

/** The button next to Stop. */
internal enum class SessionButton { Pause, PauseDisabled, Resume }

/** What the tracking notification shows for one state of the session (`design/notification/spec.md`, "States"). */
internal data class TrackingNotificationContent(
    /** For the system's header line; null without an activity type and a state text. */
    val subText: String?,
    val distance: String,
    val elapsedMillis: Long,
    /** [elapsedMillis] as the app shows it. */
    val time: String,
    val isTimeRunning: Boolean,
    val speedLabel: String,
    val speed: String,
    val button: SessionButton
)

/**
 * Idle is drawn as waiting for the first fix: the service starts with it before it knows the session. Finished shows
 * for an instant only, before the service ends.
 *
 * [nowElapsedRealtimeMillis] is a time of `SystemClock.elapsedRealtime()`.
 */
internal fun trackingNotificationContent(
    context: Context,
    state: TrackingState,
    activityType: ActivityType?,
    metricTexts: NotificationMetricTexts,
    nowElapsedRealtimeMillis: Long
): TrackingNotificationContent {
    val isWaiting = state is TrackingState.Idle || state.isWaitingForFirstFix()
    // Null only while Idle.
    val speed = state.shownSpeed().takeUnless { isWaiting } ?: ShownSpeed(SpeedKind.Current, 0f)
    val elapsedMillis = state.displayedElapsedMillis(nowElapsedRealtimeMillis)
    return TrackingNotificationContent(
        subText = subText(context, activityType, stateText(state, isWaiting)),
        distance = metricTexts.distance(state.sessionMetrics()?.distanceMeters ?: 0.0),
        elapsedMillis = elapsedMillis,
        time = metricTexts.elapsedTime(elapsedMillis),
        isTimeRunning = state is TrackingState.Tracking && !isWaiting,
        speedLabel = context.getString(
            when (speed.kind) {
                SpeedKind.Average -> R.string.tracking_notification_label_average_speed
                SpeedKind.Current -> R.string.tracking_notification_label_speed
            }
        ),
        speed = metricTexts.speed(speed.metersPerSecond),
        button = when (state) {
            is TrackingState.Tracking -> if (isWaiting) SessionButton.PauseDisabled else SessionButton.Pause
            is TrackingState.Paused -> SessionButton.Resume
            TrackingState.Idle, is TrackingState.Finished -> SessionButton.PauseDisabled
        }
    )
}

@StringRes
private fun stateText(state: TrackingState, isWaiting: Boolean): Int? = when {
    isWaiting -> R.string.tracking_notification_state_waiting
    state is TrackingState.Paused -> R.string.tracking_notification_state_paused
    else -> null
}

/** A session stored by an older version has no [activityType]. */
private fun subText(context: Context, activityType: ActivityType?, @StringRes stateText: Int?): String? {
    val activity = activityType?.let { context.getString(it.nameRes) }
    val state = stateText?.let(context::getString)
    return if (activity != null && state != null) {
        context.getString(R.string.tracking_notification_activity_and_state, activity, state)
    } else {
        activity ?: state
    }
}

@get:StringRes
private val ActivityType.nameRes: Int
    get() = when (this) {
        ActivityType.Running -> R.string.tracking_notification_activity_running
        ActivityType.Cycling -> R.string.tracking_notification_activity_cycling
        ActivityType.Walking -> R.string.tracking_notification_activity_walking
    }
