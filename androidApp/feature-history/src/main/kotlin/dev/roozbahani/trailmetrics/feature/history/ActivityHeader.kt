package dev.roozbahani.trailmetrics.feature.history

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.DirectionsBike
import androidx.compose.material.icons.automirrored.rounded.DirectionsRun
import androidx.compose.material.icons.automirrored.rounded.DirectionsWalk
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.dp
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailRadius
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailSpacing
import dev.roozbahani.trailmetrics.domain.model.ActivityType

/** The type of an activity, icon and name, on a pill (`design/history/index.html`, `.chip`), colored per screen. */
@Composable
internal fun ActivityTypeChip(
    type: ActivityType,
    containerColor: Color,
    contentColor: Color,
    iconColor: Color,
    textStyle: TextStyle,
    modifier: Modifier = Modifier
) {
    Row(
        modifier = modifier
            .background(color = containerColor, shape = PillShape)
            .padding(
                start = TrailSpacing.space2,
                top = TrailSpacing.space1,
                end = TrailSpacing.space3,
                bottom = TrailSpacing.space1
            ),
        horizontalArrangement = Arrangement.spacedBy(TrailSpacing.space1),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(
            imageVector = type.icon,
            contentDescription = null,
            modifier = Modifier.size(CHIP_ICON_SIZE),
            tint = iconColor
        )
        Text(text = type.label(), style = textStyle, color = contentColor)
    }
}

/**
 * The type [chip] at the start and the [date] at the end of one row; when the two do not fit next to each other, the
 * date moves under the chip ("Large text"). Each slot emits one element.
 */
@Composable
internal fun ChipAndDateRow(
    chip: @Composable () -> Unit,
    date: @Composable () -> Unit,
    modifier: Modifier = Modifier
) {
    Layout(
        content = {
            chip()
            date()
        },
        modifier = modifier.fillMaxWidth()
    ) { (chipMeasurable, dateMeasurable), constraints ->
        val width = constraints.maxWidth
        val gap = TrailSpacing.space2.roundToPx()
        val loose = constraints.copy(minWidth = 0, minHeight = 0)
        val chipPlaceable = chipMeasurable.measure(loose)
        val datePlaceable = dateMeasurable.measure(loose)
        if (chipPlaceable.width + gap + datePlaceable.width <= width) {
            val height = maxOf(chipPlaceable.height, datePlaceable.height)
            layout(width, height) {
                chipPlaceable.placeRelative(0, (height - chipPlaceable.height) / 2)
                datePlaceable.placeRelative(width - datePlaceable.width, (height - datePlaceable.height) / 2)
            }
        } else {
            layout(width, chipPlaceable.height + gap + datePlaceable.height) {
                chipPlaceable.placeRelative(0, 0)
                datePlaceable.placeRelative(0, chipPlaceable.height + gap)
            }
        }
    }
}

private val ActivityType.icon: ImageVector
    get() = when (this) {
        ActivityType.Running -> Icons.AutoMirrored.Rounded.DirectionsRun
        ActivityType.Cycling -> Icons.AutoMirrored.Rounded.DirectionsBike
        ActivityType.Walking -> Icons.AutoMirrored.Rounded.DirectionsWalk
    }

@Composable
private fun ActivityType.label(): String = when (this) {
    ActivityType.Running -> stringResource(CoreStrings.activity_type_running)
    ActivityType.Cycling -> stringResource(CoreStrings.activity_type_cycling)
    ActivityType.Walking -> stringResource(CoreStrings.activity_type_walking)
}

/** Fully round at the default text size; radius-full would cut into the text of a pill that large text makes tall. */
internal val PillShape = RoundedCornerShape(TrailRadius.radiusXl)

private val CHIP_ICON_SIZE = 16.dp
