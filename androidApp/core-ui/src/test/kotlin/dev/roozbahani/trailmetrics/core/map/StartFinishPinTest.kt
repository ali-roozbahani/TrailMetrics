package dev.roozbahani.trailmetrics.core.map

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import kotlin.test.assertEquals

/** The drawing of the start and finish pin; its colors on a map are tested with the screens that show one. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE) // A drawing has pixels only with the native graphics.
@Config(sdk = [35])
class StartFinishPinTest {

    @Test
    fun `the pin is filled from its head to its tip, with the dot in the head and nothing beside the tip`() {
        val bitmap = drawMarker(StartFinishPinSize, Density(1f), LayoutDirection.Ltr) {
            drawStartFinishPin(color = Color.Blue, dotColor = Color.Yellow)
        }.asAndroidBitmap()
        fun pixel(x: Int, y: Int) = bitmap.getPixel(x, y)

        assertEquals(27 to 43, bitmap.width to bitmap.height)
        assertEquals(Color.Blue.toArgb(), pixel(x = 13, y = 2), "the head")
        assertEquals(Color.Blue.toArgb(), pixel(x = 2, y = 13), "the side of the head")
        assertEquals(Color.Yellow.toArgb(), pixel(x = 13, y = 13), "the dot")
        assertEquals(Color.Blue.toArgb(), pixel(x = 13, y = 36), "the stem")
        assertEquals(pixel(x = 0, y = 0), pixel(x = 2, y = 40), "beside the tip")
        assertEquals(pixel(x = 0, y = 0), pixel(x = 25, y = 40), "beside the tip")
    }
}
