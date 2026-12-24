package dev.roozbahani.trailmetrics.feature.route

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import com.google.android.gms.maps.CameraUpdateFactory
import com.google.maps.android.compose.CameraPositionState
import com.google.maps.android.compose.MapEffect
import com.google.maps.android.compose.MapsComposeExperimentalApi
import dev.roozbahani.trailmetrics.domain.model.Coordinates

/**
 * Content of the map that moves the camera to the whole [line], in the part of the map that its [coveredBottomPx]
 * leaves free above the panel, and then calls [onFitted]. [mapSize] is the whole map's size in pixels: the SDK takes
 * the map's own padding off it.
 *
 * Inside the map's content because `CameraUpdateFactory` throws until a map exists, and because the map has its new
 * padding before this effect runs.
 */
@OptIn(MapsComposeExperimentalApi::class) // MapEffect has no stable replacement.
@Composable
internal fun FitRepeatedRoute(
    line: List<Coordinates>,
    mapSize: IntSize,
    coveredBottomPx: Int,
    cameraPositionState: CameraPositionState,
    onFitted: () -> Unit
) {
    val currentOnFitted by rememberUpdatedState(onFitted)
    val wantedPadding = with(LocalDensity.current) { FIT_PADDING.roundToPx() }
    MapEffect(line, mapSize, coveredBottomPx) {
        // A route that has just replaced another plan changes the panel's height in this frame's layout. The new height
        // starts this effect again, but only after the next frame's callbacks have run: one frame is too short a wait,
        // and the camera would move for the old height first.
        repeat(SETTLE_FRAMES) { withFrameNanos {} }
        val smallestFreeSide = minOf(mapSize.width, mapSize.height - coveredBottomPx)
        if (line.isEmpty() || smallestFreeSide <= 0) return@MapEffect
        cameraPositionState.move(
            CameraUpdateFactory.newLatLngBounds(
                planBounds(line),
                mapSize.width,
                mapSize.height,
                minOf(wantedPadding, smallestFreeSide / SMALLEST_PADDED_PART)
            )
        )
        currentOnFitted()
    }
}

/** Room for the start pin, which stands 43 dp above its point. */
private val FIT_PADDING = 44.dp

/** How long the panel's height must stay the same before the camera moves. */
private const val SETTLE_FRAMES = 3

/** The padding takes at most this part of the free width and height at each side, so half of both stays free. */
private const val SMALLEST_PADDED_PART = 4
