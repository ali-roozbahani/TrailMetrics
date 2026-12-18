package dev.roozbahani.trailmetrics.feature.route

import androidx.annotation.StringRes
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Replay
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailRadius
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailSpacing

/*
 * The panel's buttons (`design/route/spec.md`, "Layout (both platforms)"; `design/route/index.html`, ".btn"):
 * `radius-full`, 48 dp tall (taller only when large text needs it), the label in 16 at weight 500. Primary
 * buttons (`primary`) carry the main action, Reset is tonal (`secondary-container`). Start shows a play icon;
 * Generate route and Try again have none.
 */

/** A primary button of the panel with the text [label]: Generate route and Try again. */
@Composable
internal fun RoutePrimaryButton(
    @StringRes label: Int,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true
) {
    Button(
        onClick = onClick,
        enabled = enabled,
        modifier = modifier.heightIn(min = ROUTE_BUTTON_HEIGHT),
        shape = RouteButtonShape
    ) {
        RouteButtonLabel(label)
    }
}

/** Start, primary, with the play icon: in `route.empty-no-type`, `route.empty-type` and `route.routed`. */
@Composable
internal fun RouteStartButton(onClick: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true) {
    Button(
        onClick = onClick,
        enabled = enabled,
        modifier = modifier.heightIn(min = ROUTE_BUTTON_HEIGHT),
        shape = RouteButtonShape,
        contentPadding = ButtonDefaults.ButtonWithIconContentPadding
    ) {
        Icon(
            imageVector = Icons.Rounded.PlayArrow,
            contentDescription = null,
            modifier = Modifier
                .size(ROUTE_ICON_SIZE)
                .testTag(ROUTE_START_ICON_TAG)
        )
        Spacer(Modifier.width(TrailSpacing.space2))
        RouteButtonLabel(R.string.btn_start)
    }
}

/** Reset, tonal (`secondary-container`): clears the points and the route, keeps the type. */
@Composable
internal fun ResetButton(onClick: () -> Unit, modifier: Modifier = Modifier) {
    FilledTonalButton(
        onClick = onClick,
        modifier = modifier.heightIn(min = ROUTE_BUTTON_HEIGHT),
        shape = RouteButtonShape,
        contentPadding = ButtonDefaults.ButtonWithIconContentPadding
    ) {
        // Start over: the spec's arrow.counterclockwise.
        Icon(imageVector = Icons.Rounded.Replay, contentDescription = null, modifier = Modifier.size(ROUTE_ICON_SIZE))
        Spacer(Modifier.width(TrailSpacing.space2))
        RouteButtonLabel(R.string.btn_reset)
    }
}

/**
 * Reset ([reset], one part) and the primary button ([primary], two parts) side by side, 8 apart
 * (`design/route/index.html`). When a button's longest word does not fit its part, as at large text, the two stack at
 * full width, Reset first, so that a label wraps between words and never inside one ("Edge cases", large text).
 */
@Composable
internal fun RouteButtonRow(
    reset: @Composable () -> Unit,
    primary: @Composable () -> Unit,
    modifier: Modifier = Modifier
) {
    Layout(
        content = {
            reset()
            primary()
        },
        modifier = modifier.fillMaxWidth()
    ) { measurables, constraints ->
        val gap = TrailSpacing.space2.roundToPx()
        val width = constraints.maxWidth
        val resetWidth = (width - gap) / RESET_PARTS_OF_ROW
        val primaryWidth = width - gap - resetWidth
        val partWidths = listOf(resetWidth, primaryWidth)
        val isSideBySide = measurables.zip(partWidths).all { (button, partWidth) ->
            button.minIntrinsicWidth(Constraints.Infinity) <= partWidth
        }
        if (isSideBySide) {
            val placeables = measurables.zip(partWidths).map { (button, partWidth) ->
                button.measure(constraints.copy(minWidth = partWidth, maxWidth = partWidth, minHeight = 0))
            }
            val height = placeables.maxOf { it.height }
            layout(width, height) {
                placeables[0].placeRelative(0, (height - placeables[0].height) / 2)
                placeables[1].placeRelative(resetWidth + gap, (height - placeables[1].height) / 2)
            }
        } else {
            val placeables = measurables.map { button ->
                button.measure(constraints.copy(minWidth = width, maxWidth = width, minHeight = 0))
            }
            layout(width, placeables.sumOf { it.height } + gap * (placeables.size - 1)) {
                var y = 0
                placeables.forEach { placeable ->
                    placeable.placeRelative(0, y)
                    y += placeable.height + gap
                }
            }
        }
    }
}

/** The label of a panel button: 16 on 24 at weight 500 (`.btn`), Material 3's `titleMedium`. */
@Composable
private fun RouteButtonLabel(@StringRes label: Int) {
    Text(text = stringResource(label), style = MaterialTheme.typography.titleMedium)
}

/** Reset takes one of the three parts of [RouteButtonRow], the primary button the other two. */
private const val RESET_PARTS_OF_ROW = 3

private val RouteButtonShape = RoundedCornerShape(TrailRadius.radiusFull)

/** The height of every panel button on Android (`design/route/spec.md`, "Layout"). */
private val ROUTE_BUTTON_HEIGHT = 48.dp

/**
 * The size of every icon of the Route screen and the profile sheet: Material Symbols rounded, 24 dp
 * (`design/route/spec.md`, "Platform notes").
 */
internal val ROUTE_ICON_SIZE = 24.dp

internal const val ROUTE_START_ICON_TAG = "route_start_icon"
