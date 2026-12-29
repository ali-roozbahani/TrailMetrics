package dev.roozbahani.trailmetrics.feature.history

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.IntRect
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import com.google.maps.android.compose.MapEffect
import com.google.maps.android.compose.MapsComposeExperimentalApi
import com.google.maps.android.compose.rememberCameraPositionState
import dev.roozbahani.trailmetrics.core.map.RoutePolyline
import dev.roozbahani.trailmetrics.core.map.RoutePolylines
import dev.roozbahani.trailmetrics.core.map.StartFinishMarker
import dev.roozbahani.trailmetrics.core.map.TrailGoogleMap
import dev.roozbahani.trailmetrics.core.map.TrailMapControls
import dev.roozbahani.trailmetrics.domain.model.ActivityRecord
import dev.roozbahani.trailmetrics.domain.route.drawnLines

/**
 * The map of `design/history/spec.md#history.detail`, over the whole screen: the recorded path in `primary`, drawn on
 * the planned route where it was near it, the planned route in a quiet line under it, the start marker. [size] is the
 * map's own size in pixels, and [coveredByScreen] the part at its edges that the screen's buttons and panel cover: the
 * Google logo stays out of it, and the camera fits both routes into the rest.
 */
@Composable
internal fun DetailsMap(
    activity: ActivityRecord,
    size: IntSize,
    coveredByScreen: PaddingValues,
    modifier: Modifier = Modifier
) {
    val direction = LocalLayoutDirection.current
    val density = LocalDensity.current
    val space = with(density) {
        val left = coveredByScreen.calculateLeftPadding(direction).roundToPx()
        val top = coveredByScreen.calculateTopPadding().roundToPx()
        val right = size.width - coveredByScreen.calculateRightPadding(direction).roundToPx()
        val bottom = size.height - coveredByScreen.calculateBottomPadding().roundToPx()
        DetailsMapSpace(size = size, free = IntRect(left, top, right, bottom))
    }
    val fitPadding = with(density) { FIT_PADDING.roundToPx() }
    val cameraPositionState = rememberCameraPositionState {
        space.fittingCameraPosition(activity, fitPadding, density)?.let { position = it }
    }

    val recordedLines = remember(activity) { activity.drawnLines() }

    TrailGoogleMap(
        cameraPositionState = cameraPositionState,
        modifier = modifier,
        controls = TrailMapControls(contentPadding = coveredByScreen, zoomControlsEnabled = false)
    ) {
        if (activity.plannedRoutePoints.isNotEmpty()) {
            RoutePolyline(points = activity.plannedRoutePoints, color = plannedRouteColor())
        }
        RoutePolylines(lines = recordedLines)

        val startPoint = activity.plannedRoutePoints.firstOrNull() ?: activity.actualPath.firstOrNull()
        startPoint?.let {
            StartFinishMarker(coordinates = it, title = stringResource(CoreStrings.marker_title_start_finish))
        }

        // Inside the map's content, not next to the map: CameraUpdateFactory throws until a map exists, and the map
        // has its new padding, which the camera is centred in, before this effect runs.
        @OptIn(MapsComposeExperimentalApi::class) // MapEffect has no stable replacement.
        MapEffect(activity, space, fitPadding) {
            space.fittingCamera(activity, fitPadding)?.let { cameraPositionState.move(it) }
        }
    }
}

/** The planned route's quiet color, on the map and in the legend. */
@Composable
internal fun plannedRouteColor() = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = PLANNED_ROUTE_ALPHA)

private const val PLANNED_ROUTE_ALPHA = 0.6f

/** Room for the start marker, which stands 43 dp above its point. */
private val FIT_PADDING = 44.dp
