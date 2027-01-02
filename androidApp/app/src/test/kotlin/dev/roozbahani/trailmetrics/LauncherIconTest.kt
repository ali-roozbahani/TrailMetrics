package dev.roozbahani.trailmetrics

import android.app.Application
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.drawable.AdaptiveIconDrawable
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.Drawable
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertNotNull

/**
 * The launcher icon of `design/app-icon/spec.md`: its layers, and their color at a few points of the 108 x 108 canvas.
 * The launcher's mask and the themed icon's colors are the system's and are not observable here.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], application = Application::class) // not TrailMetricsApplication: it would start the real Koin
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class LauncherIconTest {

    private val app = RuntimeEnvironment.getApplication()

    private val icons
        get() = listOf(app.applicationInfo.icon, R.mipmap.ic_launcher_round)
            .map { assertIs<AdaptiveIconDrawable>(app.getDrawable(it)) }

    private fun assertDrawing(layer: Drawable, dotAndPin: Int) {
        val size = CANVAS * SCALE
        val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        layer.setBounds(0, 0, size, size)
        layer.draw(Canvas(bitmap))
        fun colorAt(x: Float, y: Float) = bitmap.getPixel((x * SCALE).toInt(), (y * SCALE).toInt())

        assertEquals(dotAndPin, colorAt(x = 38.8f, y = 73.8f), "start dot")
        assertEquals(Color.WHITE, colorAt(x = 55.5f, y = 62.4f), "route")
        assertEquals(dotAndPin, colorAt(x = 64.6f, y = 28.5f), "pin")
        assertEquals(Color.TRANSPARENT, colorAt(x = 64.6f, y = 35.2f), "the pin's hole")
        assertEquals(Color.TRANSPARENT, colorAt(x = 20f, y = 20f), "outside the drawing")
    }

    @Test
    fun `the manifest names the round icon`() {
        assertEquals("@mipmap/ic_launcher_round", MergedManifest.applicationAttribute("roundIcon"))
    }

    @Test
    fun `both icons show the route on dark green`() {
        icons.forEach { icon ->
            assertEquals(Color.parseColor("#0d2b12"), assertIs<ColorDrawable>(icon.background).color)
            assertDrawing(icon.foreground, dotAndPin = Color.parseColor("#88d982"))
        }
    }

    @Test
    fun `both icons have a one-color layer for the themed icon`() {
        icons.forEach { icon -> assertDrawing(assertNotNull(icon.monochrome), dotAndPin = Color.WHITE) }
    }

    private companion object {
        const val CANVAS = 108
        const val SCALE = 10
    }
}
