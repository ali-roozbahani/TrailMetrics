package dev.roozbahani.trailmetrics.feature.tracking

import android.Manifest
import android.animation.ValueAnimator
import androidx.activity.ComponentActivity
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.lifecycle.Lifecycle
import com.google.android.gms.maps.model.CameraPosition
import com.google.android.gms.maps.model.LatLng
import dev.roozbahani.trailmetrics.core.testing.FakeGoogleMap
import dev.roozbahani.trailmetrics.core.testing.ShadowMapView
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.MapViewMode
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
import org.robolectric.util.ReflectionHelpers
import org.robolectric.util.ReflectionHelpers.ClassParameter
import kotlin.math.IEEErem
import kotlin.math.roundToInt
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNotSame
import kotlin.test.assertSame
import kotlin.test.assertTrue

/** The compass on the real screen (`design/tracking/spec.md`, "Direction, 3D" and "Direction, 2D"). */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], qualifiers = "en-rIE-w411dp-h891dp", shadows = [ShadowMapView::class])
class TrackingCompassTest {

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
        setAnimatorDurationScale(1f)
        FakeGoogleMap.current = null
        FakeGoogleMap.uninstallFactories()
    }

    /** A live session that went north from [START] to [NEXT]. */
    private fun showWalkedSession(mode: MapViewMode) {
        fixture.mapViewModeRepository.finishFirstRead(mode)
        robot.setContent(START, plannedRoutePoints = emptyList(), onNavigateBack = {}, inspectionMode = false)
            .waitForIdle()
        fixture.receiveFirstFixAtStart()
        fixture.receiveLocation(NEXT, millisAfterStart = 60_000L)
        robot.waitForIdle()
    }

    private fun turnPhoneTo(degrees: Double?) {
        fixture.compass.turnTo(degrees)
        robot.waitForIdle()
    }

    private fun arrow() = fakeMap.markers.last { it.isOnMap }

    private fun setAnimatorDurationScale(scale: Float) {
        ReflectionHelpers.callStaticMethod<Any?>(
            ValueAnimator::class.java,
            "setDurationScale",
            ClassParameter.from(java.lang.Float.TYPE, scale)
        )
    }

    /** The map's bearing after each of the next [count] frames. */
    private fun nextBearings(count: Int): List<Float> = List(count) {
        composeRule.mainClock.advanceTimeByFrame()
        composeRule.runOnIdle { camera.position.bearing }
    }

    // region the direction

    @Test
    fun `3D turns with the compass at once, without a new fix`() {
        showWalkedSession(MapViewMode.ThreeD)
        val up = arrow().icon

        turnPhoneTo(120.0)

        assertEquals(120f, camera.position.bearing, 0.1f, "the map's bearing")
        assertSame(up, arrow().icon, "the arrow points up the screen, as before")
        assertEquals(NEXT.latitude, camera.position.target.latitude, 1e-6)
    }

    @Test
    fun `3D turns with the compass while the session is paused`() {
        showWalkedSession(MapViewMode.ThreeD)
        fixture.sessionManager.pause()

        turnPhoneTo(120.0)

        assertEquals(120f, camera.position.bearing, 0.1f)
    }

    @Test
    fun `without a compass 3D is turned along the way traveled, and north up before there is one`() {
        fixture.mapViewModeRepository.finishFirstRead(MapViewMode.ThreeD)
        robot.setContent(START, plannedRoutePoints = emptyList(), onNavigateBack = {}, inspectionMode = false)
            .waitForIdle()
        fixture.receiveFirstFixAtStart()
        robot.waitForIdle()
        assertEquals(0f, camera.position.bearing)

        fixture.receiveLocation(EAST_OF_START, millisAfterStart = 60_000L)
        robot.waitForIdle()
        assertEquals(90f, camera.position.bearing, 0.1f)

        turnPhoneTo(200.0)
        assertEquals(200f, camera.position.bearing, 0.1f)
        turnPhoneTo(null)
        assertEquals(90f, camera.position.bearing, 0.1f)
    }

    @Test
    fun `2D does not turn with the compass, neither the map nor the arrow`() {
        fixture.compass.turnTo(120.0)
        showWalkedSession(MapViewMode.ThreeD)

        robot.clickMapView(R.string.cd_switch_to_2d).waitForIdle()
        turnPhoneTo(200.0)

        assertEquals(0f, camera.position.bearing)
        assertTrue(arrow().isFlat)
        // The path leads north.
        assertEquals(0f, arrow().rotation.IEEErem(360f), 0.1f)
    }

    @Test
    fun `on a 3D map moved by hand the arrow turns on the map, and the map stays`() {
        showWalkedSession(MapViewMode.ThreeD)
        val up = arrow().icon
        val panned = camera.position.run {
            CameraPosition(LatLng(target.latitude + 0.01, target.longitude), zoom, tilt, bearing)
        }
        composeRule.runOnUiThread { camera.startByHand() }
        robot.waitForIdle()
        composeRule.runOnUiThread { camera.moveByHandTo(panned) }
        robot.waitForIdle()
        composeRule.runOnUiThread { camera.comeToRest() }
        robot.waitForIdle()
        val left = camera.position

        turnPhoneTo(120.0)

        assertEquals(left, camera.position)
        assertNotSame(up, arrow().icon)
    }

    // endregion

    // region the way it turns

    @Test
    fun `a turn takes the short way over north, in several frames and without passing its end`() {
        showWalkedSession(MapViewMode.ThreeD)
        turnPhoneTo(350.0)
        composeRule.mainClock.autoAdvance = false

        fixture.compass.turnTo(10.0)
        val turned = nextBearings(TURN_FRAMES).map { it.IEEErem(360f) }

        assertEquals(10f, turned.last(), 0.1f)
        assertTrue(turned.all { it in -10.1f..10.1f }, "over north: $turned")
        assertTrue(turned.zipWithNext().all { (a, b) -> b >= a - 0.01f }, "never back: $turned")
        assertTrue(turned.count { it in -9f..9f } > 5, "several frames: $turned")
    }

    @Test
    fun `with the system's animations off a turn is there at once`() {
        setAnimatorDurationScale(0f)
        showWalkedSession(MapViewMode.ThreeD)
        composeRule.mainClock.autoAdvance = false

        fixture.compass.turnTo(120.0)
        val bearings = nextBearings(5).map { it.roundToInt() }

        assertEquals(120, bearings.last())
        assertEquals(setOf(0, 120), bearings.toSet() + 0, "no frame between")
    }

    @Test
    fun `a phone that turns all the time does not hold up the location on its way`() {
        showWalkedSession(MapViewMode.ThreeD)
        composeRule.mainClock.autoAdvance = false

        fixture.receiveLocation(EAST_OF_NEXT, millisAfterStart = 90_000L)
        val longitudes = List(WAY_FRAMES) { frame ->
            fixture.compass.turnTo(frame.toDouble())
            composeRule.mainClock.advanceTimeByFrame()
            composeRule.runOnIdle {
                val shown = assertNotNull(arrow().position).longitude
                assertEquals(shown, camera.position.target.longitude, 1e-6, "the map is with the arrow")
                shown
            }
        }

        assertTrue(longitudes.zipWithNext().all { (a, b) -> b >= a - 1e-9 }, "never back: $longitudes")
        assertEquals(EAST_OF_NEXT.longitude, longitudes.last(), 1e-6)
    }

    // endregion

    // region when the sensor runs

    @Test
    fun `the compass runs only in 3D, near the latest location, and a new location does not restart it`() {
        showWalkedSession(MapViewMode.TwoD)
        assertEquals(0, fixture.compass.activeCollectors)
        assertEquals(emptyList(), fixture.compass.observedNear)

        robot.clickMapView(R.string.cd_switch_to_3d).waitForIdle()
        fixture.receiveLocation(EAST_OF_NEXT, millisAfterStart = 90_000L)
        robot.waitForIdle()
        assertEquals(1, fixture.compass.activeCollectors)
        assertEquals(listOf(NEXT), fixture.compass.observedNear)

        robot.clickMapView(R.string.cd_switch_to_2d).waitForIdle()
        assertEquals(0, fixture.compass.activeCollectors)
    }

    @Test
    fun `the compass is asked near the start point before a session has a location`() {
        fixture.mapViewModeRepository.finishFirstRead(MapViewMode.ThreeD)
        robot.setContent(START, plannedRoutePoints = emptyList(), onNavigateBack = {}, inspectionMode = false)
            .waitForIdle()

        assertEquals(START, fixture.compass.observedNear.first())
    }

    @Test
    fun `the compass is off while the screen is in the background, and after it is gone`() {
        showWalkedSession(MapViewMode.ThreeD)

        composeRule.activityRule.scenario.moveToState(Lifecycle.State.CREATED)
        assertEquals(0, fixture.compass.activeCollectors, "in the background")
        composeRule.activityRule.scenario.moveToState(Lifecycle.State.RESUMED)
        robot.waitForIdle()
        assertEquals(1, fixture.compass.activeCollectors, "back")

        composeRule.activityRule.scenario.moveToState(Lifecycle.State.DESTROYED)
        assertEquals(0, fixture.compass.activeCollectors, "gone")
    }

    // endregion

    private companion object {
        /** A second, and 4 seconds: a turn and a way are over. */
        const val TURN_FRAMES = 62
        const val WAY_FRAMES = 250
        val EAST_OF_START = Coordinates(START.latitude, START.longitude + 0.002)
        val EAST_OF_NEXT = Coordinates(NEXT.latitude, NEXT.longitude + 0.002)
    }
}
