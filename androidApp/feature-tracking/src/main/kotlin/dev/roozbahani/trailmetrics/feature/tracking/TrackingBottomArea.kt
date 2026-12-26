package dev.roozbahani.trailmetrics.feature.tracking

import androidx.annotation.StringRes
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Stop
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonColors
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.onSizeChanged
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
 * The controls at the bottom of the screen, or the finish card (`design/tracking/spec.md`, "Layout" and
 * `#tracking.completed`). [onHeightChanged] gets the height of what is shown, at once and not during the animation.
 */
@Composable
internal fun TrackingBottomArea(
    state: TrackingScreenState,
    isSnapshotPending: Boolean,
    actions: TrackingBottomActions,
    onHeightChanged: (Int) -> Unit,
    modifier: Modifier = Modifier
) {
    // Discard and its save flag are in the target, so the card that fades out keeps its own buttons
    // (canSave and canDiscard change together: both are Finished only). The key leaves out the save flag:
    // its change at a Finish updates the card without animating it again.
    AnimatedContent(
        targetState = Triple(state.canSave, state.canDiscard, state.isSaveStarted),
        modifier = modifier.fillMaxWidth(),
        contentKey = { (completed, discardable, _) -> completed to discardable },
        transitionSpec = {
            (fadeIn() + slideInVertically { fullHeight -> fullHeight / 2 }) togetherWith fadeOut() using
                // The shadows reach outside of the content.
                SizeTransform(clip = false)
        },
        contentAlignment = Alignment.BottomCenter,
        label = "tracking_controls"
    ) { (completed, discardable, saveStarted) ->
        val measured = Modifier.onSizeChanged { onHeightChanged(it.height) }
        if (completed) {
            FinishCard(
                onFinish = actions.onFinish,
                onDiscard = actions.onDiscard.takeIf { discardable },
                // Not while a Finish waits for its snapshot or saves the session.
                isDiscardEnabled = !isSnapshotPending && !saveStarted,
                modifier = measured
            )
        } else {
            SessionControls(state = state, actions = actions, modifier = measured)
        }
    }
}

@Composable
private fun SessionControls(
    state: TrackingScreenState,
    actions: TrackingBottomActions,
    modifier: Modifier = Modifier
) {
    TrackingButtonRow(modifier = modifier) {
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

/** `design/tracking/spec.md#tracking.completed`; without [onDiscard] it has Finish only. */
@Composable
private fun FinishCard(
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
 * full width, in their order ("Edge cases", large text).
 */
@Composable
private fun TrackingButtonRow(modifier: Modifier = Modifier, buttons: @Composable () -> Unit) {
    Layout(content = buttons, modifier = modifier.fillMaxWidth()) { measurables, constraints ->
        val gap = TrailSpacing.space2.roundToPx()
        val width = constraints.maxWidth
        val count = measurables.size.coerceAtLeast(1)
        val partWidth = (width - gap * (count - 1)) / count
        val isSideBySide = measurables.all { it.maxIntrinsicWidth(Constraints.Infinity) <= partWidth }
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
private const val DISABLED_CONTENT_ALPHA = 0.38f

internal const val FINISH_CARD_TAG = "tracking_finish_card"
