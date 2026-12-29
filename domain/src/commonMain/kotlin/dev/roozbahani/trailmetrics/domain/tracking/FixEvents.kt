package dev.roozbahani.trailmetrics.domain.tracking

import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.model.TrackingEvent
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.util.SpeedCalculator

/**
 * What a session is told of each fix, position noise left out. [filter] is null when nothing is recorded. One per
 * observation of the location, as the [filter] is.
 */
internal class FixEvents(private val filter: PositionFilter?, private val speedCalculator: SpeedCalculator) {

    /** [event] for the session, and whether the fix [isUsable]: whether it says where the user is. */
    class FixEvent(val event: TrackingEvent, val isUsable: Boolean)

    /** [metrics] are the session's before this fix; null when it does not record. */
    fun eventFor(fix: LocationUpdate.Success, elapsedRealtimeMillis: Long, metrics: TrackingMetrics?): FixEvent {
        val use = if (metrics == null) FixUse.Step else filter?.use(fix, elapsedRealtimeMillis, metrics) ?: FixUse.Step
        if (use == FixUse.Unusable) {
            val shownSpeed = metrics?.currentSpeedMetersPerSecond
            return FixEvent(TrackingEvent.LocationNotRecorded(elapsedRealtimeMillis, shownSpeed), isUsable = false)
        }

        val speed = speedCalculator.calculate(
            coordinates = fix.coordinates,
            elapsedRealtimeMillis = elapsedRealtimeMillis,
            reportedSpeedMetersPerSecond = fix.speedMetersPerSecond,
            accuracyMeters = fix.accuracyMeters
        )
        val event = if (use == FixUse.Standing) {
            val reported = fix.speedMetersPerSecond
            val isStill = reported != null && reported < PositionFilter.STANDING_SPEED_METERS_PER_SECOND
            TrackingEvent.LocationNotRecorded(elapsedRealtimeMillis, if (isStill) 0f else speed)
        } else {
            TrackingEvent.LocationReceived(
                coordinates = fix.coordinates,
                elapsedRealtimeMillis = elapsedRealtimeMillis,
                speedMetersPerSecond = speed,
                beginsSegment = use == FixUse.NewSegment
            )
        }
        return FixEvent(event, isUsable = true)
    }
}
