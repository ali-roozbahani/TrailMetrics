package dev.roozbahani.trailmetrics.feature.history

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailSpacing

/**
 * One value of an activity (`design/history/spec.md`, "Metric component"), the same on both screens: icon and label in
 * a row, the value under it in bold, both centred. [valueStyle] gives the value's size, which differs per screen.
 */
@Composable
internal fun ActivityMetric(
    icon: ImageVector,
    label: String,
    value: String,
    valueStyle: TextStyle,
    modifier: Modifier = Modifier
) {
    Column(
        modifier = modifier,
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(METRIC_VALUE_GAP)
    ) {
        Row(
            horizontalArrangement = Arrangement.spacedBy(TrailSpacing.space1),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Icon(
                imageVector = icon,
                contentDescription = null,
                modifier = Modifier.size(METRIC_ICON_SIZE),
                tint = MaterialTheme.colorScheme.onSurfaceVariant
            )
            Text(
                text = label,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
        }
        Text(text = value, style = valueStyle, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center)
    }
}

/**
 * [metrics] in equal columns, [maxColumns] of them, or as many fewer as it takes for each metric to stay whole on its
 * lines ("Large text": the values wrap, no label is cut). A last row that is not full is centred.
 */
@Composable
internal fun MetricGrid(
    maxColumns: Int,
    gap: Dp,
    modifier: Modifier = Modifier,
    metrics: @Composable () -> Unit
) {
    Layout(content = metrics, modifier = modifier.fillMaxWidth()) { measurables, constraints ->
        val width = constraints.maxWidth
        val gapPx = gap.roundToPx()
        fun columnWidth(columns: Int) = ((width - gapPx * (columns - 1)) / columns).coerceAtLeast(0)
        val widest = measurables.maxOfOrNull { it.maxIntrinsicWidth(Constraints.Infinity) } ?: 0
        val columns = (maxColumns downTo 2).firstOrNull { widest <= columnWidth(it) } ?: 1
        val cellWidth = columnWidth(columns)
        val rows = measurables.map { it.measure(Constraints.fixedWidth(cellWidth)) }.chunked(columns)
        val height = rows.sumOf { row -> row.maxOf { it.height } } + gapPx * (rows.size - 1).coerceAtLeast(0)
        layout(width, height) {
            var y = 0
            rows.forEach { row ->
                var x = (width - row.size * cellWidth - gapPx * (row.size - 1)) / 2
                row.forEach { cell ->
                    cell.placeRelative(x, y)
                    x += cellWidth + gapPx
                }
                y += row.maxOf { it.height } + gapPx
            }
        }
    }
}

private val METRIC_ICON_SIZE = 14.dp
private val METRIC_VALUE_GAP = 2.dp
