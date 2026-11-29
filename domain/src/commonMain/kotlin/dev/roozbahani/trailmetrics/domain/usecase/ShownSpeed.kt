package dev.roozbahani.trailmetrics.domain.usecase

import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState

/** Which speed the tracking screen shows: the last fix's while the session records, its average once it does not. */
enum class SpeedKind { Current, Average }

/** The speed the tracking screen shows for a session: its [kind], and its value, which is null when unknown. */
data class ShownSpeed(val kind: SpeedKind, val metersPerSecond: Float?)

/**
 * The speed both apps show for this state (owner decision of 2026-11-28); null while Idle. While Tracking it is the
 * speed of the last fix (null before the first fix, and after a Resume until its first fix). While Paused and
 * Finished nothing is recorded, so the state holds no current speed ([TrackingState.Paused] and
 * [TrackingState.Finished] are made without one, #404 and #411): the session's average is shown instead, the
 * recorded distance over the recorded time, derived here and never stored. It is null while there is no distance
 * or no time yet.
 */
fun TrackingState.shownSpeed(): ShownSpeed? = when (this) {
    TrackingState.Idle -> null
    is TrackingState.Tracking -> ShownSpeed(SpeedKind.Current, metrics.currentSpeedMetersPerSecond)
    is TrackingState.Paused -> ShownSpeed(SpeedKind.Average, metrics.recordedAverageSpeed())
    is TrackingState.Finished -> ShownSpeed(SpeedKind.Average, metrics.recordedAverageSpeed())
}

private fun TrackingMetrics.recordedAverageSpeed(): Float? =
    if (distanceMeters > 0.0) averageSpeedMetersPerSecond else null
