package dev.roozbahani.trailmetrics.feature.tracking

import androidx.annotation.StringRes
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.MyLocation
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Remove
import androidx.compose.material.icons.rounded.Stop
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonColors
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailElevation
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailRadius
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailSpacing
import dev.roozbahani.trailmetrics.core.designsystem.theme.trailColors

/**
 * The buttons of the session (`design/tracking/spec.md`, "Layout"). With [isStackNarrow] buttons that stack are only as
 * wide as the widest needs, which leaves more of a low screen free.
 */
@Composable
internal fun SessionControls(
    state: TrackingScreenState,
    actions: TrackingBottomActions,
    modifier: Modifier = Modifier,
    isStackNarrow: Boolean = false
) {
    TrackingButtonRow(modifier = modifier, isStackNarrow = isStackNarrow) {
        if (state.canStart) {
            ControlButton(R.string.btn_tracking_start, Icons.Rounded.PlayArrow, onClick = actions.onStart)
        }
        if (state.canPause) {
            ControlButton(
                label = R.string.btn_tracking_pause,
                icon = Icons.Rounded.Pause,
                onClick = { actions.onAction(TrackingAction.Pause) },
                enabled = state.isPauseEnabled,
                colors = controlColors(MaterialTheme.trailColors.warning, MaterialTheme.trailColors.onWarning)
            )
        }
        if (state.canResume) {
            ControlButton(
                label = R.string.btn_tracking_resume,
                icon = Icons.Rounded.PlayArrow,
                onClick = { actions.onAction(TrackingAction.Resume) }
            )
        }
        if (state.canStop) {
            ControlButton(
                label = R.string.btn_tracking_stop,
                icon = Icons.Rounded.Stop,
                onClick = { actions.onAction(TrackingAction.Stop) },
                colors = controlColors(MaterialTheme.colorScheme.error, MaterialTheme.colorScheme.onError)
            )
        }
    }
}

@Composable
private fun ControlButton(
    @StringRes label: Int,
    icon: ImageVector,
    onClick: () -> Unit,
    enabled: Boolean = true,
    colors: ButtonColors = controlColors(MaterialTheme.colorScheme.primary, MaterialTheme.colorScheme.onPrimary)
) {
    Button(
        onClick = onClick,
        enabled = enabled,
        modifier = Modifier.heightIn(min = CONTROL_HEIGHT),
        shape = TrackingButtonShape,
        colors = colors,
        elevation = ButtonDefaults.buttonElevation(
            defaultElevation = TrailElevation.elevation1,
            pressedElevation = TrailElevation.elevation1,
            focusedElevation = TrailElevation.elevation1,
            disabledElevation = TrailElevation.elevation1
        ),
        contentPadding = ButtonDefaults.ButtonWithIconContentPadding
    ) {
        Icon(imageVector = icon, contentDescription = null)
        Spacer(Modifier.width(TrailSpacing.space2))
        ButtonLabel(label)
    }
}

/** A disabled button is opaque: Material's own disabled container would let the map through. */
@Composable
private fun controlColors(container: Color, content: Color): ButtonColors = ButtonDefaults.buttonColors(
    containerColor = container,
    contentColor = content,
    disabledContainerColor = MaterialTheme.colorScheme.surfaceContainerHigh,
    disabledContentColor = MaterialTheme.colorScheme.onSurface.copy(alpha = DISABLED_CONTENT_ALPHA)
)

/** `design/tracking/spec.md#tracking.map-moved`. */
@Composable
internal fun RecenterButton(onClick: () -> Unit, modifier: Modifier = Modifier) {
    Button(
        onClick = onClick,
        modifier = modifier.heightIn(min = TrailSpacing.touchAndroid),
        shape = TrackingButtonShape,
        colors = ButtonDefaults.buttonColors(
            containerColor = MaterialTheme.colorScheme.surface,
            contentColor = MaterialTheme.colorScheme.primary
        ),
        elevation = ButtonDefaults.buttonElevation(
            defaultElevation = TrailElevation.elevation2,
            pressedElevation = TrailElevation.elevation2,
            focusedElevation = TrailElevation.elevation2
        ),
        contentPadding = PaddingValues(horizontal = RECENTER_SIDE_PADDING, vertical = TrailSpacing.space1)
    ) {
        Icon(
            imageVector = Icons.Rounded.MyLocation,
            contentDescription = null,
            // In dp: it does not grow with the text.
            modifier = Modifier.size(RECENTER_ICON_SIZE).testTag(RECENTER_ICON_TAG)
        )
        Spacer(Modifier.width(TrailSpacing.space2))
        Text(text = stringResource(R.string.btn_map_recenter), style = MaterialTheme.typography.labelLarge)
    }
}

