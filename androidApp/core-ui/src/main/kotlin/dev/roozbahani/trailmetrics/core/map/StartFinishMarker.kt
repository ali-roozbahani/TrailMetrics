package dev.roozbahani.trailmetrics.core.map

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.size
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.unit.dp
import com.google.android.gms.maps.model.LatLng
import com.google.maps.android.compose.MarkerComposable
import com.google.maps.android.compose.rememberUpdatedMarkerState
import dev.roozbahani.trailmetrics.domain.model.Coordinates

/** With [ignoresTap] a tap on the pin does nothing: no info window with [title], and the camera stays. */
@Composable
fun StartFinishMarker(coordinates: Coordinates, title: String, ignoresTap: Boolean = false) {
    val color = MaterialTheme.colorScheme.primary
    val dotColor = MaterialTheme.colorScheme.onPrimary
    // The colors are keys: maps-compose draws the content to a bitmap once and again only when a key changes.
    MarkerComposable(
        color,
        dotColor,
        state = rememberUpdatedMarkerState(
            position = LatLng(
                coordinates.latitude,
                coordinates.longitude
            )
        ),
        title = title,
        // True: the tap is handled, so the SDK does nothing more with it.
        onClick = { ignoresTap }
    ) {
        StartFinishPin(color = color, dotColor = dotColor)
    }
}

/**
 * A pin in the shape and size of the SDK's default marker, with its tip at the bottom center. The default marker itself
 * takes only a hue, so it cannot show a color of the theme.
 */
@Composable
internal fun StartFinishPin(color: Color, dotColor: Color) {
    Canvas(modifier = Modifier.size(width = PIN_WIDTH.dp, height = PIN_HEIGHT.dp)) {
        val unit = size.width / PIN_WIDTH
        val center = Offset(x = size.width / 2, y = size.width / 2)
        val outline = Path().apply {
            moveTo(center.x, size.height)
            cubicTo(center.x - unit, 32 * unit, 0f, 24 * unit, 0f, center.y)
            arcTo(
                rect = Rect(center = center, radius = center.x),
                startAngleDegrees = 180f,
                sweepAngleDegrees = 180f,
                forceMoveTo = false
            )
            cubicTo(size.width, 24 * unit, center.x + unit, 32 * unit, center.x, size.height)
            close()
        }
        drawPath(path = outline, color = color)
        drawCircle(color = dotColor, radius = DOT_RADIUS * unit, center = center)
    }
}

private const val PIN_WIDTH = 27
private const val PIN_HEIGHT = 43
private const val DOT_RADIUS = 5
