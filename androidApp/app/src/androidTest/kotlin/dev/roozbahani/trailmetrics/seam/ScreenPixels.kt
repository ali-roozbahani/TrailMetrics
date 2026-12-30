package dev.roozbahani.trailmetrics.seam

import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.PointF
import android.graphics.Rect
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** A color of design/tokens.json. */
@JvmInline
value class TokenColor(val argb: Int) {
    override fun toString(): String = "#%06x".format(argb and RGB_MASK)

    companion object {
        /** `primary`, the route line's color (design/route/spec.md, "Layout (both platforms)", map overlays). */
        fun primary(dark: Boolean) = TokenColor(Color.parseColor(if (dark) "#88d982" else "#1b6d24"))

        /** `waypoint`, the numbered pins' fill, the same in both themes. */
        val waypoint = TokenColor(Color.parseColor("#c62828"))

        /** `location`, the arrow of the live location (design/tracking/spec.md). */
        fun location(dark: Boolean) = TokenColor(Color.parseColor(if (dark) "#4f93fa" else "#1a73e8"))

        private const val RGB_MASK = 0xffffff
    }

    /** The color under [share] of [other], as the 3D arrow's faces are shaded. */
    fun under(other: Int, share: Float): TokenColor {
        fun mix(channel: (Int) -> Int) = (channel(argb) * (1 - share) + channel(other) * share).roundToInt()
        return TokenColor(Color.rgb(mix(Color::red), mix(Color::green), mix(Color::blue)))
    }
}

/** A pin, or the location's arrow, found in a screenshot, in dp: the bounds of its fill, and its center of mass. */
data class FoundPin(
    val minX: Int,
    val maxX: Int,
    val minY: Int,
    val maxY: Int,
    val cells: Int,
    val center: PointF
) {
    /** The pin's tip, where the marker's point is: the bottom centre of its fill (the white outline is under it). */
    val tip: PointF get() = PointF((minX + maxX) / 2f, maxY + 1f)

    override fun toString(): String = "pin x $minX-$maxX y $minY-$maxY ($cells dp²)"
}

/**
 * The pixels of a screenshot, read by the screenshot classes of the design specs: whether the picture has settled, and
 * where the pins, the route line and a color are. [density] is pixels per dp; rectangles and points are in pixels
 * unless a name says dp.
 */
class ScreenPixels(bitmap: Bitmap, private val density: Float) {
    val width: Int = bitmap.width
    val height: Int = bitmap.height
    private val pixels = IntArray(width * height).also { readable(bitmap).getPixels(it, 0, width, 0, 0, width, height) }

    /** Whether the pixels inside [area] are the same in both pictures. */
    fun isSame(other: ScreenPixels, area: Rect): Boolean {
        if (other.width != width || other.height != height) return false
        val left = area.left.coerceIn(0, width)
        val right = area.right.coerceIn(left, width)
        for (row in area.top.coerceIn(0, height) until area.bottom.coerceIn(0, height)) {
            for (column in left until right) {
                if (pixels[row * width + column] != other.pixels[row * width + column]) return false
            }
        }
        return true
    }

    /**
     * The numbered pins above [bottomPx]: the areas of `waypoint` color, read on a grid of one dp, joined by their
     * edges, of a pin's size (its head is 28 dp wide, the whole pin about 40 dp tall); smaller red marks of the map's
     * own (its place icons) are left out.
     */
    fun waypointPins(bottomPx: Int): List<FoundPin> {
        val columns = (width / density).toInt()
        val rows = (min(bottomPx, height) / density).toInt()
        if (columns <= 0 || rows <= 0) return emptyList()
        return areas(listOf(TokenColor.waypoint), PIN_TOLERANCE, columns, rows).filter { pin ->
            pin.maxX - pin.minX + 1 in PIN_WIDTH_DP &&
                pin.maxY - pin.minY + 1 in PIN_HEIGHT_DP &&
                pin.cells >= PIN_MIN_CELLS
        }
    }

    /**
     * The share of the samples along the segment from [start] to [end] (dp), between a quarter and three quarters of
     * its length, that have [color] within [radiusDp]: the pins at its ends are left out.
     */
    fun coverage(color: TokenColor, start: PointF, end: PointF, radiusDp: Float = 4f): Double {
        val hits = (0 until SAMPLES).count { index ->
            val fraction = FIRST_SAMPLE + (LAST_SAMPLE - FIRST_SAMPLE) * index / (SAMPLES - 1)
            hasColor(
                color,
                (start.x + (end.x - start.x) * fraction) * density,
                (start.y + (end.y - start.y) * fraction) * density,
                radiusDp * density
            )
        }
        return hits.toDouble() / SAMPLES
    }

