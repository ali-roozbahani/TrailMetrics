package dev.roozbahani.trailmetrics.core.map

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import dev.roozbahani.trailmetrics.core.designsystem.theme.MapOutlineWhite
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import kotlin.test.assertEquals

/** The drawing of the arrow of the 3D view; its colors on a map are tested with the screens that show one. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE) // A drawing has pixels only with the native graphics.
@Config(sdk = [35])
class LocationArrowTest {

    @Test
    fun `the arrow points up, with a white outline and a notch at its bottom`() {
        val bitmap = drawMarker(LocationArrowSize, Density(1f), LayoutDirection.Ltr) {
            drawLocationArrow(color = Color.Blue)
        }.asAndroidBitmap()
        fun pixel(x: Int, y: Int) = bitmap.getPixel(x, y)

        assertEquals(36 to 44, bitmap.width to bitmap.height)
        assertEquals(Color.Blue.toArgb(), pixel(x = 18, y = 25), "the location")
        assertEquals(MapOutlineWhite.toArgb(), pixel(x = 18, y = 3), "the tip")
        assertEquals(MapOutlineWhite.toArgb(), pixel(x = 18, y = 33), "the notch")
        assertEquals(pixel(x = 0, y = 0), pixel(x = 18, y = 40), "under the notch")
        assertEquals(pixel(x = 0, y = 0), pixel(x = 5, y = 10), "beside the tip")
    }
}
