package dev.roozbahani.trailmetrics.feature.tracking

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.calculateEndPadding
import androidx.compose.foundation.layout.calculateStartPadding
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.systemGestures
import androidx.compose.foundation.layout.windowInsetsBottomHeight
import androidx.compose.foundation.layout.windowInsetsEndWidth
import androidx.compose.foundation.layout.windowInsetsStartWidth
import androidx.compose.foundation.layout.windowInsetsTopHeight
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.unit.Density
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
import kotlin.math.cos
import kotlin.math.log2
import kotlin.math.sin

/**
 * What covers a map of [size]: [padding] leaves its free part, and the Google logo is [logoBottom] above its bottom.
 * In landscape a finish card or controls can end the free part above the logo, which is beside them.
 */
data class TrackingMapLayout(
    val padding: PaddingValues,
    val size: DpSize,
    val logoBottom: Dp = padding.calculateBottomPadding()
)

/**
 * Lies on the map where the system's own gestures begin (home, back, the notification shade): such a touch never
 * reaches the map, which would take its first part as a pan. The screen's controls lie above it.
 */
@Composable
internal fun SystemGestureStrips(modifier: Modifier = Modifier) {
    val insets = WindowInsets.systemGestures
    Box(modifier) {
        Spacer(Modifier.align(Alignment.TopCenter).fillMaxWidth().windowInsetsTopHeight(insets).takesTouches())
        Spacer(Modifier.align(Alignment.BottomCenter).fillMaxWidth().windowInsetsBottomHeight(insets).takesTouches())
        Spacer(Modifier.align(Alignment.CenterStart).fillMaxHeight().windowInsetsStartWidth(insets).takesTouches())
        Spacer(Modifier.align(Alignment.CenterEnd).fillMaxHeight().windowInsetsEndWidth(insets).takesTouches())
    }
}

/** An input modifier alone keeps a touch from what lies under it. */
private fun Modifier.takesTouches() = pointerInput(Unit) {}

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

/**
 * The map's padding at [tilt], from 0 in 2D to 1 in 3D ([tiltedTopPadding]). Its bottom is the logo's line; where the
 * free part ends above that, a smaller top moves the location up as far as it can.
 */
fun TrackingMapLayout.paddingAt(tilt: Float, direction: LayoutDirection): PaddingValues {
    val top = padding.calculateTopPadding()
    val bottom = padding.calculateBottomPadding()
    return PaddingValues(
        start = padding.calculateStartPadding(direction),
        top = (lerp(top, tiltedTopPadding(top, bottom, size.height), tilt) - (bottom - logoBottom)).coerceAtLeast(0.dp),
        end = padding.calculateEndPadding(direction),
        bottom = logoBottom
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
    val shownZoom = zoom.coerceIn(0.0, MAX_FIT_ZOOM).toFloat()
    val target = MapWorldPoint((left + right) / 2, (top + bottom) / 2)
        .movedBy(Offset(0f, layout.targetBelowFreeMiddle().value), shownZoom, Density(1f))
    return CameraPosition.fromLatLngZoom(target.toLatLng(), shownZoom)
}

/**
 * What to ask the SDK for so that the map comes to rest with [position]'s target in its place under [paddingAtEnd].
 * [now] and [paddingNow] are the map's at the moment of asking.
 *
 * The SDK's own camera looks at the middle of the whole map. It gets there from the target it is asked for by the way
 * that leads from the target to the middle now, in the view and with the padding before the move, and a padding set
 * later moves nothing on the screen (measured with Google Play services' Maps on API 37). So a move that turns or tilts
 * the map, or that comes with another padding, would leave its target beside its place.
 */
fun positionToAskFor(
    position: CameraPosition,
    paddingAtEnd: PaddingValues,
    now: CameraPosition,
    paddingNow: PaddingValues
): CameraPosition {
    val correction = targetFromMapMiddle(now, paddingNow) - targetFromMapMiddle(position, paddingAtEnd)
    if (correction.getDistance() < NO_CORRECTION_DP) return position
    val target = position.target.toMapWorldPoint().movedBy(correction, position.zoom, Density(1f))
    return CameraPosition.builder(position).target(target.toLatLng()).build()
}

/**
 * The way on the ground from the point in the middle of the map to the target of [view], as the SDK has it: in dp at
 * the view's zoom, to the east and to the south. It makes up for the tilt but not for the perspective, so a tilted map
 * shows its target a little under the middle of what [padding] leaves free.
 */
private fun targetFromMapMiddle(view: CameraPosition, padding: PaddingValues): Offset {
    val besideMiddle =
        LayoutDirection.Ltr.let { padding.calculateLeftPadding(it) - padding.calculateRightPadding(it) } / 2
    val right = besideMiddle.value
    val down = (padding.calculateTopPadding() - padding.calculateBottomPadding()).value / 2
    val tilt = Math.toRadians(minOf(view.tilt, maxTiltAt(view.zoom)).toDouble())
    val towardsEye = down / cos(tilt)
    val bearing = Math.toRadians(view.bearing.toDouble())
    return Offset(
        x = (right * cos(bearing) - towardsEye * sin(bearing)).toFloat(),
        y = (right * sin(bearing) + towardsEye * cos(bearing)).toFloat()
    )
}

/** The SDK lowers a larger tilt to this one (its reference, `CameraPosition.Builder.tilt`). */
private fun maxTiltAt(zoom: Float): Float = when {
    zoom <= 10f -> 30f
    zoom <= 14f -> 30f + (zoom - 10f) / 4f * 15f
    zoom <= 15.5f -> 45f + (zoom - 14f) / 1.5f * 22.5f
    else -> 67.5f
}

/** How far under the middle of the free part the flat map shows its target; 0 where its padding can put it there. */
private fun TrackingMapLayout.targetBelowFreeMiddle(): Dp {
    val shown = paddingAt(tilt = 0f, LayoutDirection.Ltr).calculateTopPadding() - logoBottom
    return (shown - (padding.calculateTopPadding() - padding.calculateBottomPadding())) / 2
}

/** The part of the map's height above the location in 3D, from `design/tracking/index.html`. */
private const val TILTED_LOCATION_HEIGHT = 0.68f
private val TILTED_LOCATION_MARGIN = 40.dp

/** Less than a pixel: the map is asked for exactly the position it is to show. */
private const val NO_CORRECTION_DP = 0.1f

/** Between a whole path and the edges of the free part, less where large text leaves little. */
private val FIT_MARGIN = 64.dp

/** The closest the SDK shows, for a path that has not left its first point. */
private const val MAX_FIT_ZOOM = 21.0