/** Zoom in over zoom out, as one group (`design/tracking/spec.md`, "Layout"). */
@Composable
internal fun ZoomButtons(isEnabled: Boolean, onZoomBy: (Float) -> Unit, modifier: Modifier = Modifier) {
    Surface(
        modifier = modifier,
        shape = TrackingButtonShape,
        color = MaterialTheme.colorScheme.surface,
        contentColor = MaterialTheme.colorScheme.onSurface,
        shadowElevation = TrailElevation.elevation1
    ) {
        Column {
            ZoomButton(R.string.cd_zoom_in, Icons.Rounded.Add, isEnabled, onClick = { onZoomBy(1f) })
            // The line is on the second button, so each has its whole height.
            Box {
                ZoomButton(R.string.cd_zoom_out, Icons.Rounded.Remove, isEnabled, onClick = { onZoomBy(-1f) })
                HorizontalDivider(
                    modifier = Modifier.width(TrailSpacing.touchAndroid),
                    color = MaterialTheme.colorScheme.outline
                )
            }
        }
    }
}

@Composable
private fun ZoomButton(@StringRes label: Int, icon: ImageVector, isEnabled: Boolean, onClick: () -> Unit) {
    IconButton(onClick = onClick, enabled = isEnabled, modifier = Modifier.size(TrailSpacing.touchAndroid)) {
        Icon(imageVector = icon, contentDescription = stringResource(label))
    }
}

/** `design/tracking/spec.md#tracking.completed`; without [onDiscard] it has Finish only. */
@Composable
internal fun FinishCard(
    onFinish: () -> Unit,
    onDiscard: (() -> Unit)?,
    isDiscardEnabled: Boolean,
    modifier: Modifier = Modifier
) {
    Surface(
        modifier = modifier
            .fillMaxWidth()
            .testTag(FINISH_CARD_TAG),
        shape = RoundedCornerShape(TrailRadius.radiusXl),
        color = MaterialTheme.colorScheme.surfaceContainer,
        shadowElevation = TrailElevation.elevation2
    ) {
        Column(
            modifier = Modifier.padding(TrailSpacing.space4),
            verticalArrangement = Arrangement.spacedBy(TrailSpacing.space3)
        ) {
            Text(
                text = stringResource(R.string.msg_route_completed),
                style = MaterialTheme.typography.titleMedium.copy(fontSize = FINISH_TITLE_SIZE),
                textAlign = TextAlign.Center,
                modifier = Modifier.fillMaxWidth()
            )
            TrackingButtonRow {
                if (onDiscard != null) {
                    TextButton(
                        onClick = onDiscard,
                        enabled = isDiscardEnabled,
                        modifier = Modifier.heightIn(min = FINISH_BUTTON_HEIGHT),
                        shape = TrackingButtonShape,
                        colors = ButtonDefaults.textButtonColors(contentColor = MaterialTheme.colorScheme.error)
                    ) {
                        ButtonLabel(R.string.btn_tracking_discard)
                    }
                }
                Button(
                    onClick = onFinish,
                    modifier = Modifier.heightIn(min = FINISH_BUTTON_HEIGHT),
                    shape = TrackingButtonShape
                ) {
                    ButtonLabel(R.string.btn_tracking_finish)
                }
            }
        }
    }
}

/**
 * Buttons of equal width side by side while each label fits its button on one line, else one under the other at the
 * full width (or, with [isStackNarrow], that of the widest), in their order ("Edge cases", large text).
 */
@Composable
private fun TrackingButtonRow(
    modifier: Modifier = Modifier,
    isStackNarrow: Boolean = false,
    buttons: @Composable () -> Unit
) {
    Layout(content = buttons, modifier = modifier) { measurables, constraints ->
        val gap = TrailSpacing.space2.roundToPx()
        val count = measurables.size.coerceAtLeast(1)
        val partWidth = (constraints.maxWidth - gap * (count - 1)) / count
        val widest = measurables.maxOfOrNull { it.maxIntrinsicWidth(Constraints.Infinity) } ?: 0
        val isSideBySide = widest <= partWidth
        val width = if (isSideBySide || !isStackNarrow) constraints.maxWidth else minOf(widest, constraints.maxWidth)
        val placeables = measurables.map { it.measure(Constraints.fixedWidth(if (isSideBySide) partWidth else width)) }
        val height = when {
            placeables.isEmpty() -> 0
            isSideBySide -> placeables.maxOf { it.height }
            else -> placeables.sumOf { it.height } + gap * (count - 1)
        }
        layout(width, height) {
            var x = 0
            var y = 0
            placeables.forEach { button ->
                button.placeRelative(x, y)
                if (isSideBySide) x += partWidth + gap else y += button.height + gap
            }
        }
    }
}

@Composable
private fun ButtonLabel(@StringRes label: Int) {
    Text(
        text = stringResource(label),
        style = MaterialTheme.typography.titleMedium,
        textAlign = TextAlign.Center
    )
}

private val TrackingButtonShape = RoundedCornerShape(TrailRadius.radiusFull)

/** `design/tracking/spec.md`, "Layout"; it grows with the text. */
private val CONTROL_HEIGHT = 56.dp

/** The buttons of the finish card, from `design/tracking/index.html`. */
private val FINISH_BUTTON_HEIGHT = 50.dp

private val FINISH_TITLE_SIZE = 18.sp

/** From `design/tracking/index.html`. */
internal const val DISABLED_CONTENT_ALPHA = 0.38f
private val RECENTER_SIDE_PADDING = 18.dp
private val RECENTER_ICON_SIZE = 20.dp

internal const val RECENTER_ICON_TAG = "tracking_recenter_icon"

internal const val FINISH_CARD_TAG = "tracking_finish_card"
