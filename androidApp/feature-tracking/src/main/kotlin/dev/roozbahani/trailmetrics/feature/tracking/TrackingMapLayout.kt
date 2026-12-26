package dev.roozbahani.trailmetrics.feature.tracking

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.calculateEndPadding
import androidx.compose.foundation.layout.calculateStartPadding
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.lerp
import com.google.android.gms.maps.model.CameraPosition
import com.google.android.gms.maps.model.LatLng
import dev.roozbahani.trailmetrics.core.map.MAP_WORLD_SIZE_DP
import dev.roozbahani.trailmetrics.core.map.MapWorldPoint
import dev.roozbahani.trailmetrics.core.map.toMapWorldPoint
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import kotlin.math.IEEErem
import kotlin.math.log2

/** The map's [size], and the [padding] that the screen's own content covers of it. */
data class TrackingMapLayout(val padding: PaddingValues, val size: DpSize)

/**
 * The map's top padding in 3D. The map shows its target in the middle of what the padding leaves free, so a larger top
 * puts the location into the lower third, and the logo at the bottom stays where it is. Where large text makes the
 * controls tall, the location stays above them.
 */
fun tiltedTopPadding(top: Dp, bottom: Dp, mapHeight: Dp): Dp {
    if (mapHeight == 0.dp) return top
    val freeBottom = mapHeight - bottom
    val locationY = minOf(mapHeight * TILTED_LOCATION_HEIGHT, freeBottom - TILTED_LOCATION_MARGIN)
    return maxOf(top, locationY * 2 - freeBottom)
}

/** The map's padding at [tilt], from 0 in 2D to 1 in 3D ([tiltedTopPadding]). */
fun TrackingMapLayout.paddingAt(tilt: Float, direction: LayoutDirection): PaddingValues {
    val top = padding.calculateTopPadding()
    val bottom = padding.calculateBottomPadding()
    return PaddingValues(
        start = padding.calculateStartPadding(direction),
        top = lerp(top, tiltedTopPadding(top, bottom, size.height), tilt),
        end = padding.calculateEndPadding(direction),
        bottom = bottom
    )
}

/**
 * The flat camera with all of [path] in the middle of the free part of the map; null while the map is not laid out. It
 * is computed here and not by the SDK's `newLatLngBounds`, which reads the padding the map has at that moment: that can
 * still be the one of another view.
 */
fun wholePathPosition(path: List<Coordinates>, layout: TrackingMapLayout): CameraPosition? {
    val padding = layout.padding
    val besidePadding = LayoutDirection.Ltr.let { padding.calculateLeftPadding(it) + padding.calculateRightPadding(it) }
    val freeWidth = layout.size.width - besidePadding
    val freeHeight = layout.size.height - padding.calculateTopPadding() - padding.calculateBottomPadding()
    if (path.isEmpty() || freeWidth <= 0.dp || freeHeight <= 0.dp) return null
    val margin = minOf(FIT_MARGIN, minOf(freeWidth, freeHeight) / 4)

    val points = path.map { LatLng(it.latitude, it.longitude).toMapWorldPoint() }
    val first = points.first()
    // From the first point the short way round, so a path over the date line is not as wide as the world.
    val xs = points.map { first.x + (it.x - first.x).IEEErem(1.0) }
    val (left, right) = xs.min() to xs.max()
    val (top, bottom) = points.minOf { it.y } to points.maxOf { it.y }
    val zoom = minOf(
        log2((freeWidth - margin * 2).value / (MAP_WORLD_SIZE_DP * (right - left))),
        log2((freeHeight - margin * 2).value / (MAP_WORLD_SIZE_DP * (bottom - top)))
    )
    val center = MapWorldPoint((left + right) / 2, (top + bottom) / 2).toLatLng()
    return CameraPosition.fromLatLngZoom(center, zoom.coerceIn(0.0, MAX_FIT_ZOOM).toFloat())
}

/** The part of the map's height above the location in 3D, from `design/tracking/index.html`. */
private const val TILTED_LOCATION_HEIGHT = 0.68f
private val TILTED_LOCATION_MARGIN = 40.dp

/** Between a whole path and the edges of the free part, less where large text leaves little. */
private val FIT_MARGIN = 64.dp

/** The closest the SDK shows, for a path that has not left its first point. */
private const val MAX_FIT_ZOOM = 21.0
