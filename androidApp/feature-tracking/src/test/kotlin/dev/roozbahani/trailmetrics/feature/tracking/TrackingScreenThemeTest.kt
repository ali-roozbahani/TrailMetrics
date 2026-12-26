package dev.roozbahani.trailmetrics.feature.tracking

import android.Manifest
import android.graphics.Bitmap
import android.graphics.Canvas
import android.view.ViewGroup
import androidx.activity.ComponentActivity
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.ComposeView
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.text.TextLayoutResult
import com.google.android.gms.maps.model.MapColorScheme
import dev.roozbahani.trailmetrics.core.designsystem.theme.MapOutlineWhite
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailColors
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.core.designsystem.theme.trailColors
import dev.roozbahani.trailmetrics.core.testing.FakeGoogleMap
import dev.roozbahani.trailmetrics.core.testing.ShadowMapView
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.feature.tracking.TrackingScreenFixture.Companion.NEXT
import dev.roozbahani.trailmetrics.feature.tracking.TrackingScreenFixture.Companion.START
import org.junit.After
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import kotlin.math.roundToInt
import kotlin.test.assertEquals
import kotlin.test.assertNotNull

/**
 * The colors of a live session in both themes: the map's style, the planned and the traveled line, the
 * location dot and Pause.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE) // The marker bitmaps and the drawn button have pixels only with it.
@Config(sdk = [35], qualifiers = "en-rIE-w411dp-h891dp", shadows = [ShadowMapView::class])
class TrackingScreenThemeTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private class Colors(val scheme: ColorScheme, val trail: TrailColors)

    private val fixture = TrackingScreenFixture()
    private val robot = TrackingScreenRobot(composeRule)
    private val fakeMap = FakeGoogleMap()
    private val isDarkTheme = mutableStateOf(false)

    @Before
    fun setUp() {
        FakeGoogleMap.installFactories()
        FakeGoogleMap.current = fakeMap
        fixture.setUp()
    }

    @After
    fun tearDown() {
        fixture.tearDown()
        FakeGoogleMap.current = null
        FakeGoogleMap.uninstallFactories()
    }

    private fun showLiveSession() {
        shadowOf(composeRule.activity.application).grantPermissions(
            Manifest.permission.POST_NOTIFICATIONS,
            Manifest.permission.ACCESS_FINE_LOCATION
        )
        robot.setContent(
            startPoint = START,
            plannedRoutePoints = listOf(START, PLANNED_END),
            onNavigateBack = {},
            inspectionMode = false,
            isDarkTheme = isDarkTheme
        ).waitForIdle()
        fixture.receiveLocation(NEXT, millisAfterStart = 30_000L)
        robot.waitForIdle()
    }

    private fun colorsOf(isDark: Boolean): Colors {
        var colors: Colors? = null
        composeRule.runOnUiThread {
            ComposeView(composeRule.activity).apply {
                setContent {
                    TrailMetricsTheme(darkTheme = isDark) {
                        colors = Colors(MaterialTheme.colorScheme, MaterialTheme.trailColors)
                    }
                }
                composeRule.activity.addContentView(this, ViewGroup.LayoutParams(1, 1))
            }
        }
        composeRule.waitForIdle()
        return assertNotNull(colors, "the theme's content was composed")
    }

    private fun assertMapColors(colors: Colors, mapColorScheme: Int) {
        assertEquals(mapColorScheme, fakeMap.mapColorScheme)
        assertEquals(colors.scheme.outline.toArgb(), fakeMap.polylines.first().color, "the planned route")
        assertEquals(colors.scheme.primary.toArgb(), fakeMap.polylines.last().color, "the recorded path")
        val dot = assertNotNull(fakeMap.markers.single().icon, "the location dot is a bitmap")
        assertEquals(colors.scheme.primary.toArgb(), dot.getPixel(dot.width / 2, dot.height / 2))
        assertEquals(MapOutlineWhite.toArgb(), dot.getPixel(dot.width / 2, 1))
    }

    private fun assertPauseColors(colors: Colors) {
        val label = composeRule.activity.getString(R.string.btn_tracking_pause)
        val button = composeRule.onNode(hasText(label) and hasClickAction())
        val bounds = button.fetchSemanticsNode().boundsInWindow
        // Left of the icon: inside the button's content padding.
        val pixel = drawnWindow().getPixel((bounds.left + 12).roundToInt(), bounds.center.y.roundToInt())
        assertEquals(colors.trail.warning.toArgb(), pixel)
        assertEquals(colors.trail.onWarning, textColorOf(label))
    }

    private fun drawnWindow(): Bitmap {
        val view = composeRule.activity.window.decorView
        val bitmap = Bitmap.createBitmap(view.width, view.height, Bitmap.Config.ARGB_8888)
        composeRule.runOnUiThread { view.draw(Canvas(bitmap)) }
        return bitmap
    }

    private fun textColorOf(text: String): Color {
        val layouts = mutableListOf<TextLayoutResult>()
        val node = composeRule.onNodeWithText(text, useUnmergedTree = true).fetchSemanticsNode()
        composeRule.runOnUiThread { node.config[SemanticsActions.GetTextLayoutResult].action?.invoke(layouts) }
        return layouts.single().layoutInput.style.color
    }

    @Test
    fun `a theme change during a session recolors the map and does not move its camera`() {
        showLiveSession()
        assertMapColors(colorsOf(isDark = false), MapColorScheme.LIGHT)
        val cameraMoves = fakeMap.cameraMoves
        val lines = fakeMap.polylinePoints.toList()

        isDarkTheme.value = true
        composeRule.waitForIdle()

        assertMapColors(colorsOf(isDark = true), MapColorScheme.DARK)
        assertEquals(cameraMoves, fakeMap.cameraMoves)
        assertEquals(lines, fakeMap.polylinePoints)
    }

    @Test
    fun `Pause has the warning roles in both themes`() {
        showLiveSession()
        assertPauseColors(colorsOf(isDark = false))

        isDarkTheme.value = true
        composeRule.waitForIdle()

        assertPauseColors(colorsOf(isDark = true))
    }

    private companion object {
        val PLANNED_END = Coordinates(latitude = 52.53, longitude = 13.42)
    }
}
