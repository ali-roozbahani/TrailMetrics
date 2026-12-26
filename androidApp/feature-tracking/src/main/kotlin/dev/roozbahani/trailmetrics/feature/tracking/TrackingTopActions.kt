package dev.roozbahani.trailmetrics.feature.tracking

/** What the round buttons of [TrackingTopArea] do. */
internal class TrackingTopActions(
    val onBack: () -> Unit,
    /** Null while the map shows the picture's view. */
    val onSwitchMapView: (() -> Unit)?
)
