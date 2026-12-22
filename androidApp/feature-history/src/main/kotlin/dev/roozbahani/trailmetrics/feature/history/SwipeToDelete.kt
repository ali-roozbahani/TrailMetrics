package dev.roozbahani.trailmetrics.feature.history

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.AnchoredDraggableState
import androidx.compose.foundation.gestures.DraggableAnchors
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.anchoredDraggable
import androidx.compose.foundation.gestures.animateTo
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.width
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailSpacing
import kotlinx.coroutines.launch
import kotlin.math.roundToInt

private enum class SwipePosition { Closed, Open, Full }

/**
 * [content] that a swipe to the start slides aside to show a Delete action (`design/history/spec.md#history.swipe`).
 * It can rest open on the action. The action and a full swipe only call [onDeleteRequested]; the swipe stays open while
 * [isDeletePending] (the confirmation is shown) and closes when that ends. [shape] is the content's own shape.
 */
@Composable
internal fun SwipeToDelete(
    isDeletePending: Boolean,
    onDeleteRequested: () -> Unit,
    shape: Shape,
    modifier: Modifier = Modifier,
    content: @Composable () -> Unit
) {
    val state = remember { AnchoredDraggableState(SwipePosition.Closed) }
    val currentOnDeleteRequested by rememberUpdatedState(onDeleteRequested)
    val actionWidthPx = with(LocalDensity.current) { ACTION_WIDTH.toPx() }
    // Composed only while it shows: under a closed card a screen reader or a keyboard would still find the action.
    val isActionShown by remember { derivedStateOf { state.shownOffset != 0f } }

    LaunchedEffect(state) {
        snapshotFlow { state.settledValue }.collect { position ->
            if (position == SwipePosition.Full) {
                currentOnDeleteRequested()
                // A child: another move of the card cancels this animation, and must not end the collection.
                launch { state.animateTo(SwipePosition.Open) }
            }
        }
    }
    LaunchedEffect(isDeletePending) {
        if (!isDeletePending && state.shownOffset != 0f) state.animateTo(SwipePosition.Closed)
    }

    Box(
        modifier = modifier
            .fillMaxWidth()
            .onSizeChanged { size ->
                state.updateAnchors(
                    DraggableAnchors {
                        SwipePosition.Closed at 0f
                        SwipePosition.Open at -actionWidthPx
                        SwipePosition.Full at -size.width.toFloat()
                    }
                )
            }
            // Clipped only while it is open: a closed card keeps its shadow.
            .then(if (isActionShown) Modifier.clip(shape) else Modifier)
            .anchoredDraggable(state = state, orientation = Orientation.Horizontal)
    ) {
        if (isActionShown) DeleteAction(onClick = onDeleteRequested)
        Box(modifier = Modifier.offset { IntOffset(x = state.shownOffset.roundToInt(), y = 0) }) {
            content()
        }
    }
}

@Composable
private fun BoxScope.DeleteAction(onClick: () -> Unit) {
    Box(modifier = Modifier.matchParentSize().background(MaterialTheme.colorScheme.error)) {
        Column(
            modifier = Modifier
                .align(Alignment.CenterEnd)
                .width(ACTION_WIDTH)
                .fillMaxHeight()
                .clickable(role = Role.Button, onClick = onClick),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(TrailSpacing.space1, Alignment.CenterVertically)
        ) {
            Icon(
                imageVector = Icons.Rounded.Delete,
                contentDescription = null,
                tint = MaterialTheme.colorScheme.onError
            )
            Text(
                text = stringResource(R.string.action_delete),
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onError
            )
        }
    }
}

/** The offset is not a number until the first layout has set the anchors. */
private val AnchoredDraggableState<SwipePosition>.shownOffset: Float
    get() = if (offset.isNaN()) 0f else offset

private val ACTION_WIDTH = 96.dp
