package dev.roozbahani.trailmetrics.feature.route

import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.toOffset
import com.google.android.gms.maps.model.Dash
import com.google.android.gms.maps.model.Gap
import com.google.android.gms.maps.model.LatLng
import com.google.maps.android.compose.Marker
import com.google.maps.android.compose.Polyline
import com.google.maps.android.compose.rememberUpdatedMarkerState
import dev.roozbahani.trailmetrics.core.designsystem.theme.MapOutlineWhite
import dev.roozbahani.trailmetrics.core.designsystem.theme.trailColors
import dev.roozbahani.trailmetrics.core.map.rememberMarkerIcon
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.RoutePoint
import kotlin.math.roundToInt

// The Route map's own overlays (design/route/spec.md, "Layout (both platforms)", map overlays). They are not core-ui's
// line, which Tracking and Details draw in their own width (D3 of docs/epics/route-redesign.md).

/** The dashed straight line of a plan with no route: `on-surface-variant`, 3 dp wide, 7 dp on and 7 dp off. */
@Composable
internal fun RoutePreviewLine(points: List<Coordinates>) {
    val density = LocalDensity.current
    val dashPx = with(density) { PREVIEW_DASH.toPx() }
    Polyline(
        points = remember(points) { points.map { LatLng(it.latitude, it.longitude) } },
        color = MaterialTheme.colorScheme.onSurfaceVariant,
        width = with(density) { PREVIEW_WIDTH.toPx() },
        pattern = remember(dashPx) { listOf(Dash(dashPx), Gap(dashPx)) }
    )
}

/** The generated route: a solid line in `primary`, 6 dp wide. */
@Composable
internal fun RouteLine(points: List<Coordinates>) {
    Polyline(
        points = remember(points) { points.map { LatLng(it.latitude, it.longitude) } },
        color = MaterialTheme.colorScheme.primary,
        width = with(LocalDensity.current) { ROUTE_WIDTH.toPx() }
    )
}

/**
 * The pin of the waypoint numbered [number]; a tap on it calls [onClick]. The pin is a bitmap, which TalkBack
 * cannot read: the Maps SDK (play-services-maps 20.0.0) builds the marker's accessibility
 * node from its title and snippet, not from contentDescription, so both carry [description]. No info window opens: the
 * click returns true.
 */
@Composable
internal fun WaypointMarker(point: RoutePoint, number: Int, description: String, onClick: () -> Unit) {
    val color = MaterialTheme.trailColors.waypoint
    val numberText = stringResource(R.string.waypoint_pin_number, number)
    val numberStyle = MaterialTheme.typography.labelLarge.copy(color = MapOutlineWhite, fontWeight = FontWeight.Bold)
    val textMeasurer = rememberTextMeasurer()
    val icon = rememberMarkerIcon(PinSize, color, numberText, numberStyle, textMeasurer) {
        drawWaypointPin(color)
        drawInPinHead(textMeasurer, numberText, numberStyle)
    }
    Marker(
        state = rememberUpdatedMarkerState(position = LatLng(point.coordinates.latitude, point.coordinates.longitude)),
        contentDescription = description,
        icon = icon,
        title = description,
        onClick = {
            onClick()
            true
        }
    )
}

/**
 * A pin in `waypoint` with a white outline, in the shape of the design's pin (36 by 44), centered in a square of
 * [PIN_HIT_AREA]: the marker's bitmap is its hit area, which is then at least 44 dp each way. The tip is at the bottom
 * center, where the SDK anchors a marker by default.
 */
private fun DrawScope.drawWaypointPin(color: Color) {
    val unit = size.height / PIN_VIEWBOX_HEIGHT
    val left = (size.width - PIN_VIEWBOX_WIDTH * unit) / 2
    fun point(x: Float, y: Float) = Offset(left + x * unit, y * unit)
    val head = point(PIN_HEAD_X, PIN_HEAD_Y)
    val tip = point(PIN_HEAD_X, PIN_TIP_Y)
    val outline = Path().apply {
        moveTo(tip.x, tip.y)
        point(PIN_SIDE_LEFT_X, PIN_SIDE_Y).let { side ->
            cubicTo(tip.x, tip.y, side.x, side.y, side.x, head.y)
        }
        arcTo(
            rect = Rect(center = head, radius = PIN_HEAD_RADIUS * unit),
            startAngleDegrees = 180f,
            sweepAngleDegrees = 180f,
            forceMoveTo = false
        )
        point(PIN_SIDE_RIGHT_X, PIN_SIDE_Y).let { side ->
            cubicTo(side.x, side.y, tip.x, tip.y, tip.x, tip.y)
        }
        close()
    }
    drawPath(path = outline, color = color)
    drawPath(
        path = outline,
        color = MapOutlineWhite,
        style = Stroke(width = PIN_OUTLINE_WIDTH * unit, join = StrokeJoin.Round)
    )
}

/** [text] in the middle of the pin's head, no wider or higher than the head. */
private fun DrawScope.drawInPinHead(textMeasurer: TextMeasurer, text: String, style: TextStyle) {
    val diameter = PIN_HEAD_DIAMETER.roundToPx()
    val layout = textMeasurer.measure(
        text = text,
        style = style,
        constraints = Constraints(maxWidth = diameter, maxHeight = diameter)
    )
    val head = IntOffset(x = (size.width.roundToInt() - diameter) / 2, y = PIN_HEAD_TOP.roundToPx())
    val inHead = Alignment.Center.align(layout.size, IntSize(diameter, diameter), layoutDirection)
    drawText(layout, topLeft = (head + inHead).toOffset())
}

private val PREVIEW_WIDTH = 3.dp
private val PREVIEW_DASH = 7.dp
private val ROUTE_WIDTH = 6.dp
private val PIN_HIT_AREA = 44.dp
private val PinSize = DpSize(PIN_HIT_AREA, PIN_HIT_AREA)

// The design's pin (design/route/index.html), in its 36 by 44 viewBox: "M18 42 C18 42 4 27 4 17 a14 14 0 0 1 28 0
// c0 10 -14 25 -14 25 z", outlined 2 wide.
private const val PIN_VIEWBOX_WIDTH = 36f
private const val PIN_VIEWBOX_HEIGHT = 44f
private const val PIN_HEAD_X = 18f
private const val PIN_HEAD_Y = 17f
private const val PIN_HEAD_RADIUS = 14f
private const val PIN_TIP_Y = 42f
private const val PIN_SIDE_LEFT_X = 4f
private const val PIN_SIDE_RIGHT_X = 32f
private const val PIN_SIDE_Y = 27f
private const val PIN_OUTLINE_WIDTH = 2f
private val PIN_HEAD_TOP = 3.dp
private val PIN_HEAD_DIAMETER = 28.dp
