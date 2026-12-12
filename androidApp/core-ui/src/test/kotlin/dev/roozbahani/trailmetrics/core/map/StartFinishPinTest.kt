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
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import kotlin.math.roundToInt
import kotlin.test.assertEquals

/** The drawing of the start and finish pin; its colors on a map are tested with the screens that show one. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE) // A drawing has pixels only with the native graphics.
@Config(sdk = [35], qualifiers = "mdpi") // One pixel per dp.
class StartFinishPinTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    @Test
    fun `the pin is filled from its head to its tip, with the dot in the head and nothing beside the tip`() {
        composeRule.setContent {
            Box(Modifier.testTag(PIN)) { StartFinishPin(color = Color.Blue, dotColor = Color.Yellow) }
        }
        val pin = composeRule.onNodeWithTag(PIN).assertWidthIsEqualTo(27.dp).assertHeightIsEqualTo(43.dp)
        val bounds = pin.fetchSemanticsNode().boundsInWindow
        val view = composeRule.activity.window.decorView
        val window = Bitmap.createBitmap(view.width, view.height, Bitmap.Config.ARGB_8888)
        composeRule.runOnUiThread { view.draw(Canvas(window)) }
        fun pixel(x: Int, y: Int) = window.getPixel(bounds.left.roundToInt() + x, bounds.top.roundToInt() + y)

        assertEquals(Color.Blue.toArgb(), pixel(x = 13, y = 2), "the head")
        assertEquals(Color.Blue.toArgb(), pixel(x = 2, y = 13), "the side of the head")
        assertEquals(Color.Yellow.toArgb(), pixel(x = 13, y = 13), "the dot")
        assertEquals(Color.Blue.toArgb(), pixel(x = 13, y = 36), "the stem")
        assertEquals(pixel(x = 0, y = 0), pixel(x = 2, y = 40), "beside the tip")
        assertEquals(pixel(x = 0, y = 0), pixel(x = 25, y = 40), "beside the tip")
    }

    private companion object {
        const val PIN = "pin"
    }
}
