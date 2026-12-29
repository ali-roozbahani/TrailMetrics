package dev.roozbahani.trailmetrics.feature.tracking

import android.Manifest
import androidx.activity.ComponentActivity
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import com.google.android.gms.maps.model.LatLng
import dev.roozbahani.trailmetrics.core.testing.FakeGoogleMap
import dev.roozbahani.trailmetrics.core.testing.ShadowMapView
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.usecase.sessionMetrics
import dev.roozbahani.trailmetrics.domain.util.distanceTo
import dev.roozbahani.trailmetrics.feature.tracking.TrackingScreenFixture.Companion.START
import dev.roozbahani.trailmetrics.feature.tracking.TrackingScreenFixture.Companion.WALKED_ROUTE
import org.junit.After
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * Where the map draws a session on a planned route (`design/tracking/spec.md`, "Drawing on the route" and
 * `#tracking.off-route`): the rule itself is `domain`'s `DrawnPath`. The route leads north along one meridian.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], qualifiers = "en-rIE-w411dp-h891dp", shadows = [ShadowMapView::class])
class TrackingRouteDrawingTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private val fixture = TrackingScreenFixture()
    private val robot = TrackingScreenRobot(composeRule)
    private val fakeMap = FakeGoogleMap()
    private lateinit var camera: MovingCamera

    @Before
    fun setUp() {
        FakeGoogleMap.installFactories()
        FakeGoogleMap.current = fakeMap
        camera = MovingCamera(fakeMap)
        fixture.setUp()
        shadowOf(composeRule.activity.application).grantPermissions(
            Manifest.permission.POST_NOTIFICATIONS,
            Manifest.permission.ACCESS_FINE_LOCATION
        )
    }

    @After
    fun tearDown() {
        fixture.tearDown()
        FakeGoogleMap.current = null
        FakeGoogleMap.uninstallFactories()
    }

    /** A session along the route whose second fix is at [second]. */
    private fun walkTo(second: Coordinates) {
        robot.setContent(START, plannedRoutePoints = WALKED_ROUTE, onNavigateBack = {}, inspectionMode = false)
            .waitForIdle()
        fixture.receiveFirstFixAtStart()
        fixture.receiveLocation(second, millisAfterStart = 60_000L)
        robot.waitForIdle()
    }

    private fun shownLocation(): LatLng = assertNotNull(fakeMap.markers.last { it.isOnMap }.position)

    private fun recorded() = assertNotNull(fixture.sessionManager.currentState.value.sessionMetrics())

    @Test
    fun `near the planned route the location, the camera and the recorded line are on it, and the path stays real`() {
        walkTo(BESIDE_ROUTE)

        assertEquals(START.longitude, shownLocation().longitude, TOLERANCE, "the arrow's longitude")
        assertEquals(START.longitude, camera.position.target.longitude, TOLERANCE, "the camera's longitude")
        val line = fakeMap.polylinePoints.last()
        assertEquals(BESIDE_ROUTE.latitude, line.last().latitude, TOLERANCE)
        line.forEach { assertEquals(START.longitude, it.longitude, TOLERANCE, "the recorded line: $line") }
        assertEquals(listOf(START, START, BESIDE_ROUTE), recorded().path)
        assertEquals(START.distanceTo(BESIDE_ROUTE), recorded().distanceMeters, 0.01)
    }

    @Test
    fun `away from the planned route the location, the camera and the line are where they were recorded`() {
        walkTo(AWAY_FROM_ROUTE)

        assertEquals(AWAY_FROM_ROUTE.longitude, shownLocation().longitude, TOLERANCE)
        assertEquals(AWAY_FROM_ROUTE.longitude, camera.position.target.longitude, TOLERANCE)
        assertEquals(AWAY_FROM_ROUTE.longitude, fakeMap.polylinePoints.last().last().longitude, TOLERANCE)
    }

    @Test
    @Config(qualifiers = "xhdpi")
    fun `the planned route, its traveled part and the recorded line are 8 dp wide`() {
        walkTo(BESIDE_ROUTE)

        val lines = fakeMap.polylines
        assertTrue(lines.size >= 2, "the planned route and the recorded line are drawn")
        assertEquals(setOf(16f), lines.map { it.width }.toSet(), "in pixels, 2 for a dp")
    }

    private companion object {
        /** About a meter; the two places beside the route are 10 m and 41 m from it. */
        const val TOLERANCE = 1.5e-5
        val BESIDE_ROUTE = Coordinates(latitude = 52.001, longitude = 13.00015)
        val AWAY_FROM_ROUTE = Coordinates(latitude = 52.001, longitude = 13.0006)
    }
}
