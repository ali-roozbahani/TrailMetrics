package dev.roozbahani.trailmetrics.core.map

import android.graphics.Bitmap
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import dev.roozbahani.trailmetrics.core.designsystem.theme.MapOutlineWhite
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import android.graphics.Color as AndroidColor

/**
 * The drawing of the location's two arrows (`design/tracking/index.html`), one pixel per dp; their place, turn and
 * colors on a map are tested with the screen that shows them.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE) // A drawing has pixels only with the native graphics.
@Config(sdk = [35])
class LocationArrowTest {

    private fun solidArrow(turn: Double, density: Float = 1f): Bitmap =
        drawMarker(SolidArrowSize, Density(density), LayoutDirection.Ltr) { drawSolidArrow(BLUE, turn) }

    /** The pixel [x] to the right of the location and [y] under it. */
    private fun Bitmap.at(x: Int, y: Int) = getPixel(SOLID_X + x, SOLID_Y + y)

    private fun assertColor(expected: Color, actual: Int, message: String) {
        val wanted = expected.toArgb()
        val channels: List<(Int) -> Int> =
            listOf(AndroidColor::alpha, AndroidColor::red, AndroidColor::green, AndroidColor::blue)
        assertTrue(
            channels.all { abs(it(wanted) - it(actual)) <= 2 },
            "$message: expected ${Integer.toHexString(wanted)}, actual ${Integer.toHexString(actual)}"
        )
    }

    @Test
    fun `the flat arrow points up, with a white outline and a notch at its bottom`() {
        val bitmap = drawMarker(FlatArrowSize, Density(4f), LayoutDirection.Ltr) { drawFlatArrow(BLUE) }
        // At its full size a unit of the page is 0.68 / 0.75 dp.
        val unit = 4 * 0.68f / 0.75f
        fun pixel(x: Float, y: Float) = bitmap.getPixel(((19 + x) * unit).roundToInt(), ((26 + y) * unit).roundToInt())

        assertEquals(138 to 167, bitmap.width to bitmap.height)
        assertEquals(BLUE.toArgb(), pixel(x = 0f, y = 0f), "the location")
        assertEquals(MapOutlineWhite.toArgb(), pixel(x = 0f, y = -22f), "the tip")
        assertEquals(MapOutlineWhite.toArgb(), pixel(x = 0f, y = 9f), "the notch")
        assertEquals(MapOutlineWhite.toArgb(), pixel(x = 16f, y = 17f), "the right corner")
        assertEquals(0, pixel(x = 0f, y = 16f), "under the notch")
        assertEquals(0, pixel(x = -13f, y = -15f), "beside the tip")
    }

    @Test
    fun `the arrow is 29 wide and 35 long at its full size, and 22 and 26 at zoom 15`() {
        for ((zoom, width, length) in listOf(Triple(17f, 29f, 35f), Triple(15f, 22f, 26f))) {
            val unit = FlatArrowSize.width.value * arrowScale(zoom) / 38
            // Its outline follows its edge, half of it outside.
            assertEquals(width, 32 * unit, 0.5f)
            assertEquals(length, 39 * unit, 0.6f)
        }
    }

    @Test
    fun `the size follows the zoom between six tenths and the full size`() {
        val scales = listOf(2f, 13.8f, 14f, 15f, 16f, 17f, 17.5f, 21f).map(::arrowScale)

        assertEquals(listOf(0.6f, 0.6f, 0.625f, 0.75f, 0.875f, 1f, 1f, 1f), scales)
        val steps = (1300..1800).map { arrowScale(it / 100f) }.distinct()
        assertEquals(17, steps.size, "the images from the smallest to the full size: $steps")
    }

    @Test
    fun `the solid arrow has two shaded faces, a white outline, walls and a shadow`() {
        val arrow = solidArrow(turn = 0.0, density = 8f)
        fun dp(x: Float, y: Float) = arrow.getPixel(((SOLID_X + x) * 8).roundToInt(), ((SOLID_Y + y) * 8).roundToInt())

        assertColor(Color.White.copy(alpha = 0.28f).compositeOver(BLUE), dp(-4f, 0f), "the left face")
        assertColor(Color.Black.copy(alpha = 0.16f).compositeOver(BLUE), dp(4f, 0f), "the right face")
        assertColor(MapOutlineWhite, dp(0f, 10.6f), "the outline at the notch")
        assertColor(Color(BLUE.red * 0.6f, BLUE.green * 0.6f, BLUE.blue * 0.6f), dp(0f, 13f), "the wall")
        assertColor(Color.Black.copy(alpha = 0.22f), dp(0f, 16.2f), "the shadow")
        assertEquals(0, dp(0f, 18f), "under the shadow")
    }

    @Test
    fun `the solid arrow points along its turn on the tilted ground`() {
        assertColor(MapOutlineWhite, solidArrow(turn = 0.0).at(0, -27), "the tip, away from the eye")
        assertColor(MapOutlineWhite, solidArrow(turn = 90.0).at(28, 0), "the tip, to the right")
        assertColor(MapOutlineWhite, solidArrow(turn = 270.0).at(-29, 0), "the tip, to the left")
        assertColor(MapOutlineWhite, solidArrow(turn = 180.0).at(0, 28), "the tip, towards the eye")
    }

    @Test
    fun `the solid arrow is inside its image at every turn, over the location`() {
        for (turn in 0 until 360 step 2) {
            val arrow = solidArrow(turn.toDouble())
            val (right, bottom) = arrow.width - 1 to arrow.height - 1
            val edges = (0..right).flatMap { listOf(arrow.getPixel(it, 0), arrow.getPixel(it, bottom)) } +
                (0..bottom).flatMap { listOf(arrow.getPixel(0, it), arrow.getPixel(right, it)) }
            assertTrue(edges.all { it == 0 }, "nothing is cut off at $turn degrees")
            assertEquals(255, AndroidColor.alpha(arrow.at(0, 0)), "at $turn degrees")
        }
    }

    @Test
    fun `an image stands for the turns of about 2 degrees, the short way round`() {
        assertEquals(0, solidArrowTurn(direction = 90.0, mapBearing = 90.0))
        assertEquals(0, solidArrowTurn(direction = 90.9, mapBearing = 90.0))
        assertEquals(0, solidArrowTurn(direction = 0.0, mapBearing = 359.5))
        assertEquals(20, solidArrowTurn(direction = 10.0, mapBearing = 350.0))
        assertEquals(340, solidArrowTurn(direction = 350.0, mapBearing = 10.0))
        assertEquals(0, solidArrowTurn(direction = 720.4, mapBearing = 0.0), "a turn that went round twice")
    }

    private companion object {
        val BLUE = Color(red = 26, green = 115, blue = 232)

        /** The location in the image of the solid arrow. */
        const val SOLID_X = 32
        const val SOLID_Y = 29
    }
}
