package dev.roozbahani.trailmetrics.feature.route

import androidx.annotation.StringRes
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Remove
import androidx.compose.material3.Button
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailRadius
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailSpacing

/** The gap between the panel and the row above it, and around the stack (`design/route/spec.md`, "Layout"). */
internal val BottomStackGap = TrailSpacing.space3

/**
 * The bottom stack of the Route screen (`design/route/spec.md`, "Layout (both platforms)"): the [zoomButtons] at the
 * right, then the panel. The Google logo is drawn by the map at the left of the zoom buttons, because the screen
 * gives the map a bottom padding of the panel's height ([onPanelHeightChanged]) and the gaps. The panel never grows
 * over [maxPanelHeight], half of the screen: it scrolls instead ("Edge cases", large text).
 */
@Composable
internal fun RouteBottomStack(
    state: RouteState,
    onAction: (RouteAction) -> Unit,
    maxPanelHeight: Dp,
    onPanelHeightChanged: (Int) -> Unit,
    modifier: Modifier = Modifier,
    zoomButtons: @Composable () -> Unit
) {
    Column(
        modifier = modifier
            .fillMaxWidth()
            .padding(BottomStackGap),
        verticalArrangement = Arrangement.spacedBy(BottomStackGap)
    ) {
        Box(modifier = Modifier.align(Alignment.End)) { zoomButtons() }
        RoutePanel(
            state = state,
            onAction = onAction,
            modifier = Modifier
                .heightIn(max = maxPanelHeight)
                .onSizeChanged { onPanelHeightChanged(it.height) }
        )
    }
}

/**
 * The panel (`design/route/spec.md`, "Layout (both platforms)"): `surface-container`, `radius-xl`, 16 padding,
 * `elevation-2`; inside, the "Activity type" label, the type selector and the state content, in every state.
 */
@Composable
private fun RoutePanel(state: RouteState, onAction: (RouteAction) -> Unit, modifier: Modifier = Modifier) {
    Surface(
        modifier = modifier
            .fillMaxWidth()
            .testTag(ROUTE_PANEL_TAG),
        shape = RoundedCornerShape(TrailRadius.radiusXl),
        color = MaterialTheme.colorScheme.surfaceContainer,
        // elevation-2 of design/tokens.json is Material 3's level 2.
        shadowElevation = 3.dp
    ) {
        Column(
            modifier = Modifier
                .verticalScroll(rememberScrollState())
                .padding(TrailSpacing.space4),
            verticalArrangement = Arrangement.spacedBy(TrailSpacing.space3)
        ) {
            // route.generating: the label and the selector dimmed to 50 % and locked (index.html, `.dim`).
            Column(
                modifier = Modifier.alpha(if (state.isActivityTypeLocked) LOCKED_SELECTOR_ALPHA else 1f),
                verticalArrangement = Arrangement.spacedBy(TrailSpacing.space2)
            ) {
                Text(
                    text = stringResource(R.string.label_activity_type),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                ActivityTypeSelector(
                    selected = state.selectedActivityType,
                    onSelected = { onAction(RouteAction.ActivityTypeSelected(it)) },
                    enabled = !state.isActivityTypeLocked
                )
            }
            if (state.isLocationPermissionOff) {
                LocationPermissionOffContent(onSettingsClicked = { onAction(RouteAction.LocationSettingsClicked) })
            }
            RoutePanelContent(state = state, onAction = onAction)
        }
    }
}

/** The state content below the type selector, by the plan's phase. */
@Composable
private fun RoutePanelContent(state: RouteState, onAction: (RouteAction) -> Unit) {
    val onResetClicked = { onAction(RouteAction.ResetClicked) }
    when (state.planPhase) {
        // route.empty-no-type and route.empty-type: Start in both, disabled with no type (D11); no Generate (D10).
        // With the permission off, a line under the disabled Start says why ("Edge cases").
        PlanPhase.Empty -> StartWithoutRoute(
            hint = state.typeHint?.textRes ?: R.string.hint_start_without_route,
            isEnabled = state.isStartWithoutRouteEnabled,
            explanation = R.string.hint_start_needs_location.takeIf { state.isLocationPermissionOff },
            onClick = { onAction(RouteAction.StartTrackingClicked) }
        )
        PlanPhase.Placing -> PlacingContent(
            placed = state.waypoints.size,
            required = state.requiredWaypoints,
            onResetClicked = onResetClicked
        )
        PlanPhase.Ready -> {
            Text(
                text = pluralStringResource(R.plurals.route_points_placed, state.waypoints.size, state.waypoints.size),
                style = MaterialTheme.typography.titleMedium
            )
            state.typeHint?.let { hint -> PanelHint(text = stringResource(hint.textRes)) }
            // design/route/index.html: Reset takes one part of the row, Generate route two.
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(TrailSpacing.space2),
                verticalAlignment = Alignment.CenterVertically
            ) {
                ResetButton(onClick = onResetClicked, modifier = Modifier.weight(1f))
                GenerateButton(state = state, onAction = onAction, modifier = Modifier.weight(2f))
            }
        }
        // route.generating: the spinner and its text; Reset and Generate are hidden.
        PlanPhase.Generating -> GeneratingContent(type = state.selectedActivityType)
        PlanPhase.Routed -> if (state.startPoint != null) {
            RoutedContent(
                estimate = state.routeEstimate,
                onResetClicked = onResetClicked,
                onStartTrackingClicked = { onAction(RouteAction.StartTrackingClicked) }
            )
        }
        // route.error-offline: the banner, Reset and Try again, which generates again.
        PlanPhase.Failed -> state.generationError?.let { error ->
            FailedContent(
                error = error,
                isTryAgainEnabled = state.isGenerateEnabled,
                onResetClicked = onResetClicked,
                onTryAgainClicked = { onAction(RouteAction.GenerateRouteClicked) }
            )
        }
    }
}

