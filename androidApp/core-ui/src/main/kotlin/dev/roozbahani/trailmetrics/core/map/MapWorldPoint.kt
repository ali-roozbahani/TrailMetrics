package dev.roozbahani.trailmetrics.core.map

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.unit.Density
import com.google.android.gms.maps.model.LatLng
import kotlin.math.PI
import kotlin.math.atan
import kotlin.math.ln
import kotlin.math.pow
import kotlin.math.sinh
import kotlin.math.tan

/** A point of the map's square Mercator world: 0 to 1 from west to east ([x]) and from north to south ([y]). */
data class MapWorldPoint(val x: Double, val y: Double) {

    /** The point [offset] pixels away on a map at [zoom]. */
    fun movedBy(offset: Offset, zoom: Float, density: Density): MapWorldPoint {
        val worldSize = MAP_WORLD_SIZE_DP * density.density * 2.0.pow(zoom.toDouble())
        return MapWorldPoint(x + offset.x / worldSize, y + offset.y / worldSize)
    }

    /** A point past the date line comes back into the range of a longitude. */
    fun toLatLng() = LatLng(
        Math.toDegrees(atan(sinh(2 * PI * (HALF - y)))),
        (x - HALF) * FULL_CIRCLE
    )
}

fun LatLng.toMapWorldPoint() = MapWorldPoint(
    x = longitude / FULL_CIRCLE + HALF,
    y = HALF - ln(tan(PI / 4 + Math.toRadians(latitude) / 2)) / (2 * PI)
)

/** The Maps SDK draws the whole world this wide, in dp, at zoom 0, and twice as wide at each next zoom. */
const val MAP_WORLD_SIZE_DP = 256

private const val FULL_CIRCLE = 360.0
private const val HALF = 0.5