    /**
     * The location's arrow inside its white outline, the flat one of 2D or the shaded faces of the 3D one; null when it
     * is not on the screen. Its center is within 3 dp of the location.
     */
    fun locationShape(dark: Boolean): FoundPin? {
        val flat = TokenColor.location(dark)
        val faces = listOf(flat.under(Color.WHITE, LEFT_FACE_SHARE), flat.under(Color.BLACK, RIGHT_FACE_SHARE))
        return areas(faces + flat, LINE_TOLERANCE, (width / density).toInt(), (height / density).toInt())
            .maxByOrNull { it.cells }
            ?.takeIf { it.cells >= LOCATION_MIN_CELLS }
    }

    /** The areas of any of [colors], read on a grid of one dp from the top left corner and joined by their edges. */
    private fun areas(colors: List<TokenColor>, tolerance: Int, columns: Int, rows: Int): List<FoundPin> {
        val mask = BooleanArray(columns * rows) { cell ->
            val column = ((cell % columns + HALF) * density).toInt()
            val row = ((cell / columns + HALF) * density).toInt()
            colors.any { matches(column, row, it, tolerance) }
        }
        val seen = BooleanArray(mask.size)
        return mask.indices.mapNotNull { start ->
            if (mask[start] && !seen[start]) connectedArea(start, mask, seen, columns, rows) else null
        }
    }

    /** The share of the pixels inside [area] that have [color], from 0 to 1. */
    fun share(color: TokenColor, area: Rect): Double {
        val rows = area.top.coerceIn(0, height) until area.bottom.coerceIn(0, height)
        val columns = area.left.coerceIn(0, width) until area.right.coerceIn(0, width)
        val hits = rows.sumOf { row -> columns.count { column -> matches(column, row, color, SHARE_TOLERANCE) } }
        return hits.toDouble() / (rows.count() * columns.count()).coerceAtLeast(1)
    }

    private fun hasColor(color: TokenColor, centerX: Float, centerY: Float, radius: Float): Boolean {
        val reach = radius.toInt()
        for (row in centerY.toInt() - reach..centerY.toInt() + reach) {
            for (column in centerX.toInt() - reach..centerX.toInt() + reach) {
                if (matches(column, row, color, LINE_TOLERANCE)) return true
            }
        }
        return false
    }

    private fun matches(column: Int, row: Int, color: TokenColor, tolerance: Int): Boolean {
        if (column !in 0 until width || row !in 0 until height) return false
        val pixel = pixels[row * width + column]
        return abs(Color.red(pixel) - Color.red(color.argb)) <= tolerance &&
            abs(Color.green(pixel) - Color.green(color.argb)) <= tolerance &&
            abs(Color.blue(pixel) - Color.blue(color.argb)) <= tolerance
    }

    private companion object {
        const val HALF = 0.5f
        const val PIN_TOLERANCE = 40
        const val LINE_TOLERANCE = 28
        const val SHARE_TOLERANCE = 2
        const val PIN_MIN_CELLS = 200

        /** `core-ui`'s `LocationArrow.kt`: how much white and black lies on the 3D arrow's faces. */
        const val LEFT_FACE_SHARE = 0.28f
        const val RIGHT_FACE_SHARE = 0.16f

        /** The smaller arrow, the flat one, has some 130 inside its outline at zoom 15. */
        const val LOCATION_MIN_CELLS = 60
        val PIN_WIDTH_DP = 16..44
        val PIN_HEIGHT_DP = 24..52
        const val SAMPLES = 11
        const val FIRST_SAMPLE = 0.25f
        const val LAST_SAMPLE = 0.75f

        /** A hardware bitmap (what a screenshot may be) cannot be read pixel by pixel: a software copy can. */
        fun readable(bitmap: Bitmap): Bitmap =
            if (bitmap.config == Bitmap.Config.ARGB_8888) bitmap else bitmap.copy(Bitmap.Config.ARGB_8888, false)

        fun connectedArea(start: Int, mask: BooleanArray, seen: BooleanArray, columns: Int, rows: Int): FoundPin {
            var minX = start % columns
            var maxX = minX
            var minY = start / columns
            var maxY = minY
            var cells = 0
            var (sumX, sumY) = 0L to 0L
            val stack = ArrayDeque<Int>().apply { addLast(start) }
            seen[start] = true
            while (stack.isNotEmpty()) {
                val cell = stack.removeLast()
                val column = cell % columns
                val row = cell / columns
                cells++
                sumX += column
                sumY += row
                minX = min(minX, column)
                maxX = max(maxX, column)
                minY = min(minY, row)
                maxY = max(maxY, row)
                listOfNotNull(
                    (cell - 1).takeIf { column > 0 },
                    (cell + 1).takeIf { column < columns - 1 },
                    (cell - columns).takeIf { row > 0 },
                    (cell + columns).takeIf { row < rows - 1 }
                ).filter { mask[it] && !seen[it] }.forEach {
                    seen[it] = true
                    stack.addLast(it)
                }
            }
            val center = PointF(sumX.toFloat() / cells + HALF, sumY.toFloat() / cells + HALF)
            return FoundPin(minX, maxX, minY, maxY, cells, center)
        }
    }
}
