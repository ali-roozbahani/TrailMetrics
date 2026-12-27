package dev.roozbahani.trailmetrics.core.map

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.unit.dp
import com.google.android.gms.maps.model.LatLng
import com.google.maps.android.compose.MarkerComposable
import com.google.maps.android.compose.rememberUpdatedMarkerState
import dev.roozbahani.trailmetrics.core.designsystem.theme.MapOutlineWhite
import dev.roozbahani.trailmetrics.core.designsystem.theme.trailColors
import dev.roozbahani.trailmetrics.domain.model.Coordinates

/**
 * The live location: a dot, or with [isArrow] an arrow that lies on the map and points along [heading] (degrees
 * clockwise from north; north while it is null), however the map is turned. A tap on it does nothing.
 */
@Composable
fun CurrentLocationMarker(coordinates: Coordinates, isArrow: Boolean = false, heading: Double? = null) {
    val color = MaterialTheme.trailColors.location
    // The color and the shape are keys: maps-compose draws the content to a bitmap once and again only when a key
    // changes.
    MarkerComposable(
        color,
        isArrow,
        state = rememberUpdatedMarkerState(
            position = LatLng(coordinates.latitude, coordinates.longitude)
        ),
        anchor = if (isArrow) ArrowAnchor else Offset(0.5f, 0.5f),
        flat = isArrow,
        rotation = if (isArrow) (heading ?: 0.0).toFloat() else 0f,
        // Handled, so the SDK does not move the camera to the marker.
        onClick = { true }
    ) {
        if (isArrow) {
            LocationArrow(color)
        } else {
            Box(
                modifier = Modifier
                    .size(20.dp)
                    .background(color, CircleShape)
                    .border(3.dp, MapOutlineWhite, CircleShape)
            )
        }
    }
}

/** The arrow of `design/tracking/index.html`, pointing up; the location is at [ArrowAnchor] of it. */
@Composable
internal fun LocationArrow(color: Color) {
    Canvas(modifier = Modifier.size(width = ARROW_WIDTH.dp, height = ARROW_HEIGHT.dp)) {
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
}

private const val ARROW_WIDTH = 36f
private const val ARROW_HEIGHT = 44f
private const val ARROW_CENTER_X = 18f
private const val ARROW_CENTER_Y = 25f
private val ArrowAnchor = Offset(ARROW_CENTER_X / ARROW_WIDTH, ARROW_CENTER_Y / ARROW_HEIGHT)
