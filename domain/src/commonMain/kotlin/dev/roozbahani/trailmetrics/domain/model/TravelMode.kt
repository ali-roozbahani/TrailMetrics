package dev.roozbahani.trailmetrics.domain.model

/** How the directions service routes between the points: on foot or by bicycle. */
enum class TravelMode {
    Walking, Bicycling
}

/** Running and walking are routed on foot, cycling by bicycle (roadmap step P2). */
val ActivityType.travelMode: TravelMode
    get() = when (this) {
        ActivityType.Running, ActivityType.Walking -> TravelMode.Walking
        ActivityType.Cycling -> TravelMode.Bicycling
    }
