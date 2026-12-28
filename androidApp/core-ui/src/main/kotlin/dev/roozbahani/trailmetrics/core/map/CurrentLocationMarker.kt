package dev.roozbahani.trailmetrics.core.map

import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import com.google.android.gms.maps.model.LatLng
import com.google.maps.android.compose.Marker
import com.google.maps.android.compose.rememberUpdatedMarkerState
import dev.roozbahani.trailmetrics.core.designsystem.theme.MapOutlineWhite
import dev.roozbahani.trailmetrics.core.designsystem.theme.trailColors
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import kotlin.math.ceil

/**
 * The live location: a dot, or with [isArrow] an arrow that lies on the map and points along [heading] (degrees
 * clockwise from north; north while it is null), however the map is turned. A tap on it does nothing.
 */
@Composable
fun CurrentLocationMarker(coordinates: Coordinates, isArrow: Boolean = false, heading: Double? = null) {
    val color = MaterialTheme.trailColors.location
    Marker(
        state = rememberUpdatedMarkerState(
            position = LatLng(coordinates.latitude, coordinates.longitude)
        ),
        anchor = if (isArrow) ArrowAnchor else Offset(0.5f, 0.5f),
        flat = isArrow,
        icon = rememberMarkerIcon(if (isArrow) LocationArrowSize else LocationDotSize, color, isArrow) {
            if (isArrow) drawLocationArrow(color) else drawLocationDot(color)
        },
        rotation = if (isArrow) (heading ?: 0.0).toFloat() else 0f,
        // Handled, so the SDK does not move the camera to the marker.
        onClick = { true }
    )
}

private fun DrawScope.drawLocationDot(color: Color) {
    // Whole pixels, so that the outline is as sharp and as wide on every density.
    val outlineWidth = ceil(DotOutlineWidth.toPx())
    drawCircle(color)
    drawCircle(MapOutlineWhite, radius = (size.minDimension - outlineWidth) / 2, style = Stroke(outlineWidth))
}

/** The arrow of `design/tracking/index.html`, pointing up; the location is at [ArrowAnchor] of it. */
internal fun DrawScope.drawLocationArrow(color: Color) {
    val unit = size.width / ARROW_WIDTH
    val x = ARROW_CENTER_X * unit
    val y = ARROW_CENTER_Y * unit
    val arrow = Path().apply {
        moveTo(x, y - 22 * unit)
        lineTo(x + 15 * unit, y + 16 * unit)
        lineTo(x, y + 8 * unit)
        lineTo(x - 15 * unit, y + 16 * unit)
        close()
    }
    drawPath(path = arrow, color = color)
    drawPath(path = arrow, color = MapOutlineWhite, style = Stroke(width = 3 * unit, join = StrokeJoin.Round))
}

private val LocationDotSize = DpSize(20.dp, 20.dp)
private val DotOutlineWidth = 3.dp

private const val ARROW_WIDTH = 36f
private const val ARROW_HEIGHT = 44f
private const val ARROW_CENTER_X = 18f
private const val ARROW_CENTER_Y = 25f
private val ArrowAnchor = Offset(ARROW_CENTER_X / ARROW_WIDTH, ARROW_CENTER_Y / ARROW_HEIGHT)
internal val LocationArrowSize = DpSize(ARROW_WIDTH.dp, ARROW_HEIGHT.dp)
