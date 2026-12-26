package dev.roozbahani.trailmetrics.feature.tracking

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.LocalFireDepartment
import androidx.compose.material.icons.rounded.Route
import androidx.compose.material.icons.rounded.Schedule
import androidx.compose.material.icons.rounded.Speed
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.Constraints
import dev.roozbahani.trailmetrics.core.designsystem.component.MetricCell
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailElevation
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailRadius
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailSpacing
import dev.roozbahani.trailmetrics.core.ui.format.MetricTexts
import dev.roozbahani.trailmetrics.core.ui.format.rememberMetricTexts
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.usecase.ShownSpeed
import dev.roozbahani.trailmetrics.domain.usecase.SpeedKind

/** The metrics card of `design/tracking/spec.md`, "Layout": one row of four cells, two rows of two at large text. */
@Composable
fun MetricsDisplay(
    metrics: TrackingMetrics,
    /** Read in the time cell only (a deferred read): a tick makes no new screen state and recomposes that cell. */
    elapsedMillis: () -> Long,
    /** `domain`'s choice of speed: the last fix's while Tracking, the session's average while Paused and Finished. */
    speed: ShownSpeed?,
    calories: Double?,
    modifier: Modifier = Modifier,
    /** For what is inside the card, as a scroll. */
    contentModifier: Modifier = Modifier
) {
    val metricTexts = rememberMetricTexts()
    Surface(
        modifier = modifier
            .fillMaxWidth()
            .testTag(METRICS_CARD_TAG),
        shape = RoundedCornerShape(TrailRadius.radiusLg),
        color = MaterialTheme.colorScheme.surfaceContainer,
        shadowElevation = TrailElevation.elevation2
    ) {
        MetricCells(
            modifier = contentModifier.padding(horizontal = TrailSpacing.space1, vertical = TrailSpacing.space2)
        ) {
            MetricCell(
                label = stringResource(CoreStrings.label_distance),
                value = metricTexts.distance(metrics.distanceMeters),
                icon = Icons.Rounded.Route
            )
            TimeCell(metricTexts = metricTexts, elapsedMillis = elapsedMillis)
            MetricCell(
                label = stringResource(
                    when (speed?.kind) {
                        SpeedKind.Average -> CoreStrings.label_average_speed
                        SpeedKind.Current, null -> CoreStrings.label_speed
                    }
                ),
                value = metricTexts.speed(speed?.metersPerSecond),
                icon = Icons.Rounded.Speed
            )
            MetricCell(
                label = stringResource(CoreStrings.label_calories),
                value = metricTexts.calories(calories),
                icon = Icons.Rounded.LocalFireDepartment
            )
        }
    }
}

@Composable
private fun TimeCell(metricTexts: MetricTexts, elapsedMillis: () -> Long) {
    MetricCell(
        label = stringResource(CoreStrings.label_time),
        value = metricTexts.elapsedTime(elapsedMillis()),
        icon = Icons.Rounded.Schedule
    )
}

/** The cells in one row while they fit on one line each, else in rows of two ("Edge cases", large text). */
@Composable
private fun MetricCells(modifier: Modifier = Modifier, cells: @Composable () -> Unit) {
    Layout(content = cells, modifier = modifier) { measurables, constraints ->
        val width = constraints.maxWidth
        val rowGap = TrailSpacing.space2.roundToPx()
        val idealWidths = measurables.map { it.maxIntrinsicWidth(Constraints.Infinity) }
        val columns = metricColumnWidths(width, idealWidths)
        val rows = measurables
            .mapIndexed { index, cell -> cell.measure(Constraints.fixedWidth(columns[index % columns.size])) }
            .chunked(columns.size)
        val rowHeights = rows.map { row -> row.maxOf { it.height } }

        layout(width, rowHeights.sum() + rowGap * (rows.size - 1)) {
            var y = 0
            rows.forEachIndexed { rowIndex, row ->
                var x = 0
                row.forEachIndexed { column, cell ->
                    cell.placeRelative(x, y)
                    x += columns[column]
                }
                y += rowHeights[rowIndex] + rowGap
            }
        }
    }
}

/**
 * The widths of the card's columns, [total] together. One per cell while all [idealWidths] fit: equal ones, but a cell
 * that needs more than its share gets what it needs and the others share the rest. Else two equal columns.
 */
internal fun metricColumnWidths(total: Int, idealWidths: List<Int>): List<Int> {
    if (idealWidths.sum() > total) return List(COLUMNS_AT_LARGE_TEXT) { total / COLUMNS_AT_LARGE_TEXT }
    // Widest first: once a cell fits its share of what is left, so do all after it.
    val widths = idealWidths.toMutableList()
    var rest = total
    idealWidths.indices.sortedByDescending { idealWidths[it] }.forEachIndexed { taken, index ->
        widths[index] = maxOf(idealWidths[index], rest / (idealWidths.size - taken))
        rest -= widths[index]
    }
    return widths
}

private const val COLUMNS_AT_LARGE_TEXT = 2

internal const val METRICS_CARD_TAG = "tracking_metrics_card"
