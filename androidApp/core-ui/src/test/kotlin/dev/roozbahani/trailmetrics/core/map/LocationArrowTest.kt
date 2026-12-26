package dev.roozbahani.trailmetrics.core.map

import android.graphics.Bitmap
import android.graphics.Canvas
import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.Box
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.assertHeightIsEqualTo
import androidx.compose.ui.test.assertWidthIsEqualTo
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.unit.dp
import dev.roozbahani.trailmetrics.core.designsystem.theme.MapOutlineWhite
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import kotlin.math.roundToInt
import kotlin.test.assertEquals

/** The drawing of the arrow of the 3D view; its colors on a map are tested with the screens that show one. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE) // A drawing has pixels only with the native graphics.
@Config(sdk = [35], qualifiers = "mdpi") // One pixel per dp.
class LocationArrowTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    @Test
    fun `the arrow points up, with a white outline and a notch at its bottom`() {
        composeRule.setContent {
            Box(Modifier.testTag(ARROW)) { LocationArrow(color = Color.Blue) }
        }
        val arrow = composeRule.onNodeWithTag(ARROW).assertWidthIsEqualTo(36.dp).assertHeightIsEqualTo(44.dp)
        val bounds = arrow.fetchSemanticsNode().boundsInWindow
        val view = composeRule.activity.window.decorView
        val window = Bitmap.createBitmap(view.width, view.height, Bitmap.Config.ARGB_8888)
        composeRule.runOnUiThread { view.draw(Canvas(window)) }
        fun pixel(x: Int, y: Int) = window.getPixel(bounds.left.roundToInt() + x, bounds.top.roundToInt() + y)

        assertEquals(Color.Blue.toArgb(), pixel(x = 18, y = 25), "the location")
        assertEquals(MapOutlineWhite.toArgb(), pixel(x = 18, y = 3), "the tip")
        assertEquals(MapOutlineWhite.toArgb(), pixel(x = 18, y = 33), "the notch")
        assertEquals(pixel(x = 0, y = 0), pixel(x = 18, y = 40), "under the notch")
        assertEquals(pixel(x = 0, y = 0), pixel(x = 5, y = 10), "beside the tip")
    }

    private companion object {
        const val ARROW = "arrow"
    }
}
