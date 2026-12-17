package dev.roozbahani.trailmetrics.feature.route

import androidx.activity.ComponentActivity
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.compose.ui.test.getBoundsInRoot
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpRect
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.height
import androidx.compose.ui.unit.width
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.core.testing.FakeGoogleMap
import dev.roozbahani.trailmetrics.core.testing.ShadowMapView
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.Route
import dev.roozbahani.trailmetrics.domain.model.RoutePoint
import org.junit.After
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import kotlin.math.abs
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * The bottom stack of `design/route/spec.md`, "Layout (both platforms)": the Google logo (drawn by the map at the
 * bottom of its padded area, at the left) and the zoom buttons (right) sit above the panel, and the panel never covers
 * them, in both themes and with large text ("Edge cases"). The map is rendered over [ShadowMapView]; [FakeGoogleMap]
 * keeps the padding the screen gives it and whether the SDK's zoom controls are on.
 */
@RunWith(RobolectricTestRunner::class)
// The map's markers draw bitmaps, which have pixels only with the native graphics.
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35], qualifiers = "w411dp-h891dp", shadows = [ShadowMapView::class])
class RouteBottomStackTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private val fakeMap = FakeGoogleMap()

    @Before
    fun setUp() {
        FakeGoogleMap.installFactories()
        FakeGoogleMap.current = fakeMap
    }

    @After
    fun tearDown() {
        FakeGoogleMap.current = null
        FakeGoogleMap.uninstallFactories()
    }

    private fun show(state: RouteState, isDarkTheme: Boolean = false, fontScale: Float = 1f) {
        composeRule.setContent {
            val density = LocalDensity.current
            CompositionLocalProvider(
                LocalDensity provides Density(density.density, fontScale),
                LocalInspectionMode provides false
            ) {
                TrailMetricsTheme(darkTheme = isDarkTheme) {
                    RouteScreen(
                        state = state,
                        onAction = {},
                        snackBarHostState = remember { SnackbarHostState() },
                        showProfileSheet = false,
                        onShowProfileSheetChange = {}
                    )
                }
            }
        }
        composeRule.waitForIdle()
    }

    private fun bounds(tag: String): DpRect = composeRule.onNodeWithTag(tag, useUnmergedTree = true).getBoundsInRoot()

    /** The map's bottom padding, in dp: the line the Google logo sits on. */
    private fun mapPaddingBottom(): Dp {
        val padding = assertNotNull(fakeMap.padding, "the screen gives the map a padding")
        return with(composeRule.density) { padding[PADDING_BOTTOM].toDp() }
    }

    private fun assertStackAbovePanel() {
        val screen = composeRule.onRoot().getBoundsInRoot()
        val panel = bounds(ROUTE_PANEL_TAG)
        val zoom = bounds(ROUTE_ZOOM_BUTTONS_TAG)
        val logoLine = screen.bottom - mapPaddingBottom()

        assertEquals(false, fakeMap.zoomControlsEnabled, "the SDK's zoom controls are off; the screen draws its own")
        assertTrue(zoom.bottom <= panel.top, "the zoom buttons end at ${zoom.bottom}, above the panel at ${panel.top}")
        assertTrue(zoom.right <= screen.right && zoom.left > screen.width / 2, "the zoom buttons are at the right")
        assertTrue(logoLine <= panel.top, "the logo's line ${logoLine} is above the panel at ${panel.top}")
        assertTrue(abs((logoLine - zoom.bottom).value) <= 1f, "the logo sits next to the zoom buttons (${logoLine})")
        assertTrue(zoom.height >= TOUCH_TARGET * 2 && zoom.width >= TOUCH_TARGET, "each zoom button is 48 dp: $zoom")
    }

    @Test
    fun `the logo and the zoom buttons sit above the panel in the light theme`() {
        show(ROUTED)

        assertStackAbovePanel()
    }

    @Test
    fun `the logo and the zoom buttons sit above the panel in the dark theme`() {
        show(ROUTED, isDarkTheme = true)

        assertStackAbovePanel()
    }

    @Test
    fun `before a route exists the logo and the zoom buttons sit above the panel with Generate Route`() {
        show(PLACED)

        assertStackAbovePanel()
    }

    @Test
    fun `with large text the panel stays below half of the screen and covers neither`() {
        show(ROUTED, fontScale = LARGE_FONT_SCALE)

        val screen = composeRule.onRoot().getBoundsInRoot()
        assertTrue(bounds(ROUTE_PANEL_TAG).height <= screen.height / 2 + 1.dp, "the panel is at most half the screen")
        assertStackAbovePanel()
    }

    @Test
    fun `the zoom buttons move the camera`() {
        show(ROUTED)
        val moves = fakeMap.cameraMoves

        composeRule.onNodeWithContentDescription("Zoom in").performClick()
        composeRule.onNodeWithContentDescription("Zoom out").performClick()
        composeRule.waitForIdle()

        assertEquals(moves + 2, fakeMap.cameraMoves)
    }

    private companion object {
        const val PADDING_BOTTOM = 3
        const val LARGE_FONT_SCALE = 2f
        val TOUCH_TARGET = 48.dp
        val START = Coordinates(latitude = 52.52, longitude = 13.405)
        val WAYPOINTS = listOf(
            RoutePoint(Coordinates(latitude = 52.521, longitude = 13.406), order = 0),
            RoutePoint(Coordinates(latitude = 52.522, longitude = 13.407), order = 1),
            RoutePoint(Coordinates(latitude = 52.523, longitude = 13.408), order = 2)
        )
        val PLACED = RouteState(startPoint = START, waypoints = WAYPOINTS, selectedActivityType = ActivityType.Running)
        val ROUTED = PLACED.copy(
            generatedRoute = Route(points = listOf(RoutePoint(START, 0)) + WAYPOINTS, distanceMeters = 500.0)
        )
    }
}
