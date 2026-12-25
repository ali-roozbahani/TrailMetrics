package dev.roozbahani.trailmetrics.domain.model

/** The recorded distance from which on a session that is not finished can be saved as an activity. */
const val MIN_SAVEABLE_DISTANCE_METERS = 200.0

/**
 * Whether the session can be saved as an activity: a Paused one from [MIN_SAVEABLE_DISTANCE_METERS] on, a Finished one
 * at any distance, because its planned route was completed. A Tracking session is paused first.
 */
fun TrackingState.canBeSaved(): Boolean = when (this) {
    is TrackingState.Paused -> metrics.distanceMeters >= MIN_SAVEABLE_DISTANCE_METERS
    is TrackingState.Finished -> true
    TrackingState.Idle, is TrackingState.Tracking -> false
}