@Composable
private fun GenerateButton(state: RouteState, onAction: (RouteAction) -> Unit, modifier: Modifier = Modifier) {
    Button(
        onClick = { onAction(RouteAction.GenerateRouteClicked) },
        enabled = state.isGenerateEnabled,
        modifier = modifier
    ) {
        Text(stringResource(R.string.btn_generate_route))
    }
}

@Composable
private fun PanelHint(text: String) {
    Text(
        text = text,
        style = MaterialTheme.typography.bodyMedium,
        color = MaterialTheme.colorScheme.onSurfaceVariant
    )
}

/**
 * `route.empty-type` and `route.empty-no-type`: the [hint] and Start with a play icon, which starts tracking from the
 * current location with no planned points (D4). Disabled while no type is chosen (D11) or that location is unknown;
 * an [explanation], when given, says under it why.
 */
@Composable
private fun StartWithoutRoute(
    @StringRes hint: Int,
    isEnabled: Boolean,
    @StringRes explanation: Int?,
    onClick: () -> Unit
) {
    PanelHint(text = stringResource(hint))
    Button(onClick = onClick, enabled = isEnabled, modifier = Modifier.fillMaxWidth()) {
        Icon(imageVector = Icons.Filled.PlayArrow, contentDescription = null)
        Spacer(Modifier.width(TrailSpacing.space2))
        Text(stringResource(R.string.btn_start))
    }
    if (explanation != null) {
        Text(
            text = stringResource(explanation),
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
    }
}

private val TypeHint.textRes: Int
    get() = when (this) {
        TypeHint.ChooseToStart -> R.string.hint_choose_activity_type_to_start
        TypeHint.ChooseFirst -> R.string.hint_choose_activity_type_first
    }

/** Zoom in over zoom out, as one group on `surface` (`design/route/index.html`), each button 48 dp. */
@Composable
internal fun RouteZoomButtons(
    isEnabled: Boolean,
    onZoomIn: () -> Unit,
    onZoomOut: () -> Unit,
    modifier: Modifier = Modifier
) {
    Surface(
        modifier = modifier.testTag(ROUTE_ZOOM_BUTTONS_TAG),
        shape = RoundedCornerShape(TrailRadius.radiusLg),
        color = MaterialTheme.colorScheme.surface,
        contentColor = MaterialTheme.colorScheme.onSurface,
        // elevation-1 of design/tokens.json is Material 3's level 1.
        shadowElevation = 1.dp
    ) {
        Column {
            IconButton(
                onClick = onZoomIn,
                enabled = isEnabled,
                modifier = Modifier.size(TrailSpacing.touchAndroid)
            ) {
                Icon(imageVector = Icons.Rounded.Add, contentDescription = stringResource(R.string.cd_zoom_in))
            }
            HorizontalDivider(
                modifier = Modifier.width(TrailSpacing.touchAndroid),
                color = MaterialTheme.colorScheme.outlineVariant
            )
            IconButton(
                onClick = onZoomOut,
                enabled = isEnabled,
                modifier = Modifier.size(TrailSpacing.touchAndroid)
            ) {
                Icon(imageVector = Icons.Rounded.Remove, contentDescription = stringResource(R.string.cd_zoom_out))
            }
        }
    }
}

/** The opacity of the type selector while it is locked (`design/route/spec.md#route.generating`). */
private const val LOCKED_SELECTOR_ALPHA = 0.5f

internal const val ROUTE_PANEL_TAG = "route_bottom_panel"
internal const val ROUTE_ZOOM_BUTTONS_TAG = "route_zoom_buttons"
internal const val ROUTE_ERROR_BANNER_TAG = "route_error_banner"
internal const val ROUTE_PERMISSION_BANNER_TAG = "route_permission_banner"
