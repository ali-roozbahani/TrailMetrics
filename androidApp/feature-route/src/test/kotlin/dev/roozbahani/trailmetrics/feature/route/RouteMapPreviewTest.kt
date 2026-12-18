package dev.roozbahani.trailmetrics.feature.route

import androidx.activity.ComponentActivity
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import com.google.android.gms.maps.model.Dash
import com.google.android.gms.maps.model.Gap
import com.google.android.gms.maps.model.LatLng
import com.google.android.gms.maps.model.PolylineOptions
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.core.testing.FakeGoogleMap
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
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * What the Route map draws for a plan (`design/route/spec.md`, "Layout (both platforms)", map overlays, and
 * `#route.placing`, `#route.ready`, `#route.routed`), and what a tap and a long press on it do. The map is rendered
 * over [ShadowMapView]; [MapCallRecorder] keeps the options of its lines and its click listeners.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE) // The marker bitmaps have pixels only with the native graphics.
@Config(sdk = [35], qualifiers = "w411dp-h891dp", shadows = [ShadowMapView::class])
class RouteMapPreviewTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private val fakeMap = FakeGoogleMap()
    private lateinit var recorder: MapCallRecorder
    private var colorScheme: ColorScheme? = null
    private val actions = mutableListOf<RouteAction>()

    @Before
    fun setUp() {
        FakeGoogleMap.installFactories()
        FakeGoogleMap.current = fakeMap
        recorder = MapCallRecorder.attachTo(fakeMap)
    }

    @After
    fun tearDown() {
        FakeGoogleMap.current = null
        FakeGoogleMap.uninstallFactories()
    }

    private fun show(state: RouteState) {
        composeRule.setContent {
            TrailMetricsTheme {
                colorScheme = MaterialTheme.colorScheme
                CompositionLocalProvider(LocalInspectionMode provides false) {
                    RouteScreen(
                        state = state,
                        onAction = { actions += it },
                        snackBarHostState = remember { SnackbarHostState() },
                        showProfileSheet = false,
                        onShowProfileSheetChange = {}
                    )
                }
            }
        }
        composeRule.waitForIdle()
    }

    private fun px(dp: Float): Float = dp * composeRule.activity.resources.displayMetrics.density

    private fun assertDashedPreview(line: PolylineOptions, expected: List<Coordinates>) {
        val colors = assertNotNull(colorScheme)
        assertEquals(expected.map { it.toLatLng() }, line.points, "the preview's points")
        assertEquals(colors.onSurfaceVariant.toArgb(), line.color, "the preview's color")
        assertEquals(px(PREVIEW_WIDTH_DP), line.width, "the preview's width")
        assertEquals(listOf(Dash(px(DASH_DP)), Gap(px(DASH_DP))), line.pattern, "the preview's dashes")
    }

    @Test
    fun `with no point the map draws no line`() {
        show(RouteState(startPoint = START))

        assertEquals(emptyList(), recorder.polylineOptions)
    }

    @Test
    fun `with one or two points a dashed line joins the start pin and the points, not closed`() {
        show(RouteState(startPoint = START, waypoints = WAYPOINTS.take(2)))

        assertDashedPreview(recorder.polylineOptions.single(), listOf(START) + WAYPOINTS.take(2).map { it.coordinates })
    }

    @Test
    fun `at three points the dashed line closes back to the start pin`() {
        show(RouteState(startPoint = START, waypoints = WAYPOINTS))

        assertDashedPreview(
            recorder.polylineOptions.single(),
            listOf(START) + WAYPOINTS.map { it.coordinates } + START
        )
    }

    @Test
    fun `the route replaces the dashed line with a solid primary line 6 wide`() {
        show(RouteState(startPoint = START, waypoints = WAYPOINTS, generatedRoute = ROUTE))

        val line = recorder.polylineOptions.single()
        assertEquals(ROUTE.points.map { it.coordinates.toLatLng() }, line.points)
        assertEquals(assertNotNull(colorScheme).primary.toArgb(), line.color)
        assertEquals(px(ROUTE_WIDTH_DP), line.width)
        assertTrue(line.pattern.isNullOrEmpty(), "the route line is solid")
    }

    @Test
    fun `a tap on the map adds a waypoint there`() {
        show(RouteState(startPoint = START))

        recorder.tap(LatLng(TAPPED.latitude, TAPPED.longitude))

        assertEquals(listOf<RouteAction>(RouteAction.MapTapped(TAPPED)), actions)
    }

    @Test
    fun `a long press on the map adds nothing`() {
        show(RouteState(startPoint = START))

        recorder.longPress(LatLng(TAPPED.latitude, TAPPED.longitude))

        assertEquals(emptyList(), actions)
    }

    @Test
    fun `each waypoint pin has a hit area of at least 44 dp and its own number`() {
        show(RouteState(startPoint = START, waypoints = WAYPOINTS.take(2)))

        val pins = fakeMap.markers.drop(1).map { assertNotNull(it.icon, "the pin has a bitmap") }
        assertEquals(2, pins.size)
        pins.forEach {
            assertTrue(it.width >= px(MIN_HIT_DP) && it.height >= px(MIN_HIT_DP), "${it.width} x ${it.height} px")
        }
        assertFalse(pins[0].sameAs(pins[1]), "the pins 1 and 2 are drawn alike")
    }

    private fun Coordinates.toLatLng() = LatLng(latitude, longitude)

    private companion object {
        const val PREVIEW_WIDTH_DP = 3f
        const val DASH_DP = 7f
        const val ROUTE_WIDTH_DP = 6f
        const val MIN_HIT_DP = 44f
        val START = Coordinates(latitude = 52.52, longitude = 13.405)
        val TAPPED = Coordinates(latitude = 52.53, longitude = 13.41)
        val WAYPOINTS = listOf(
            RoutePoint(Coordinates(latitude = 52.521, longitude = 13.406), order = 0),
            RoutePoint(Coordinates(latitude = 52.522, longitude = 13.407), order = 1),
            RoutePoint(Coordinates(latitude = 52.523, longitude = 13.408), order = 2)
        )
        val ROUTE = Route(
            points = (listOf(START) + WAYPOINTS.map { it.coordinates } + START).mapIndexed { i, c -> RoutePoint(c, i) },
            distanceMeters = 500.0
        )
    }
}
