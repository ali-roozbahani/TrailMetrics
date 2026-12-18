package dev.roozbahani.trailmetrics

import android.app.Application
import android.graphics.Bitmap
import android.graphics.Canvas
import androidx.activity.ComponentActivity
import androidx.annotation.StringRes
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.unit.dp
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.rememberNavController
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.core.navigation.AppRoute
import dev.roozbahani.trailmetrics.navigation.TrailMetricsBottomBar
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import kotlin.test.assertEquals

/**
 * [TrailMetricsBottomBar]'s selected tab sits on the `secondary-container` indicator in both themes, and the other tab
 * has none (`design/route/spec.md`, "Platform notes"; `design/route/index.html`, `.nav`).
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE) // The window is drawn to a bitmap to read the indicator's colour.
@Config(sdk = [35], application = Application::class) // not TrailMetricsApplication: it would start the real Koin
class TrailMetricsBottomBarTest {

    @get:Rule
    val rule = createAndroidComposeRule<ComponentActivity>()

    private lateinit var colorScheme: ColorScheme

    /** The bar inside a NavHost on the Route tab, as `TrailMetricsNavHost` shows it, in the light or dark theme. */
    private fun showOnRouteTab(darkTheme: Boolean) {
        rule.setContent {
            TrailMetricsTheme(darkTheme = darkTheme) {
                colorScheme = MaterialTheme.colorScheme
                val navController = rememberNavController()
                NavHost(navController = navController, startDestination = AppRoute.RoutePlanning) {
                    composable<AppRoute.RoutePlanning> { TrailMetricsBottomBar(navController) }
                    composable<AppRoute.History> { TrailMetricsBottomBar(navController) }
                }
            }
        }
        rule.waitForIdle()
    }

    @Test
    fun `in the light theme the selected tab's indicator is secondary-container`() {
        showOnRouteTab(darkTheme = false)

        assertIndicators()
    }

    @Test
    fun `in the dark theme the selected tab's indicator is secondary-container`() {
        showOnRouteTab(darkTheme = true)

        assertIndicators()
    }

    /** Route (selected) has the indicator, History (not selected) shows the bar's own container behind its icon. */
    private fun assertIndicators() {
        assertEquals(
            colorScheme.secondaryContainer.toArgb(),
            indicatorPixel(R.string.tab_route),
            "the selected tab's indicator"
        )
        assertEquals(
            colorScheme.surfaceContainer.toArgb(),
            indicatorPixel(R.string.tab_history),
            "behind the unselected tab's icon"
        )
    }

    /**
     * A pixel inside the tab's indicator pill (32 dp tall, 4 dp above the label) but beside its 24 dp icon: half the
     * pill's height above the label's gap, and 4 dp left of the icon, which is centred over the label.
     */
    private fun indicatorPixel(@StringRes tab: Int): Int {
        val label = rule.onNodeWithText(rule.activity.getString(tab), useUnmergedTree = true)
            .fetchSemanticsNode()
            .boundsInWindow
        val (x, y) = with(rule.density) {
            (label.center.x - ICON_HALF_WIDTH.toPx() - BESIDE_ICON.toPx()) to
                (label.top - LABEL_GAP.toPx() - INDICATOR_HALF_HEIGHT.toPx())
        }
        return windowPixel(x, y)
    }

    /** The window drawn to a bitmap, read at ([x], [y]): `captureToImage` times out under Robolectric. */
    private fun windowPixel(x: Float, y: Float): Int {
        var pixel = 0
        rule.runOnUiThread {
            val window = rule.activity.window.decorView
            val bitmap = Bitmap.createBitmap(window.width, window.height, Bitmap.Config.ARGB_8888)
            window.draw(Canvas(bitmap))
            pixel = bitmap.getPixel(x.toInt(), y.toInt())
            bitmap.recycle()
        }
        return pixel
    }

    private companion object {
        val ICON_HALF_WIDTH = 12.dp
        val BESIDE_ICON = 4.dp
        val INDICATOR_HALF_HEIGHT = 16.dp
        val LABEL_GAP = 4.dp
    }
}
