package dev.roozbahani.trailmetrics.domain.model

sealed interface TrackingEvent {
    data class Start(val startPoint: Coordinates, val elapsedRealtimeMillis: Long) : TrackingEvent
    data class Pause(val elapsedRealtimeMillis: Long) : TrackingEvent
    data class Resume(val elapsedRealtimeMillis: Long) : TrackingEvent
    data class Stop(val elapsedRealtimeMillis: Long) : TrackingEvent
    data class LocationReceived(
        val coordinates: Coordinates,
        val elapsedRealtimeMillis: Long,
        val speedMetersPerSecond: Float?,
        /** The way from the last point was not travelled while recording: it is neither counted nor drawn. */
        val beginsSegment: Boolean = false
    ) : TrackingEvent

    /** A fix that adds no point: the session goes on, only its time and its speed change. */
    data class LocationNotRecorded(
        val elapsedRealtimeMillis: Long,
        val speedMetersPerSecond: Float?
    ) : TrackingEvent
}
