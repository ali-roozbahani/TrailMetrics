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

    private fun solidArrow(turn: Double): Bitmap =
        drawMarker(SolidArrowSize, Density(1f), LayoutDirection.Ltr) { drawSolidArrow(BLUE, turn) }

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
        val bitmap = drawMarker(FlatArrowSize, Density(1f), LayoutDirection.Ltr) { drawFlatArrow(BLUE) }
        fun pixel(x: Int, y: Int) = bitmap.getPixel(x, y)

        assertEquals(36 to 44, bitmap.width to bitmap.height)
        assertEquals(BLUE.toArgb(), pixel(x = 18, y = 25), "the location")
        assertEquals(MapOutlineWhite.toArgb(), pixel(x = 18, y = 3), "the tip")
        assertEquals(MapOutlineWhite.toArgb(), pixel(x = 18, y = 34), "the notch")
        assertEquals(MapOutlineWhite.toArgb(), pixel(x = 33, y = 41), "the right corner")
        assertEquals(0, pixel(x = 18, y = 41), "under the notch")
        assertEquals(0, pixel(x = 5, y = 10), "beside the tip")
    }

    @Test
    fun `the solid arrow has two shaded faces, a white outline, walls and a shadow`() {
        val arrow = solidArrow(turn = 0.0)

        assertColor(Color.White.copy(alpha = 0.28f).compositeOver(BLUE), arrow.at(-6, 0), "the left face")
        assertColor(Color.Black.copy(alpha = 0.16f).compositeOver(BLUE), arrow.at(6, 0), "the right face")
        assertColor(MapOutlineWhite, arrow.at(0, 17), "the outline at the notch")
        assertColor(Color(BLUE.red * 0.6f, BLUE.green * 0.6f, BLUE.blue * 0.6f), arrow.at(0, 21), "the wall")
        assertColor(Color.Black.copy(alpha = 0.22f), arrow.at(0, 25), "the shadow")
        assertEquals(0, arrow.at(0, 30), "under the shadow")
    }

    @Test
    fun `the solid arrow points along its turn on the tilted ground`() {
        assertColor(MapOutlineWhite, solidArrow(turn = 0.0).at(0, -41), "the tip, away from the eye")
        assertColor(MapOutlineWhite, solidArrow(turn = 90.0).at(44, 0), "the tip, to the right")
        assertColor(MapOutlineWhite, solidArrow(turn = 270.0).at(-45, 0), "the tip, to the left")
        assertColor(MapOutlineWhite, solidArrow(turn = 180.0).at(0, 45), "the tip, towards the eye")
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
        const val SOLID_X = 48
        const val SOLID_Y = 44
    }
}
