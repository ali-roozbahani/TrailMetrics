package dev.roozbahani.trailmetrics.core.designsystem.component

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.sp
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailSpacing

/** One metric of a card (`design/tracking/spec.md`, "Layout"): the value, and under it the icon and the label. */
@Composable
fun MetricCell(
    label: String,
    value: String,
    icon: ImageVector,
    modifier: Modifier = Modifier
) {
    Column(
        // One stop for a screen reader: a value alone does not say what it measures.
        modifier = modifier
            .semantics(mergeDescendants = true) {}
            .padding(horizontal = TrailSpacing.space1),
        horizontalAlignment = Alignment.CenterHorizontally
    ) {
        Text(
            text = value,
            style = MaterialTheme.typography.titleMedium.copy(
                fontSize = VALUE_SIZE,
                // Digits of one width, so the time does not move at each tick.
                fontFeatureSettings = "tnum"
            ),
            textAlign = TextAlign.Center
        )
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(TrailSpacing.space1)
        ) {
            Icon(
                imageVector = icon,
                contentDescription = null,
                // In sp: the icon grows with the label next to it.
                modifier = Modifier.size(with(LocalDensity.current) { ICON_SIZE.toDp() }),
                tint = MaterialTheme.colorScheme.onSurfaceVariant
            )
            Text(
                text = label,
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                textAlign = TextAlign.Center
            )
        }
    }
}

private val VALUE_SIZE = 18.sp
private val ICON_SIZE = 12.sp
