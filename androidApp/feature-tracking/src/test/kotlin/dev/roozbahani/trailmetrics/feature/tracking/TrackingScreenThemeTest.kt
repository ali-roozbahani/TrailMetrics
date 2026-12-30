package dev.roozbahani.trailmetrics.feature.tracking

import android.Manifest
import android.graphics.Bitmap
import android.graphics.Canvas
import android.view.ViewGroup
import androidx.activity.ComponentActivity
import androidx.annotation.StringRes
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.ComposeView
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.text.TextLayoutResult
import com.google.android.gms.maps.model.CameraPosition
import com.google.android.gms.maps.model.LatLng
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
 * location's arrow, the card, Back, the chip, the controls and the finish card.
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

    /** Opens the screen, which starts a session; it has no fix yet. */
    private fun openScreen() {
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
    }

    private fun showLiveSession() {
        openScreen()
        fixture.receiveLocation(START, millisAfterStart = 0L)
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
        val arrow = assertNotNull(fakeMap.markers.single().icon, "the arrow is a bitmap")
        assertEquals(colors.trail.location.toArgb(), arrow.getPixel(arrow.width / 2, arrow.height / 2))
        assertEquals(MapOutlineWhite.toArgb(), arrow.getPixel(arrow.width / 2, arrow.height * 4 / 46), "the tip")
    }

    private fun assertCloseTo(expected: Color, actual: Color) = listOf(
        expected.red - actual.red, expected.green - actual.green, expected.blue - actual.blue
    ).forEach { assertEquals(0f, it, 0.01f, "expected $expected, actual $actual") }

    private fun assertButtonColors(@StringRes label: Int, container: Color, content: Color) {
        val text = composeRule.activity.getString(label)
        // Left of the icon: inside the button's content padding.
        assertEquals(container.toArgb(), pixelAtLeftOf(composeRule.onNode(hasText(text) and hasClickAction())), text)
        assertEquals(content, textColorOf(text), text)
    }

    /** The color 12 px inside the left edge of [node], at half its height. */
    private fun pixelAtLeftOf(node: SemanticsNodeInteraction): Int {
        val bounds = node.fetchSemanticsNode().boundsInWindow
        return drawnWindow().getPixel((bounds.left + 12).roundToInt(), bounds.center.y.roundToInt())
    }

    private fun assertInBothThemes(assertColors: (Colors) -> Unit) {
        assertColors(colorsOf(isDark = false))
        isDarkTheme.value = true
        composeRule.waitForIdle()
        assertColors(colorsOf(isDark = true))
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

        assertInBothThemes { assertButtonColors(R.string.btn_tracking_pause, it.trail.warning, it.trail.onWarning) }
    }

    @Test
    fun `Stop, the card and Back have their roles in both themes`() {
        showLiveSession()

        assertInBothThemes { colors ->
            assertButtonColors(R.string.btn_tracking_stop, colors.scheme.error, colors.scheme.onError)
            val card = composeRule.onNodeWithTag(METRICS_CARD_TAG)
            assertEquals(colors.scheme.surfaceContainer.toArgb(), pixelAtLeftOf(card), "the card")
            assertEquals(colors.scheme.onSurface, textColorOf("00:30"))
            assertEquals(colors.scheme.onSurfaceVariant, textColorOf("Distance"))
            val back = composeRule.onNodeWithContentDescription("Back")
            assertEquals(colors.scheme.surface.toArgb(), pixelAtLeftOf(back), "Back")
        }
    }

    @Test
    fun `the arrow of the 3D view is the location's blue with a white outline in both themes`() {
        showLiveSession()
        robot.clickMapView(R.string.cd_switch_to_3d).waitForIdle()

        assertInBothThemes { colors ->
            val arrow = assertNotNull(fakeMap.markers.last { it.isOnMap }.icon, "the arrow is a bitmap")
            // Its two faces, 4 dp beside the location, and the outline at its tip, 27 dp above it.
            val unit = arrow.width / 64f
            fun pixel(x: Int, y: Int) = Color(arrow.getPixel((x * unit).roundToInt(), (y * unit).roundToInt()))
            assertCloseTo(Color.White.copy(alpha = 0.28f).compositeOver(colors.trail.location), pixel(x = 28, y = 29))
            assertCloseTo(Color.Black.copy(alpha = 0.16f).compositeOver(colors.trail.location), pixel(x = 36, y = 29))
            assertCloseTo(MapOutlineWhite, pixel(x = 32, y = 2))
        }
    }

    @Test
    fun `the 2D and 3D button, the zoom buttons and Re-center have their roles in both themes`() {
        val camera = MovingCamera(fakeMap)
        showLiveSession()
        listOf(
            { camera.startByHand() },
            { camera.moveByHandTo(CameraPosition.fromLatLngZoom(LatLng(0.0, 0.0), 15f)) },
            { camera.comeToRest() }
        ).forEach { step ->
            composeRule.runOnUiThread(step)
            composeRule.waitForIdle()
        }

        assertInBothThemes { colors ->
            val mapView = composeRule.onNodeWithContentDescription("Switch to 3D")
            assertEquals(colors.scheme.surface.toArgb(), pixelAtLeftOf(mapView), "the 2D and 3D button")
            val (zoomIn, zoomOut) = listOf("Zoom in", "Zoom out").map(composeRule::onNodeWithContentDescription)
            assertEquals(colors.scheme.surface.toArgb(), pixelAtLeftOf(zoomIn), "Zoom in")
            assertEquals(colors.scheme.surface.toArgb(), pixelAtLeftOf(zoomOut), "Zoom out")
            val line = zoomOut.fetchSemanticsNode().boundsInWindow.topCenter
            val lineColor = drawnWindow().getPixel(line.x.roundToInt(), line.y.roundToInt())
            assertEquals(colors.scheme.outline.toArgb(), lineColor, "the line between the zoom buttons")
            assertButtonColors(R.string.btn_map_recenter, colors.scheme.surface, colors.scheme.primary)
        }
    }

    @Test
    fun `the Paused chip and Resume have their roles in both themes`() {
        showLiveSession()
        robot.clickPause().waitForIdle()

        assertInBothThemes { colors ->
            assertButtonColors(R.string.btn_tracking_resume, colors.scheme.primary, colors.scheme.onPrimary)
            val chip = composeRule.onNodeWithTag(TRACKING_CHIP_TAG)
            assertEquals(colors.trail.warningContainer.toArgb(), pixelAtLeftOf(chip), "the chip")
            assertEquals(colors.trail.onWarningContainer, textColorOf("Paused"))
        }
    }

    @Test
    fun `Pause that cannot be tapped before the first fix hides the map under it in both themes`() {
        openScreen()

        assertInBothThemes { colors ->
            assertButtonColors(
                R.string.btn_tracking_pause,
                container = colors.scheme.surfaceContainerHigh,
                content = colors.scheme.onSurface.copy(alpha = 0.38f)
            )
        }
    }

    @Test
    fun `the finish card has its roles in both themes`() {
        openScreen()
        fixture.receiveLocation(PLANNED_END, millisAfterStart = 30_000L)
        robot.waitForIdle()

        assertInBothThemes { colors ->
            val card = composeRule.onNodeWithTag(FINISH_CARD_TAG)
            assertEquals(colors.scheme.surfaceContainer.toArgb(), pixelAtLeftOf(card), "the finish card")
            assertEquals(colors.scheme.onSurface, textColorOf("Route completed"))
            assertEquals(colors.scheme.error, textColorOf("Discard"))
            assertButtonColors(R.string.btn_tracking_finish, colors.scheme.primary, colors.scheme.onPrimary)
        }
    }

    private companion object {
        val PLANNED_END = Coordinates(latitude = 52.53, longitude = 13.42)
    }
}
