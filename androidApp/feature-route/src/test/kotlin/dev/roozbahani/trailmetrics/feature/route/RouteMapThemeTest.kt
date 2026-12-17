package dev.roozbahani.trailmetrics.feature.route

import androidx.activity.ComponentActivity
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import com.google.android.gms.maps.model.MapColorScheme
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.core.designsystem.theme.trailColors
import dev.roozbahani.trailmetrics.core.testing.FakeGoogleMap
import dev.roozbahani.trailmetrics.core.testing.FakeMarker
import dev.roozbahani.trailmetrics.core.testing.ShadowMapView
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
import kotlin.test.assertEquals
import kotlin.test.assertNotNull

/**
 * The Route map's colors in both themes and after a change while the map is shown: the map is rendered over
 * [ShadowMapView], and [FakeGoogleMap] keeps its color scheme, its lines' colors and its markers' bitmaps.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE) // The marker bitmaps have pixels only with the native graphics.
@Config(sdk = [35], qualifiers = "w411dp-h891dp", shadows = [ShadowMapView::class])
class RouteMapThemeTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private val fakeMap = FakeGoogleMap()
    private var isDarkTheme by mutableStateOf(false)
    private var colorScheme: ColorScheme? = null
    private var waypointColor: Color? = null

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

    private fun showPlan() {
        composeRule.setContent {
            TrailMetricsTheme(darkTheme = isDarkTheme) {
                colorScheme = MaterialTheme.colorScheme
                waypointColor = MaterialTheme.trailColors.waypoint
                CompositionLocalProvider(LocalInspectionMode provides false) {
                    RouteScreen(
                        state = PLAN,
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

    /** The map's content is the start pin and one marker per waypoint, in that order. */
    private fun assertMapColors(mapColorScheme: Int) {
        val colors = assertNotNull(colorScheme)
        assertEquals(mapColorScheme, fakeMap.mapColorScheme)
        assertEquals(listOf(colors.primary.toArgb()), fakeMap.polylines.map { it.color })
        assertEquals(1 + PLAN.waypoints.size, fakeMap.markers.size)
        assertEquals(colors.primary.toArgb(), fakeMap.markers.first().colorAboveCenter())
        fakeMap.markers.drop(1).forEach { assertNumberedPin(it) }
    }

    /**
     * A numbered waypoint pin: `waypoint` in its head above the number, and the white outline at the top of the head,
     * [PIN_OUTLINE_TOP_DP] below the top of its 44 dp square.
     */
    private fun assertNumberedPin(marker: FakeMarker) {
        assertEquals(waypointColor?.toArgb(), marker.colorAboveCenter(), "the head of the pin")
        val bitmap = assertNotNull(marker.icon)
        val outlineY = (PIN_OUTLINE_TOP_DP * composeRule.activity.resources.displayMetrics.density).toInt()
        assertEquals(Color.White.toArgb(), bitmap.getPixel(bitmap.width / 2, outlineY), "the outline of the pin")
    }

    /** Between the top edge and the dot or hole in the middle of the pin's head. */
    private fun FakeMarker.colorAboveCenter(): Int {
        val bitmap = assertNotNull(icon, "the marker has a bitmap")
        return bitmap.getPixel(bitmap.width / 2, bitmap.height * 3 / 20)
    }

    @Test
    fun `the light theme draws a light map with the light tokens`() {
        showPlan()

        assertMapColors(MapColorScheme.LIGHT)
    }

    @Test
    fun `a theme change while the map is shown recolors it and moves neither the camera nor the plan`() {
        showPlan()
        val cameraMoves = fakeMap.cameraMoves
        val planPoints = fakeMap.polylinePoints.toList()

        isDarkTheme = true
        composeRule.waitForIdle()

        assertMapColors(MapColorScheme.DARK)
        assertEquals(cameraMoves, fakeMap.cameraMoves)
        assertEquals(planPoints, fakeMap.polylinePoints)

        isDarkTheme = false
        composeRule.waitForIdle()

        assertMapColors(MapColorScheme.LIGHT)
    }

    private companion object {
        /** The middle of the 2 dp outline at the top of the pin's head (design/route/index.html, its pin). */
        const val PIN_OUTLINE_TOP_DP = 3f
        val START = Coordinates(latitude = 52.52, longitude = 13.405)
        val WAYPOINTS = listOf(
            RoutePoint(Coordinates(latitude = 52.521, longitude = 13.406), order = 0),
            RoutePoint(Coordinates(latitude = 52.522, longitude = 13.407), order = 1),
            RoutePoint(Coordinates(latitude = 52.523, longitude = 13.408), order = 2)
        )
        val PLAN = RouteState(
            startPoint = START,
            waypoints = WAYPOINTS,
            generatedRoute = Route(points = listOf(RoutePoint(START, 0)) + WAYPOINTS, distanceMeters = 500.0)
        )
    }
}
