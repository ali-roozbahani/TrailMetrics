package dev.roozbahani.trailmetrics.feature.history

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.LocalFireDepartment
import androidx.compose.material.icons.rounded.Route
import androidx.compose.material.icons.rounded.Speed
import androidx.compose.material.icons.rounded.Timer
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailElevation
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailRadius
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailSpacing
import dev.roozbahani.trailmetrics.core.ui.format.rememberMetricTexts
import dev.roozbahani.trailmetrics.domain.model.ActivityRecord
import java.util.TimeZone

/** The panel over the map (`design/history/spec.md`, "Detail panel"). It scrolls where [modifier] caps its height. */
@Composable
internal fun DetailsPanel(activity: ActivityRecord, onRepeatRouteClicked: () -> Unit, modifier: Modifier = Modifier) {
    val dateTexts = rememberActivityDateTexts(TimeZone.getDefault())
    val startedAt = remember(activity.startedAtEpochMillis, dateTexts) {
        dateTexts.dayWithYearAndTime(activity.startedAtEpochMillis)
    }
    Surface(
        modifier = modifier
            .fillMaxWidth()
            .testTag(DETAILS_PANEL_TAG),
        shape = RoundedCornerShape(TrailRadius.radiusXl),
        color = MaterialTheme.colorScheme.surfaceContainer,
        contentColor = MaterialTheme.colorScheme.onSurface,
        shadowElevation = TrailElevation.elevation2
    ) {
        Column(
            modifier = Modifier
                .verticalScroll(rememberScrollState())
                .padding(TrailSpacing.space4),
            verticalArrangement = Arrangement.spacedBy(TrailSpacing.space4)
        ) {
            ChipAndDateRow(
                chip = {
                    ActivityTypeChip(
                        type = activity.activityType,
                        containerColor = MaterialTheme.colorScheme.secondaryContainer,
                        contentColor = MaterialTheme.colorScheme.onSecondaryContainer,
                        iconColor = MaterialTheme.colorScheme.onSecondaryContainer,
                        textStyle = MaterialTheme.typography.labelMedium
                    )
                },
                date = { Text(text = startedAt, style = MaterialTheme.typography.titleMedium) }
            )
            DetailsValues(activity = activity)
            if (activity.plannedRoutePoints.isNotEmpty()) RouteLegend()
            Button(
                onClick = onRepeatRouteClicked,
                enabled = activity.canBeRepeated,
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = TrailSpacing.touchAndroid),
                shape = RoundedCornerShape(TrailRadius.radiusFull)
            ) {
                Text(text = stringResource(R.string.btn_repeat_route), style = MaterialTheme.typography.titleMedium)
            }
        }
    }
}

@Composable
private fun DetailsValues(activity: ActivityRecord) {
    val metricTexts = rememberMetricTexts()
    val valueStyle = MaterialTheme.typography.headlineSmall
    // A screen reader reads a label with its value; on a History card the whole card is one element.
    val readAsOne = Modifier.semantics(mergeDescendants = true) {}
    MetricGrid(maxColumns = 2, gap = TrailSpacing.space4) {
        ActivityMetric(
            icon = Icons.Rounded.Route,
            label = stringResource(CoreStrings.label_distance),
            value = metricTexts.distance(activity.distanceMeters),
            valueStyle = valueStyle,
            modifier = readAsOne
        )
        ActivityMetric(
            icon = Icons.Rounded.Timer,
            label = stringResource(CoreStrings.label_duration),
            value = metricTexts.elapsedTime(activity.durationMillis),
            valueStyle = valueStyle,
            modifier = readAsOne
        )
        ActivityMetric(
            icon = Icons.Rounded.Speed,
            label = stringResource(CoreStrings.label_average_speed),
            value = metricTexts.speed(activity.averageSpeedMetersPerSecond),
            valueStyle = valueStyle,
            modifier = readAsOne
        )
        ActivityMetric(
            icon = Icons.Rounded.LocalFireDepartment,
            label = stringResource(CoreStrings.label_calories),
            value = metricTexts.calories(activity.calories),
            valueStyle = valueStyle,
            modifier = readAsOne
        )
    }
}

/** Which line on the map is which; shown only when there are two. */
@Composable
private fun RouteLegend() {
    FlowRow(
        horizontalArrangement = Arrangement.spacedBy(TrailSpacing.space4),
        verticalArrangement = Arrangement.spacedBy(TrailSpacing.space1)
    ) {
        LegendEntry(color = MaterialTheme.colorScheme.primary, text = stringResource(R.string.legend_recorded_path))
        LegendEntry(color = plannedRouteColor(), text = stringResource(R.string.legend_planned_route))
    }
}

@Composable
private fun LegendEntry(color: Color, text: String) {
    Row(
        horizontalArrangement = Arrangement.spacedBy(LEGEND_GAP),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(
            modifier = Modifier
                .size(width = LEGEND_LINE_WIDTH, height = LEGEND_LINE_HEIGHT)
                .background(color = color, shape = RoundedCornerShape(TrailRadius.radiusFull))
        )
        Text(
            text = text,
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
    }
}

private val LEGEND_LINE_WIDTH = 20.dp
private val LEGEND_LINE_HEIGHT = 4.dp
private val LEGEND_GAP = 6.dp

internal const val DETAILS_PANEL_TAG = "details_panel"
