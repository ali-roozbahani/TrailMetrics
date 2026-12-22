package dev.roozbahani.trailmetrics.feature.history

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import com.google.android.gms.maps.CameraUpdate
import com.google.android.gms.maps.CameraUpdateFactory
import com.google.android.gms.maps.model.LatLng
import com.google.android.gms.maps.model.LatLngBounds
import com.google.maps.android.compose.MapEffect
import com.google.maps.android.compose.MapsComposeExperimentalApi
import com.google.maps.android.compose.rememberCameraPositionState
import dev.roozbahani.trailmetrics.core.map.RoutePolyline
import dev.roozbahani.trailmetrics.core.map.RoutePolylines
import dev.roozbahani.trailmetrics.core.map.StartFinishMarker
import dev.roozbahani.trailmetrics.core.map.TrailGoogleMap
import dev.roozbahani.trailmetrics.core.map.TrailMapControls
import dev.roozbahani.trailmetrics.domain.model.ActivityRecord

/**
 * The map of `design/history/spec.md#history.detail`, over the whole screen: the recorded path in `primary`, the
 * planned route in a quiet line under it, the start marker. [size] is the map's own size in pixels, and
 * [coveredByScreen] the part at its edges that the screen's buttons and panel cover: the Google logo stays out of it,
 * and the camera fits both routes into the rest.
 */
@Composable
internal fun DetailsMap(
    activity: ActivityRecord,
    size: IntSize,
    coveredByScreen: PaddingValues,
    modifier: Modifier = Modifier
) {
    val cameraPositionState = rememberCameraPositionState()
    val direction = LocalLayoutDirection.current
    val (freeSize, fitPadding) = with(LocalDensity.current) {
        val horizontal =
            coveredByScreen.calculateLeftPadding(direction) + coveredByScreen.calculateRightPadding(direction)
        val vertical = coveredByScreen.calculateTopPadding() + coveredByScreen.calculateBottomPadding()
        IntSize(size.width - horizontal.roundToPx(), size.height - vertical.roundToPx()) to FIT_PADDING.roundToPx()
    }

    TrailGoogleMap(
        cameraPositionState = cameraPositionState,
        modifier = modifier,
        controls = TrailMapControls(contentPadding = coveredByScreen, zoomControlsEnabled = false)
    ) {
        if (activity.plannedRoutePoints.isNotEmpty()) {
            RoutePolyline(points = activity.plannedRoutePoints, color = plannedRouteColor())
        }
        // One line per segment of the recorded path: nothing is drawn across a Pause.
        RoutePolylines(segments = activity.actualPathSegmentsToDraw, color = MaterialTheme.colorScheme.primary)

        val startPoint = activity.plannedRoutePoints.firstOrNull() ?: activity.actualPath.firstOrNull()
        startPoint?.let {
            StartFinishMarker(coordinates = it, title = stringResource(CoreStrings.marker_title_start_finish))
        }

        // Inside the map's content, not next to the map: CameraUpdateFactory throws until a map exists, and the map
        // has its new padding, which the camera is centred in, before this effect runs.
        @OptIn(MapsComposeExperimentalApi::class) // MapEffect has no stable replacement.
        MapEffect(activity, size, freeSize, fitPadding) {
            cameraFor(activity, size, freeSize, fitPadding)?.let { cameraPositionState.move(it) }
        }
    }
}

/** The planned route's quiet color, on the map and in the legend. */
@Composable
internal fun plannedRouteColor() = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = PLANNED_ROUTE_ALPHA)

/**
 * The camera that shows the whole recorded path and the whole planned route in [freeSize], the uncovered part of the
 * map, [fitPadding] from its edges, less where the space is small so that the padding always leaves room. The SDK gets
 * the whole [mapSize]: it takes the map's own padding off itself, and off [freeSize] it would be taken twice. One
 * single point has no extent to fit and gets the default zoom. Null when there is nothing to show or no space to show
 * it in.
 */
private fun cameraFor(
    activity: ActivityRecord,
    mapSize: IntSize,
    freeSize: IntSize,
    fitPadding: Int
): CameraUpdate? {
    val points = activity.actualPath + activity.plannedRoutePoints
    if (points.isEmpty() || freeSize.width <= 0 || freeSize.height <= 0) return null
    val bounds = LatLngBounds.builder()
        .apply { points.forEach { include(LatLng(it.latitude, it.longitude)) } }
        .build()
    if (bounds.southwest == bounds.northeast) return CameraUpdateFactory.newLatLngZoom(bounds.center, DEFAULT_ZOOM)
    val padding = minOf(fitPadding, minOf(freeSize.width, freeSize.height) / SMALLEST_PADDED_PART)
    return CameraUpdateFactory.newLatLngBounds(bounds, mapSize.width, mapSize.height, padding)
}

private const val DEFAULT_ZOOM = 15f
private const val PLANNED_ROUTE_ALPHA = 0.6f

/** The padding takes at most this part of the free width and height at each side, so half of both stays free. */
private const val SMALLEST_PADDED_PART = 4

/** Room for the start marker, which stands 43 dp above its point. */
private val FIT_PADDING = 44.dp
