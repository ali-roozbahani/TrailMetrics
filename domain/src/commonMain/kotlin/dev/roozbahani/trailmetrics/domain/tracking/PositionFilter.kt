package dev.roozbahani.trailmetrics.domain.tracking

import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.hasFix
import dev.roozbahani.trailmetrics.domain.util.distanceTo

/** What a session makes of one fix (design/tracking/spec.md, "Recorded positions"). */
internal enum class FixUse {
    /** A step from the last recorded position. */
    Step,

    /** Recorded, but no step: the distance to the position before it was not travelled while recording. */
    NewSegment,

    /** The user is still at the last recorded position; the fix differs from it by noise. */
    Standing,

    /** Says nothing about where the user is. */
    Unusable
}

/**
 * Tells position noise from movement: a fix with poor accuracy, an impossible jump and the jitter of a standing user
 * are not recorded. A fix without an accuracy cannot be judged and is taken as it is; both platforms give one.
 *
 * [activityType] is null when it is not known, and then the fastest type's limit holds.
 *
 * Stateful and not thread-safe: one per observation of the location, used from its coroutine only.
 */
internal class PositionFilter(activityType: ActivityType?, startedAtElapsedRealtimeMillis: Long) {

    /** The last time the fixes confirmed where the user is: a jump is judged by the time since then. */
    private var confirmedAtMillis = startedAtElapsedRealtimeMillis

    private val maxSpeedMetersPerSecond = when (activityType) {
        ActivityType.Walking -> 8.0
        ActivityType.Running -> 12.0
        ActivityType.Cycling, null -> 30.0
    }

    fun use(fix: LocationUpdate.Success, elapsedRealtimeMillis: Long, metrics: TrackingMetrics): FixUse {
        val use = judge(fix, elapsedRealtimeMillis, metrics)
        if (use != FixUse.Unusable) confirmedAtMillis = elapsedRealtimeMillis
        return use
    }

    private fun judge(fix: LocationUpdate.Success, elapsedRealtimeMillis: Long, metrics: TrackingMetrics): FixUse {
        val last = metrics.path.lastOrNull()
        val accuracy = fix.accuracyMeters
        if (accuracy != null && accuracy > MAX_ACCURACY_METERS) return FixUse.Unusable
        if (metrics.awaitingFirstFixAfterResume || last == null) return FixUse.NewSegment
        if (accuracy == null) return FixUse.Step

        val moved = last.distanceTo(fix.coordinates)
        val seconds = (elapsedRealtimeMillis - confirmedAtMillis).coerceAtLeast(0L) / 1000.0
        val isJump = moved > accuracy + maxSpeedMetersPerSecond * seconds
        val isNoise = moved < fix.leastMovement(accuracy)
        return when {
            // Where the session was started is no fix: the first one is always recorded, wherever it is.
            !metrics.hasFix() -> if (isJump || isNoise) FixUse.NewSegment else FixUse.Step
            isJump -> FixUse.Unusable
            isNoise -> FixUse.Standing
            else -> FixUse.Step
        }
    }

    /** The distance from the last recorded position that noise does not explain. */
    private fun LocationUpdate.Success.leastMovement(accuracy: Float): Double {
        val speed = speedMetersPerSecond
        return when {
            speed == null -> maxOf(MIN_STEP_METERS, accuracy.toDouble())
            speed < STANDING_SPEED_METERS_PER_SECOND -> maxOf(MIN_STEP_WHILE_STANDING_METERS, accuracy * 1.5)
            else -> maxOf(MIN_STEP_METERS, accuracy / 2.0)
        }
    }

    internal companion object {
        const val MAX_ACCURACY_METERS = 30f

        /** Slower than anyone walks: the speed comes from the satellites' signals, not from two noisy positions. */
        const val STANDING_SPEED_METERS_PER_SECOND = 0.5f
        private const val MIN_STEP_METERS = 4.0
        private const val MIN_STEP_WHILE_STANDING_METERS = 10.0
    }
}
