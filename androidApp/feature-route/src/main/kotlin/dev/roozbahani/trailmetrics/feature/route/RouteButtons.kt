package dev.roozbahani.trailmetrics.feature.route

import androidx.annotation.StringRes
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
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
                .size(START_ICON_SIZE)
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
        Icon(imageVector = Icons.Filled.Refresh, contentDescription = null)
        Spacer(Modifier.width(TrailSpacing.space2))
        RouteButtonLabel(R.string.btn_reset)
    }
}

/** The label of a panel button: 16 on 24 at weight 500 (`.btn`), Material 3's `titleMedium`. */
@Composable
private fun RouteButtonLabel(@StringRes label: Int) {
    Text(text = stringResource(label), style = MaterialTheme.typography.titleMedium)
}

private val RouteButtonShape = RoundedCornerShape(TrailRadius.radiusFull)

/** The height of every panel button on Android (`design/route/spec.md`, "Layout"). */
private val ROUTE_BUTTON_HEIGHT = 48.dp

/** The play icon of Start (`design/route/index.html`, `ic('play',22)`). */
private val START_ICON_SIZE = 22.dp

internal const val ROUTE_START_ICON_TAG = "route_start_icon"
