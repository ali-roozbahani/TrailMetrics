package dev.roozbahani.trailmetrics.feature.route

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailRadius
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailSpacing

/**
 * `route.placing`: the counter "<placed> of <required> points" with the hint to remove a point, the bar with one
 * segment per required point, [placed] of them filled, and Reset. It does not depend on the type (D8).
 */
@Composable
internal fun PlacingContent(placed: Int, required: Int, onResetClicked: () -> Unit) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(TrailSpacing.space2)
    ) {
        Text(
            text = pluralStringResource(R.plurals.route_points_of_required, placed, placed, required),
            style = MaterialTheme.typography.titleMedium,
            modifier = Modifier.alignByBaseline()
        )
        Text(
            text = stringResource(R.string.hint_tap_point_to_remove),
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            textAlign = TextAlign.End,
            modifier = Modifier
                .weight(1f)
                .alignByBaseline()
        )
    }
    PointsBar(placed = placed, required = required)
    ResetButton(onClick = onResetClicked, modifier = Modifier.fillMaxWidth())
}

/** The progress bar of `route.placing`; decorative, the counter above says the same (`aria-hidden` in the design). */
@Composable
private fun PointsBar(placed: Int, required: Int) {
    // design/route/index.html, ".bars": 4 high, 6 apart, radius-xs, primary when filled, outline-variant when not.
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(POINTS_BAR_GAP)
    ) {
        val filledColor = MaterialTheme.colorScheme.primary
        val emptyColor = MaterialTheme.colorScheme.outlineVariant
        repeat(required) { index ->
            val isFilled = index < placed
            Box(
                modifier = Modifier
                    .weight(1f)
                    .height(POINTS_BAR_HEIGHT)
                    .background(
                        color = if (isFilled) filledColor else emptyColor,
                        shape = RoundedCornerShape(TrailRadius.radiusXs)
                    )
                    .testTag(if (isFilled) ROUTE_POINTS_SEGMENT_FILLED_TAG else ROUTE_POINTS_SEGMENT_EMPTY_TAG)
            )
        }
    }
}

/** Reset, tonal (`secondary-container`, "Layout (both platforms)"): clears the points and the route, keeps the type. */
@Composable
internal fun ResetButton(onClick: () -> Unit, modifier: Modifier = Modifier) {
    FilledTonalButton(
        onClick = onClick,
        modifier = modifier,
        contentPadding = ButtonDefaults.ButtonWithIconContentPadding
    ) {
        Icon(imageVector = Icons.Filled.Refresh, contentDescription = null)
        Spacer(Modifier.width(TrailSpacing.space2))
        Text(stringResource(R.string.btn_reset_route))
    }
}

private val POINTS_BAR_HEIGHT = 4.dp
private val POINTS_BAR_GAP = 6.dp

internal const val ROUTE_POINTS_SEGMENT_FILLED_TAG = "route_points_segment_filled"
internal const val ROUTE_POINTS_SEGMENT_EMPTY_TAG = "route_points_segment_empty"
