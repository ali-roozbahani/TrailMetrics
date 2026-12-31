package dev.roozbahani.trailmetrics.feature.history

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.LocalFireDepartment
import androidx.compose.material.icons.rounded.Map
import androidx.compose.material.icons.rounded.Route
import androidx.compose.material.icons.rounded.Timer
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.ScaleFactor
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailElevation
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailRadius
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailSpacing
import dev.roozbahani.trailmetrics.core.ui.format.MetricTexts
import dev.roozbahani.trailmetrics.domain.model.ActivitySummary
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** The formatters of the History list: one pair per screen, not one per card. */
internal class ActivityTexts(val dates: ActivityDateTexts, val metrics: MetricTexts)

/**
 * One activity of the History list (`design/history/spec.md`, "History card"): its map image, or a map icon without
 * one, under the type, the date and the three values. It is 200 dp tall and grows with large text. [onDeleteRequested]
 * is the screen reader's way to the action a swipe shows.
 */
@Composable
internal fun ActivityCard(
    activity: ActivitySummary,
    texts: ActivityTexts,
    onClick: () -> Unit,
    onDeleteRequested: () -> Unit,
    modifier: Modifier = Modifier
) {
    val deleteLabel = stringResource(R.string.action_delete)
    val startedAt = remember(activity.startedAtEpochMillis, texts) {
        texts.dates.dayAndTime(activity.startedAtEpochMillis)
    }
    Surface(
        onClick = onClick,
        modifier = modifier
            .fillMaxWidth()
            .semantics {
                customActions = listOf(
                    CustomAccessibilityAction(deleteLabel) {
                        onDeleteRequested()
                        true
                    }
                )
            },
        shape = ActivityCardShape,
        color = MaterialTheme.colorScheme.surfaceContainerHighest,
        contentColor = MaterialTheme.colorScheme.onSurface,
        shadowElevation = TrailElevation.elevation1
    ) {
        Box {
            ActivityImage(path = activity.snapshotFilePath)
            Column(
                modifier = Modifier.fillMaxWidth().heightIn(min = CARD_MIN_HEIGHT),
                verticalArrangement = Arrangement.SpaceBetween
            ) {
                ChipAndDateRow(
                    chip = {
                        ActivityTypeChip(
                            type = activity.activityType,
                            containerColor = MaterialTheme.colorScheme.surface,
                            contentColor = MaterialTheme.colorScheme.onSurface,
                            iconColor = MaterialTheme.colorScheme.primary,
                            textStyle = MaterialTheme.typography.labelLarge
                        )
                    },
                    date = {
                        Text(
                            text = startedAt,
                            modifier = Modifier
                                .background(color = MaterialTheme.colorScheme.surface, shape = PillShape)
                                .padding(horizontal = TrailSpacing.space3, vertical = TrailSpacing.space1),
                            style = MaterialTheme.typography.labelLarge
                        )
                    },
                    modifier = Modifier.padding(TrailSpacing.space2)
                )
                ActivityValues(activity = activity, metricTexts = texts.metrics)
            }
        }
    }
}

@Composable
private fun BoxScope.ActivityImage(path: String?) {
    var isUnreadable by remember(path) { mutableStateOf(false) }
    if (path.isNullOrBlank() || isUnreadable) {
        Icon(
            imageVector = Icons.Rounded.Map,
            contentDescription = null,
            modifier = Modifier
                .align(Alignment.TopCenter)
                .padding(top = NO_IMAGE_ICON_TOP)
                .size(NO_IMAGE_ICON_SIZE)
                .testTag(NO_IMAGE_ICON_TAG),
            tint = MaterialTheme.colorScheme.onSurfaceVariant
        )
    } else {
        AsyncImage(
            model = path,
            contentDescription = null,
            modifier = Modifier.matchParentSize(),
            onError = { isUnreadable = true },
            alignment = CardImageAlignment,
            contentScale = CardImageScale
        )
    }
}

