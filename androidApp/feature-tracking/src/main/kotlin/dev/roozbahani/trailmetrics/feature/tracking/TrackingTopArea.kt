package dev.roozbahani.trailmetrics.feature.tracking

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material3.FilledIconButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailElevation
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailRadius
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailSpacing
import dev.roozbahani.trailmetrics.core.designsystem.theme.trailColors
import dev.roozbahani.trailmetrics.domain.model.MapViewMode

/**
 * What covers the top of the map in portrait (`design/tracking/spec.md`, "Layout"): the metrics card, the row of Back,
 * the chip and the 2D/3D button, and under it the messages. [onHeightChanged] gets the height of the card and the row;
 * a message, which comes and goes, is not in it, so it does not move the map.
 */
@Composable
internal fun TrackingTopArea(
    state: TrackingScreenState,
    elapsedMillis: () -> Long,
    snackBarHostState: SnackbarHostState,
    actions: TrackingTopActions,
    onHeightChanged: (Int) -> Unit,
    modifier: Modifier = Modifier
) {
    Column(modifier = modifier.fillMaxWidth()) {
        Column(
            modifier = Modifier
                .onSizeChanged { onHeightChanged(it.height) }
                .padding(horizontal = TrailSpacing.space3),
            verticalArrangement = Arrangement.spacedBy(TrailSpacing.space2)
        ) {
            state.currentMetrics?.let { metrics ->
                MetricsDisplay(
                    metrics = metrics,
                    elapsedMillis = elapsedMillis,
                    speed = state.shownSpeed,
                    calories = state.shownCalories
                )
            }
            BackRow(state = state, actions = actions)
        }
        state.notStartedReason?.let { reason ->
            NotStartedMessage(
                reason = reason,
                modifier = Modifier
                    .padding(horizontal = TrailSpacing.space3)
                    .padding(top = TrailSpacing.space2)
            )
        }
        // A Material snackbar has its own margin of 12.
        SnackbarHost(hostState = snackBarHostState)
    }
}

@Composable
private fun BackRow(state: TrackingScreenState, actions: TrackingTopActions) {
    Row(horizontalArrangement = Arrangement.spacedBy(TrailSpacing.space2)) {
        BackButton(actions)
        Box(
            modifier = Modifier
                .weight(1f)
                .heightIn(min = TrailSpacing.touchAndroid),
            contentAlignment = Alignment.Center
        ) {
            StateChip(state)
        }
        // Without the button its place stays, which keeps the row's height and the chip in the centre of the screen.
        Box(modifier = Modifier.size(TrailSpacing.touchAndroid)) {
            MapViewButton(state, actions)
        }
    }
}

@Composable
internal fun BackButton(actions: TrackingTopActions) {
    RoundMapButton(onClick = actions.onBack) {
        Icon(
            imageVector = Icons.AutoMirrored.Rounded.ArrowBack,
            contentDescription = stringResource(R.string.cd_navigate_back)
        )
    }
}

/** It names the view it switches to; none where recording could not start. */
@Composable
internal fun MapViewButton(state: TrackingScreenState, actions: TrackingTopActions) {
    if (state.notStartedReason != null) return
    val onClick = actions.onSwitchMapView
    val (face, label) = when (state.mapViewMode.other) {
        MapViewMode.TwoD -> R.string.btn_map_2d to R.string.cd_switch_to_2d
        MapViewMode.ThreeD -> R.string.btn_map_3d to R.string.cd_switch_to_3d
    }
    val description = stringResource(label)
    RoundMapButton(onClick = onClick ?: {}, enabled = onClick != null) {
        Text(
            text = stringResource(face),
            style = MaterialTheme.typography.labelLarge.copy(fontWeight = FontWeight.Bold),
            maxLines = 1,
            softWrap = false,
            modifier = Modifier.clearAndSetSemantics { contentDescription = description }
        )
    }
}

@Composable
private fun RoundMapButton(onClick: () -> Unit, enabled: Boolean = true, face: @Composable () -> Unit) {
    FilledIconButton(
        onClick = onClick,
        enabled = enabled,
        shape = CircleShape,
        colors = IconButtonDefaults.filledIconButtonColors(
            containerColor = MaterialTheme.colorScheme.surface,
            contentColor = MaterialTheme.colorScheme.onSurface,
            // Opaque: Material's own disabled container would let the map through.
            disabledContainerColor = MaterialTheme.colorScheme.surface,
            disabledContentColor = MaterialTheme.colorScheme.onSurface.copy(alpha = DISABLED_CONTENT_ALPHA)
        ),
        modifier = Modifier
            .shadow(elevation = TrailElevation.elevation1, shape = CircleShape)
            .size(TrailSpacing.touchAndroid),
        content = face
    )
}

/** The chip of `design/tracking/spec.md#tracking.waiting` and `#tracking.paused`; none in the other states. */
@Composable
internal fun StateChip(state: TrackingScreenState) {
    if (state.isWaitingForFirstFix) {
        TrackingChip(text = stringResource(R.string.msg_finding_location))
    } else if (state.canResume) {
        TrackingChip(text = stringResource(R.string.msg_tracking_paused))
    }
}

@Composable
private fun TrackingChip(text: String) {
    Surface(
        modifier = Modifier.testTag(TRACKING_CHIP_TAG),
        // Fully round on one line; radius-full would make a tall capsule of a text that wraps.
        shape = RoundedCornerShape(TrailRadius.radiusXl),
        color = MaterialTheme.trailColors.warningContainer,
        contentColor = MaterialTheme.trailColors.onWarningContainer
    ) {
        Text(
            text = text,
            style = MaterialTheme.typography.labelLarge,
            textAlign = TextAlign.Center,
            modifier = Modifier
                .padding(horizontal = TrailSpacing.space4, vertical = TrailSpacing.space2)
                .semantics { liveRegion = LiveRegionMode.Polite }
        )
    }
}

internal const val TRACKING_CHIP_TAG = "tracking_chip"
