package dev.roozbahani.trailmetrics.data.tracking

import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.model.isWaitingForFirstFix
import kotlin.reflect.KClass

/**
 * How long a new state waits before it is posted.
 *
 * The system builds the custom views of every post anew and swaps them in some 300 ms later, even when nothing in them
 * changed, and a button pressed during the swap loses its tap. The app cannot see the press, so it can only post less
 * often: new metrics alone wait until the last post is [METRICS_INTERVAL_MILLIS] old. What changes the buttons or the
 * header never waits.
 *
 * All times are of `SystemClock.elapsedRealtime()`.
 */
internal class TrackingNotificationPace {

    private data class Form(
        val state: KClass<out TrackingState>,
        val isWaitingForFirstFix: Boolean,
        val activityType: ActivityType?
    )

    private var postedForm: Form? = null
    private var postedAtMillis = 0L

    fun waitMillis(state: TrackingState, activityType: ActivityType?, nowMillis: Long): Long =
        if (formOf(state, activityType) != postedForm) {
            0L
        } else {
            (postedAtMillis + METRICS_INTERVAL_MILLIS - nowMillis).coerceAtLeast(0L)
        }

    fun onPosted(state: TrackingState, activityType: ActivityType?, nowMillis: Long) {
        postedForm = formOf(state, activityType)
        postedAtMillis = nowMillis
    }

    private fun formOf(state: TrackingState, activityType: ActivityType?) =
        Form(state::class, state.isWaitingForFirstFix(), activityType)

    companion object {
        const val METRICS_INTERVAL_MILLIS = 10_000L
    }
}
