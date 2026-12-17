package dev.roozbahani.trailmetrics.feature.route

import androidx.annotation.StringRes
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailSpacing
import dev.roozbahani.trailmetrics.core.ui.format.rememberMetricTexts
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.route.estimatedMinutes

/**
 * What the routed panel shows of the route (`design/route/spec.md#route.routed`): its length and the minutes it takes
 * at the [activityType]'s default speed (D1).
 */
internal data class RouteEstimate(val distanceMeters: Double, val minutes: Int, val activityType: ActivityType)

/** The route's [RouteEstimate]; null without a route or without a type, which a generated route always has. */
internal val RouteState.routeEstimate: RouteEstimate?
    get() {
        val route = generatedRoute ?: return null
        val type = selectedActivityType ?: return null
        return RouteEstimate(route.distanceMeters, estimatedMinutes(route.distanceMeters, type), type)
    }

/**
 * `route.routed`: the route's distance (in the locale's unit) with the label "Distance" and the estimated time with
 * the label "Estimated time · <type>" ([estimate], none when it is null), then Reset and Start Tracking.
 */
@Composable
internal fun RoutedContent(
    estimate: RouteEstimate?,
    onResetClicked: () -> Unit,
    onStartTrackingClicked: () -> Unit
) {
    estimate?.let { RouteFigures(it) }
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(TrailSpacing.space2, Alignment.CenterHorizontally)
    ) {
        ResetButton(onClick = onResetClicked)
        Button(onClick = onStartTrackingClicked) {
            Text(stringResource(R.string.btn_start_tracking))
        }
    }
}

/** The two figures side by side, 32 apart (`design/route/index.html`, ".stat"). */
@Composable
private fun RouteFigures(estimate: RouteEstimate) {
    val metricTexts = rememberMetricTexts()
    val resources = LocalResources.current
    Row(horizontalArrangement = Arrangement.spacedBy(TrailSpacing.space6)) {
        RouteFigure(
            value = metricTexts.distance(estimate.distanceMeters),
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
