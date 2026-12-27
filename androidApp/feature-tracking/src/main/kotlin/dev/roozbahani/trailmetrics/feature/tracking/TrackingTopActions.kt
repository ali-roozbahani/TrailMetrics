package dev.roozbahani.trailmetrics.feature.tracking

internal class TrackingTopActions(
    val onBack: () -> Unit,
    /** Null while the map shows the picture's view. */
    val onSwitchMapView: (() -> Unit)?
)
