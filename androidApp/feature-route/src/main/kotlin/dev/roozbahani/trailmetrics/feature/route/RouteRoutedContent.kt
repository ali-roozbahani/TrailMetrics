package dev.roozbahani.trailmetrics.feature.route

import androidx.annotation.StringRes
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailSpacing
import dev.roozbahani.trailmetrics.domain.model.ActivityType

/**
 * `route.routed`: the route's distance (one decimal in the locale's unit, D15) with the label "Distance" and the
 * estimated time with the label "Estimated time · <type>" ([estimate], none when it is null), then Reset and Start with
 * the play icon (D17). A repeated route can have a [notice] between them that says why Start is disabled.
 */
@Composable
internal fun RoutedContent(
    estimate: RouteEstimate?,
    notice: RepeatNotice?,
    isStartEnabled: Boolean,
    onResetClicked: () -> Unit,
    onStartTrackingClicked: () -> Unit
) {
    estimate?.let { RouteFigures(it) }
    when (notice) {
        RepeatNotice.TooFar -> TooFarWarning()
        RepeatNotice.Locating -> PanelHint(text = stringResource(R.string.status_repeat_locating))
        null -> Unit
    }
    // design/route/index.html: Reset takes one part of the row, Start two.
    RouteButtonRow(
        reset = { ResetButton(onClick = onResetClicked) },
        primary = { RouteStartButton(onClick = onStartTrackingClicked, enabled = isStartEnabled) }
    )
}

/** The two figures side by side, 32 apart (`design/route/index.html`, ".stat"). */
@Composable
private fun RouteFigures(estimate: RouteEstimate) {
    val distanceText = rememberRouteDistanceText()
    val resources = LocalResources.current
    Row(horizontalArrangement = Arrangement.spacedBy(TrailSpacing.space6)) {
        RouteFigure(
            value = distanceText.text(estimate.distanceMeters),
            label = stringResource(R.string.label_route_distance)
        )
        RouteFigure(
            value = estimatedTimeText(estimate.minutes, resources),
            label = stringResource(estimate.activityType.estimatedTimeLabelRes)
        )
    }
}

/** A figure in 28 at weight 500 over its label in 12, `on-surface-variant` (`design/route/index.html`, ".stat"). */
@Composable
private fun RouteFigure(value: String, label: String) {
    Column {
        Text(
            text = value,
            style = MaterialTheme.typography.headlineMedium,
            fontWeight = FontWeight.Medium
        )
        Text(
            text = label,
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
    }
}

@get:StringRes
private val ActivityType.estimatedTimeLabelRes: Int
    get() = when (this) {
        ActivityType.Running -> R.string.label_estimated_time_running
        ActivityType.Cycling -> R.string.label_estimated_time_cycling
        ActivityType.Walking -> R.string.label_estimated_time_walking
    }
