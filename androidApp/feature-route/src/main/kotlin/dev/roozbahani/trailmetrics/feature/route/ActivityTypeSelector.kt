package dev.roozbahani.trailmetrics.feature.route

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.DirectionsBike
import androidx.compose.material.icons.automirrored.filled.DirectionsRun
import androidx.compose.material.icons.automirrored.filled.DirectionsWalk
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.tooling.preview.Preview
import androidx.compose.ui.unit.dp
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailRadius
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailSpacing
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.core.ui.R as CoreR

/**
 * The type selector (`design/route/spec.md`, "Layout (both platforms)"; `design/route/index.html`, `.seg.tonal`): a
 * track in `surface-variant`, `radius-full`, 4 padding, with three segments 4 apart, each 52 tall with its icon above
 * its label in 12 at weight 500; the selected segment filled `primary` with `on-primary` content, the others on the
 * track in `on-surface`. Each segment is a radio button of the group. Not [enabled], the segments cannot be tapped and
 * keep their colors: the caller dims the selector as a whole (`design/route/spec.md#route.generating`).
 */
@Composable
fun ActivityTypeSelector(
    selected: ActivityType?,
    onSelected: (ActivityType) -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true
) {
    Row(
        modifier = modifier
            .fillMaxWidth()
            .testTag(ROUTE_TYPE_SELECTOR_TAG)
            .background(MaterialTheme.colorScheme.surfaceVariant, SegmentShape)
            .padding(TrailSpacing.space1)
            .selectableGroup(),
        horizontalArrangement = Arrangement.spacedBy(TrailSpacing.space1)
    ) {
        ActivityType.entries.forEach { activityType ->
            TypeSegment(
                type = activityType,
                isSelected = activityType == selected,
                enabled = enabled,
                onClick = { onSelected(activityType) },
                modifier = Modifier.weight(1f)
            )
        }
    }
}

@Composable
private fun TypeSegment(
    type: ActivityType,
    isSelected: Boolean,
    enabled: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    val colors = MaterialTheme.colorScheme
    val contentColor = if (isSelected) colors.onPrimary else colors.onSurface
    Column(
        modifier = modifier
            .heightIn(min = SEGMENT_HEIGHT)
            .clip(SegmentShape)
            .then(if (isSelected) Modifier.background(colors.primary) else Modifier)
            .selectable(selected = isSelected, enabled = enabled, role = Role.RadioButton, onClick = onClick)
            .padding(horizontal = TrailSpacing.space1, vertical = TrailSpacing.space1),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(SEGMENT_ICON_GAP, Alignment.CenterVertically)
    ) {
        Icon(
            imageVector = iconFor(type),
            contentDescription = null,
            tint = contentColor,
            modifier = Modifier
                .size(SEGMENT_ICON_SIZE)
                .testTag(ROUTE_TYPE_ICON_TAG)
        )
        Text(
            text = labelFor(type),
            style = MaterialTheme.typography.labelMedium,
            color = contentColor,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
    }
}

@Composable
private fun labelFor(type: ActivityType): String = when (type) {
    ActivityType.Running -> stringResource(CoreR.string.activity_type_running)
    ActivityType.Cycling -> stringResource(CoreR.string.activity_type_cycling)
    ActivityType.Walking -> stringResource(CoreR.string.activity_type_walking)
}

private fun iconFor(type: ActivityType): ImageVector = when (type) {
    ActivityType.Running -> Icons.AutoMirrored.Filled.DirectionsRun
    ActivityType.Cycling -> Icons.AutoMirrored.Filled.DirectionsBike
    ActivityType.Walking -> Icons.AutoMirrored.Filled.DirectionsWalk
}

private val SegmentShape = RoundedCornerShape(TrailRadius.radiusFull)

/** `.seg.tonal button`: 52 tall, the icon 22 and 2 above the label. */
private val SEGMENT_HEIGHT = 52.dp
private val SEGMENT_ICON_SIZE = 22.dp
private val SEGMENT_ICON_GAP = 2.dp

internal const val ROUTE_TYPE_SELECTOR_TAG = "route_type_selector"
internal const val ROUTE_TYPE_ICON_TAG = "route_type_icon"

// Detekt counts private @Preview functions as unused; they are only used by the IDE preview.
@Suppress("UnusedPrivateMember")
@Preview(showBackground = true)
@Composable
private fun ActivityTypeSelectorPreview() {
    TrailMetricsTheme {
        var selected by remember { mutableStateOf<ActivityType?>(null) }

        Box(modifier = Modifier.padding(16.dp)) {
            ActivityTypeSelector(
                selected = selected,
                onSelected = { selected = it }
            )
        }
    }
}
