package dev.roozbahani.trailmetrics.feature.route

import android.Manifest
import androidx.activity.ComponentActivity
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.compose.ui.test.getBoundsInRoot
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.unit.height
import androidx.compose.ui.unit.width
import com.google.android.gms.maps.model.LatLng
import com.google.android.gms.maps.model.LatLngBounds
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.core.testing.FakeGoogleMap
import dev.roozbahani.trailmetrics.core.testing.ShadowMapView
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.Route
import dev.roozbahani.trailmetrics.domain.model.RoutePoint
import dev.roozbahani.trailmetrics.domain.route.RepeatPosition
import org.junit.After
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * The Route map with a repeated route (`design/repeat-route/spec.md`, "Layout"): the camera shows the whole line above
 * the panel once and then stays, and the Route screen's own pin marks where the user is, once that is known. The map
 * is rendered over [ShadowMapView]; [FakeGoogleMap] keeps what it is told.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE) // The markers' bitmaps have pixels only with the native graphics.
@Config(sdk = [35], qualifiers = "w411dp-h891dp", shadows = [ShadowMapView::class])
class RouteRepeatMapTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private val fakeMap = FakeGoogleMap()
    private var shown by mutableStateOf(RouteState())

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

    /** The screen on [state]; it answers [RouteAction.RepeatedRouteFitted] as the ViewModel does. */
    private fun show(state: RouteState) {
        shown = state
        composeRule.setContent {
            CompositionLocalProvider(LocalInspectionMode provides false) {
                TrailMetricsTheme {
                    RouteScreen(
                        state = shown,
                        onAction = {
                            if (it == RouteAction.RepeatedRouteFitted) {
                                shown = shown.copy(isRepeatedRouteFitNeeded = false)
                            }
                        },
                        snackBarHostState = remember { SnackbarHostState() },
                        showProfileSheet = false,
                        onShowProfileSheetChange = {}
                    )
                }
            }
        }
        composeRule.waitForIdle()
    }

    private fun change(state: RouteState) {
        shown = state
        composeRule.waitForIdle()
    }

    @Test
    fun `the camera shows the whole line in the part of the map above the panel`() {
        show(LOCATING.copy(isRepeatedRouteFitNeeded = true))

        val fit = fakeMap.cameraFits.single()
        assertEquals(LatLngBounds(LatLng(52.52, 13.40), LatLng(52.54, 13.42)), fit.bounds)
        val root = composeRule.onRoot().getBoundsInRoot()
        val padding = assertNotNull(fakeMap.padding)
        with(composeRule.density) {
            assertEquals(root.width.roundToPx() to root.height.roundToPx(), fit.width to fit.height, "the map's size")
            val panelTop = composeRule.onNodeWithTag(ROUTE_PANEL_TAG).getBoundsInRoot().top
            assertTrue(root.height - padding[BOTTOM].toDp() <= panelTop, "the map's free part ends above the panel")
        }
        val freeHeight = fit.height - padding[TOP] - padding[BOTTOM]
        val freeWidth = fit.width - padding[LEFT] - padding[RIGHT]
        assertTrue(fit.padding * 2 < minOf(freeHeight, freeWidth), "$fit leaves room in $freeWidth x $freeHeight")
    }

    @Test
    fun `once the line is shown the camera stays, whatever the position and the type do`() {
        show(LOCATING.copy(isRepeatedRouteFitNeeded = true))
        val moves = fakeMap.cameraMoves

        change(shown.copy(repeatPosition = RepeatPosition.TooFar(FAR_AWAY)))
        change(shown.copy(repeatPosition = RepeatPosition.Near(LINE.first())))
        change(shown.copy(selectedActivityType = ActivityType.Walking))

        assertEquals(1, fakeMap.cameraFits.size)
        assertEquals(moves, fakeMap.cameraMoves)
    }

    @Test
    fun `a route that replaces a shown plan is fitted with the panel's new height`() {
        show(RouteState(startPoint = FAR_AWAY, selectedActivityType = ActivityType.Running))

        change(LOCATING.copy(isRepeatedRouteFitNeeded = true))

        assertEquals(LatLngBounds(LatLng(52.52, 13.40), LatLng(52.54, 13.42)), fakeMap.cameraFits.single().bounds)
        assertEquals(false, shown.isRepeatedRouteFitNeeded)
    }

    @Test
    fun `Reset moves the camera to the current location, also when the line started there`() {
        show(LOCATING.copy(isRepeatedRouteFitNeeded = true))
        val before = fakeMap.cameraPositions.size

        change(RouteState(selectedActivityType = ActivityType.Running))
        change(RouteState(startPoint = LINE.first(), selectedActivityType = ActivityType.Running))

        assertNotEquals(before, fakeMap.cameraPositions.size, "the camera did not move")
        val target = fakeMap.cameraPositions.last().target
        assertEquals(LINE.first(), Coordinates(target.latitude, target.longitude))
    }

    @Test
    fun `the pin is where the user is, and there is none until that is known or while the permission is off`() {
        show(LOCATING)
        assertEquals(emptyList(), pins(), "a pin while locating, or on the line's first point")

        change(LOCATING.copy(repeatPosition = RepeatPosition.TooFar(FAR_AWAY)))
        assertEquals(listOf(FAR_AWAY), pins())
        change(LOCATING.copy(repeatPosition = RepeatPosition.Near(LINE.last())))
        assertEquals(listOf(LINE.last()), pins(), "the pin did not move with the user")

        change(LOCATING.copy(repeatPosition = RepeatPosition.PermissionOff))
        assertEquals(emptyList(), pins())
    }

    @Test
    fun `the pin is the Route screen's own, and a tap on it does nothing`() {
        show(RouteState(startPoint = LINE.first(), selectedActivityType = ActivityType.Running))
        val planned = fakeMap.markers.single { it.isOnMap }
        assertEquals(false, fakeMap.tap(planned), "the pin of a plan answers a tap as before")

        change(LOCATING.copy(repeatPosition = RepeatPosition.Near(LINE.first())))

        val repeated = fakeMap.markers.single { it.isOnMap }
        assertTrue(assertNotNull(planned.icon).sameAs(repeated.icon), "another pin than on route.empty-type")
        assertEquals(true, fakeMap.tap(repeated), "the SDK opens its info window and moves the camera")
    }

    @Test
    fun `the map never shows the SDK's location dot, also with the permission`() {
        shadowOf(composeRule.activity.application).grantPermissions(Manifest.permission.ACCESS_FINE_LOCATION)

        show(LOCATING.copy(repeatPosition = RepeatPosition.Near(LINE.first())))

        assertNotEquals(true, fakeMap.myLocationEnabled)
    }

    @Test
    fun `a generated route keeps its pin on the start point`() {
        show(LOCATING.copy(waypoints = LINE.drop(1).mapIndexed { index, point -> RoutePoint(point, index) }))

        assertEquals(false, shown.isRepeatedRoute)
        assertEquals(LINE.first(), pins().first())
    }

    /** Where the markers on the map are now, in the order they were added. */
    private fun pins(): List<Coordinates> = fakeMap.markers.filter { it.isOnMap }.map { marker ->
        val position = assertNotNull(marker.position)
        Coordinates(position.latitude, position.longitude)
    }

    private companion object {
        const val LEFT = 0
        const val TOP = 1
        const val RIGHT = 2
        const val BOTTOM = 3
        val FAR_AWAY = Coordinates(latitude = 52.70, longitude = 13.40)
        val LINE = listOf(
            Coordinates(latitude = 52.52, longitude = 13.40),
            Coordinates(latitude = 52.54, longitude = 13.41),
            Coordinates(latitude = 52.53, longitude = 13.42)
        )
        val LOCATING = RouteState(
            startPoint = LINE.first(),
            generatedRoute = Route(
                points = LINE.mapIndexed { index, point -> RoutePoint(point, index) },
                distanceMeters = 4_200.0
            ),
            selectedActivityType = ActivityType.Running
        )
    }
}