/** The three values over the image, on a gradient that keeps them readable. */
@Composable
private fun ActivityValues(activity: ActivitySummary, metricTexts: MetricTexts) {
    val overlay = MaterialTheme.colorScheme.surfaceContainerHighest
    val valueStyle = MaterialTheme.typography.titleLarge.copy(fontSize = VALUE_SIZE, lineHeight = VALUE_LINE_HEIGHT)
    MetricGrid(
        maxColumns = 3,
        gap = TrailSpacing.space2,
        modifier = Modifier
            .drawBehind { drawRect(overlayBrush(overlay, size, textTop = OVERLAY_TEXT_TOP.toPx())) }
            .padding(
                start = TrailSpacing.space2,
                top = OVERLAY_TEXT_TOP,
                end = TrailSpacing.space2,
                bottom = OVERLAY_BOTTOM
            )
    ) {
        ActivityMetric(
            icon = Icons.Rounded.Route,
            label = stringResource(CoreStrings.label_distance),
            value = metricTexts.distance(activity.distanceMeters),
            valueStyle = valueStyle
        )
        ActivityMetric(
            icon = Icons.Rounded.Timer,
            label = stringResource(CoreStrings.label_duration),
            value = metricTexts.elapsedTime(activity.durationMillis),
            valueStyle = valueStyle
        )
        ActivityMetric(
            icon = Icons.Rounded.LocalFireDepartment,
            label = stringResource(CoreStrings.label_calories),
            value = metricTexts.calories(activity.calories),
            valueStyle = valueStyle
        )
    }
}

/**
 * [color] from transparent to 90 % at 32 % of the height, and solid at the bottom. On an overlay that large text makes
 * tall, the 90 % is reached at [textTop] already, because the text starts there.
 */
private fun overlayBrush(color: Color, size: Size, textTop: Float): Brush {
    val nearlySolidAt = if (size.height > 0f) min(OVERLAY_NEARLY_SOLID_AT, textTop / size.height) else 0f
    return Brush.verticalGradient(
        0f to color.copy(alpha = 0f),
        nearlySolidAt to color.copy(alpha = OVERLAY_NEARLY_SOLID_ALPHA),
        1f to color
    )
}

/**
 * Fills the card, and makes the image tall enough that its centre can sit at [IMAGE_CENTER] of the card's height with
 * no gap below it: the part under the centre has to reach the card's bottom.
 */
internal object CardImageScale : ContentScale {
    override fun computeScaleFactor(srcSize: Size, dstSize: Size): ScaleFactor {
        val heightToFill = 2 * (1 - IMAGE_CENTER) * dstSize.height
        val scale = max(dstSize.width / srcSize.width, heightToFill / srcSize.height)
        return ScaleFactor(scale, scale)
    }
}

/** The image's centre at [IMAGE_CENTER] of the card's height, moved if the image would leave a gap. */
internal val CardImageAlignment = Alignment { size, space, _ ->
    val top = (IMAGE_CENTER * space.height - size.height / 2f).roundToInt()
    IntOffset(
        x = (space.width - size.width) / 2,
        y = top.coerceIn(minOf(space.height - size.height, 0), 0)
    )
}

internal val ActivityCardShape = RoundedCornerShape(TrailRadius.radiusLg)

/** Where the image's centre sits in the card: the route stays visible above the values. */
private const val IMAGE_CENTER = 0.38f

private const val OVERLAY_NEARLY_SOLID_AT = 0.32f
/** Where the text starts; `ActivityCardContrastTest` holds it to a readable contrast. */
internal const val OVERLAY_NEARLY_SOLID_ALPHA = 0.9f
private val OVERLAY_TEXT_TOP = TrailSpacing.space6
private val OVERLAY_BOTTOM = 10.dp
private val CARD_MIN_HEIGHT = 200.dp
private val NO_IMAGE_ICON_SIZE = 32.dp
private val NO_IMAGE_ICON_TOP = 34.dp

// The type scale has no 18 sp style.
private val VALUE_SIZE = 18.sp
private val VALUE_LINE_HEIGHT = 24.sp

internal const val NO_IMAGE_ICON_TAG = "activity_card_no_image"
