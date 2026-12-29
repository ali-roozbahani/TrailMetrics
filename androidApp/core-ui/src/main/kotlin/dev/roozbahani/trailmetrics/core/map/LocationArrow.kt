package dev.roozbahani.trailmetrics.core.map

import android.util.LruCache
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import com.google.android.gms.maps.model.BitmapDescriptor
import com.google.android.gms.maps.model.BitmapDescriptorFactory
import dev.roozbahani.trailmetrics.core.designsystem.theme.MapOutlineWhite
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin

// The two arrows of `design/tracking/index.html`, in its own numbers: dp around the location, x to the right, y down.

internal val FlatArrowSize = DpSize(36.dp, 44.dp)

/** Where the location is in the image, as a fraction of its size. */
internal val FlatArrowAnchor = Offset(18f / 36f, 25f / 44f)

/** Holds the solid arrow at every turn. */
internal val SolidArrowSize = DpSize(96.dp, 102.dp)
internal val SolidArrowAnchor = Offset(48f / 96f, 44f / 102f)

/** The arrow of the 2D view, pointing up. */
internal fun DrawScope.drawFlatArrow(color: Color) {
    val unit = size.width / FlatArrowSize.width.value
    val arrow = polygon(FLAT_ARROW.map { it * unit + at(FlatArrowAnchor) })
    drawPath(path = arrow, color = color)
    drawPath(path = arrow, color = MapOutlineWhite, style = roundStroke(3 * unit))
}

/**
 * The arrow of the 3D view: solid, as it looks on the tilted ground when it points [turn] degrees clockwise from the
 * way up the screen. Projected here and not by the map, which would blur an image that it tilts and enlarges.
 */
internal fun DrawScope.drawSolidArrow(color: Color, turn: Double) {
    val unit = size.width / SolidArrowSize.width.value
    val corners = SOLID_ARROW.map { it.onTiltedGround(turn) * unit + at(SolidArrowAnchor) }
    val (tip, right, notch) = corners
    val left = corners.last()
    val top = polygon(corners)
    val wall = Color(color.red * WALL_BRIGHTNESS, color.green * WALL_BRIGHTNESS, color.blue * WALL_BRIGHTNESS)

    translate(top = SHADOW_DEPTH * unit) { drawPath(top, Color.Black, alpha = 0.22f) }
    for (depth in WALL_DEPTH downTo 1) {
        translate(top = depth * unit) {
            drawPath(top, wall)
            drawPath(top, wall, style = roundStroke(2 * unit))
        }
    }
    drawPath(top, color)
    drawPath(polygon(listOf(tip, notch, left)), Color.White, alpha = 0.28f)
    drawPath(polygon(listOf(tip, notch, right)), Color.Black, alpha = 0.16f)
    drawPath(top, MapOutlineWhite, style = roundStroke(2 * unit))
}

/**
 * The images of the solid arrow by [solidArrowTurn]. A few are kept: a phone that trembles in the hand goes to and fro
 * between them, and the image is not drawn again in every frame.
 */
@Composable
internal fun rememberSolidArrowIcons(color: Color): LruCache<Int, BitmapDescriptor> {
    val density = LocalDensity.current
    val direction = LocalLayoutDirection.current
    return remember(color, density, direction) {
        object : LruCache<Int, BitmapDescriptor>(KEPT_IMAGES) {
            override fun create(turn: Int): BitmapDescriptor = BitmapDescriptorFactory.fromBitmap(
                drawMarker(SolidArrowSize, density, direction) { drawSolidArrow(color, turn.toDouble()) }
            )
        }
    }
}

/** The turn whose image stands for an arrow that points to [direction] on a map with [mapBearing]: 0 to 358. */
internal fun solidArrowTurn(direction: Double, mapBearing: Double): Int =
    ((direction - mapBearing) / TURN_STEP).roundToInt().mod(360 / TURN_STEP) * TURN_STEP

/** The page's perspective: the ground tilted by 60 degrees, seen from 700 away and from 380 above the location. */
private fun Offset.onTiltedGround(turn: Double): Offset {
    val angle = Math.toRadians(turn)
    val groundX = (x * cos(angle) - y * sin(angle)) * ENLARGED
    val groundY = (x * sin(angle) + y * cos(angle)) * ENLARGED
    val nearness = EYE_DISTANCE / (EYE_DISTANCE - groundY * sin(TILT))
    return Offset(
        x = (groundX * nearness).toFloat(),
        y = (-EYE_HEIGHT + (EYE_HEIGHT + groundY * cos(TILT)) * nearness).toFloat()
    )
}

private fun DrawScope.at(anchor: Offset) = Offset(anchor.x * size.width, anchor.y * size.height)

private fun polygon(corners: List<Offset>) = Path().apply {
    corners.forEachIndexed { index, corner ->
        if (index == 0) moveTo(corner.x, corner.y) else lineTo(corner.x, corner.y)
    }
    close()
}

private fun roundStroke(width: Float) = Stroke(width = width, join = StrokeJoin.Round)

/** Tip, right, notch, left. */
private val FLAT_ARROW = listOf(Offset(0f, -22f), Offset(16f, 17f), Offset(0f, 9f), Offset(-16f, 17f))
private val SOLID_ARROW = listOf(Offset(0f, -24f), Offset(17f, 17f), Offset(0f, 9f), Offset(-17f, 17f))

private const val ENLARGED = 1.9
private const val EYE_DISTANCE = 700.0
private const val EYE_HEIGHT = 380.0
private val TILT = Math.toRadians(60.0)
private const val WALL_BRIGHTNESS = 0.6f
private const val WALL_DEPTH = 6
private const val SHADOW_DEPTH = 10

/** Degrees; less than this is hardly seen. */
private const val TURN_STEP = 2

/** About half a megabyte each on the sharpest screens. */
private const val KEPT_IMAGES = 16
