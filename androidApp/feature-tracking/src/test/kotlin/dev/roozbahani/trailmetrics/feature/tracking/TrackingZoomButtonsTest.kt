package dev.roozbahani.trailmetrics.feature.tracking

import android.Manifest
import android.animation.ValueAnimator
import androidx.activity.ComponentActivity
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.performClick
import com.google.android.gms.maps.model.CameraPosition
import com.google.android.gms.maps.model.LatLng
import dev.roozbahani.trailmetrics.core.testing.FakeGoogleMap
import dev.roozbahani.trailmetrics.core.testing.ShadowMapView
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.feature.tracking.TrackingScreenFixture.Companion.END
import dev.roozbahani.trailmetrics.feature.tracking.TrackingScreenFixture.Companion.NEXT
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
import org.robolectric.annotation.GraphicsMode
import org.robolectric.util.ReflectionHelpers
import org.robolectric.util.ReflectionHelpers.ClassParameter
import kotlin.math.abs
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * Zoom in and Zoom out of `design/tracking/spec.md`, "Map and camera", and the size that the arrow has at each zoom,
 * over a map whose camera moves ([MovingCamera]). Where the buttons are: `TrackingScreenLayoutTest` and
 * `TrackingScreenLandscapeTest`.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE) // The arrow has pixels only with the native graphics.
@Config(sdk = [35], qualifiers = "en-rIE-w411dp-h891dp", shadows = [ShadowMapView::class])
class TrackingZoomButtonsTest {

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
        setAnimatorDurationScale(1f)
        FakeGoogleMap.uninstallFactories()
    }

    /** What the system does when the user changes its animation setting; the method is hidden. */
    private fun setAnimatorDurationScale(scale: Float) {
        ReflectionHelpers.callStaticMethod<Any?>(
            ValueAnimator::class.java,
            "setDurationScale",
            ClassParameter.from(java.lang.Float.TYPE, scale)
        )
    }

    private fun showScreen(): TrackingScreenRobot = robot.setContent(
        startPoint = START,
        plannedRoutePoints = emptyList(),
        onNavigateBack = {},
        inspectionMode = false
    ).waitForIdle()

    /** A live session at [NEXT], followed. */
    private fun showWalkedSession() {
        showScreen()
        fixture.receiveFirstFixAtStart()
        fixture.receiveLocation(NEXT, millisAfterStart = 60_000L)
        robot.waitForIdle()
    }

    private fun press(button: String) {
        composeRule.onNodeWithContentDescription(button).performClick()
        composeRule.waitForIdle()
    }

    private fun moveByHand(to: CameraPosition) = listOf(
        { camera.startByHand() },
        { camera.moveByHandTo(to) },
        { camera.comeToRest() }
    ).forEach { step ->
        composeRule.runOnUiThread(step)
        composeRule.waitForIdle()
    }

    private fun zoomTo(zoom: Float) = moveByHand(CameraPosition.builder(camera.position).zoom(zoom).build())

    private fun assertCameraAt(expected: Coordinates) {
        assertEquals(expected.latitude, camera.position.target.latitude, TOLERANCE, "the camera: ${camera.position}")
        assertEquals(expected.longitude, camera.position.target.longitude, TOLERANCE, "the camera: ${camera.position}")
    }

    private fun assertArrowIs(width: Int, height: Int) {
        val icon = assertNotNull(fakeMap.markers.last { it.isOnMap }.icon, "the arrow is a bitmap")
        assertTrue(
            abs(icon.width - width) <= 1 && abs(icon.height - height) <= 1,
            "the image is ${icon.width} x ${icon.height} at zoom ${camera.position.zoom}, not $width x $height"
        )
    }

    // region the buttons

    @Test
    fun `a press changes the zoom by one level, smoothly, and the following goes on at it`() {
        showWalkedSession()
        camera.moves.clear()

        press("Zoom in")

        assertEquals(16f, camera.position.zoom)
        val onTheWay = camera.moves.count { it.position.zoom > 15.01f && it.position.zoom < 15.99f }
        assertTrue(onTheWay > 10, "the zoom glides: ${camera.moves.map { it.position.zoom }}")
        assertCameraAt(NEXT)
        robot.assertRecenterShown(false)
        fixture.receiveLocation(END, millisAfterStart = 90_000L)
        robot.waitForIdle()
        assertCameraAt(END)
        assertEquals(16f, camera.position.zoom)

        press("Zoom out")
        press("Zoom out")
        assertEquals(14f, camera.position.zoom)
        assertCameraAt(END)
    }

    @Test
    fun `presses during the zoom of the first add up`() {
        showWalkedSession()
        composeRule.mainClock.autoAdvance = false
        repeat(3) {
            composeRule.onNodeWithContentDescription("Zoom in").performClick()
            repeat(3) { composeRule.mainClock.advanceTimeByFrame() }
        }
        composeRule.mainClock.autoAdvance = true
        composeRule.waitForIdle()

        assertEquals(18f, camera.position.zoom)
    }

    @Test
    fun `each view keeps the zoom it was given by the buttons`() {
        showWalkedSession()
        press("Zoom out")

        robot.clickMapView(R.string.cd_switch_to_3d).waitForIdle()
        assertEquals(17.5f, camera.position.zoom)
        press("Zoom in")
        assertEquals(18.5f to 60f, camera.position.zoom to camera.position.tilt)

        robot.clickMapView(R.string.cd_switch_to_2d).waitForIdle()
        assertEquals(14f, camera.position.zoom)
        robot.clickMapView(R.string.cd_switch_to_3d).waitForIdle()
        assertEquals(18.5f, camera.position.zoom)
    }

    @Test
    fun `a map moved by hand zooms about its middle and does not start following`() {
        showWalkedSession()
        moveByHand(CameraPosition(LatLng(ELSEWHERE.latitude, ELSEWHERE.longitude), 13f, 0f, 30f))

        press("Zoom in")

        assertEquals(14f to 30f, camera.position.zoom to camera.position.bearing)
        assertCameraAt(ELSEWHERE)
        robot.assertRecenterShown(true)
        fixture.receiveLocation(END, millisAfterStart = 90_000L)
        robot.waitForIdle()
        assertCameraAt(ELSEWHERE)

        robot.clickRecenter().waitForIdle()
        assertCameraAt(END)
        assertEquals(14f, camera.position.zoom)
    }

    @Test
    fun `a press on a whole path follows the location, one level from the zoom it had`() {
        fixture.store.stored = TrackingState.Paused(
            TrackingMetrics(
                elapsedMillis = 30_000L,
                lastUpdateElapsedRealtimeMillis = TrackingScreenFixture.START_ELAPSED_REALTIME,
                distanceMeters = 222.0,
                path = WALKED_ROUTE
            )
        )
        fixture.store.storedActivityType = ActivityType.Cycling
        fixture.store.storedStartedAtEpochMillis = TrackingScreenFixture.STARTED_AT
        showScreen()
        assertCameraAt(NEXT)
        val whole = camera.position.zoom

        press("Zoom in")

        assertCameraAt(END)
        assertEquals(whole + 1, camera.position.zoom, 0.001f)
    }

    @Test
    fun `presses past the map's last zoom do not have to be taken back`() {
        showWalkedSession()
        zoomTo(FakeGoogleMap.MAX_ZOOM - 0.5f)

        repeat(3) { press("Zoom in") }
        assertEquals(FakeGoogleMap.MAX_ZOOM, camera.position.zoom)

        press("Zoom out")
        assertEquals(FakeGoogleMap.MAX_ZOOM - 1, camera.position.zoom)
    }

    @Test
    fun `with the system's animations off a press is there at once`() {
        setAnimatorDurationScale(0f)
        showWalkedSession()
        camera.moves.clear()

        press("Zoom in")

        assertEquals(setOf(16f), camera.moves.map { it.position.zoom }.toSet())
        assertCameraAt(NEXT)
    }

    @Test
    fun `the buttons cannot be pressed while a picture is taken`() {
        fixture.activityHistoryRepository.saveActivityFailure = IllegalStateException("disk full")
        showWalkedSession()
        fixture.receiveLocation(END, millisAfterStart = 90_000L)
        robot.waitForIdle().clickStop().waitForIdle().clickSheetSave().waitForIdle()

        listOf("Zoom in", "Zoom out").forEach {
            composeRule.onNodeWithContentDescription(it).assertIsNotEnabled()
        }

        composeRule.runOnUiThread { fakeMap.deliverSnapshot(null) }
        robot.waitForIdle()
        listOf("Zoom in", "Zoom out").forEach { composeRule.onNodeWithContentDescription(it).assertIsEnabled() }
    }

    // endregion

    // region the arrow's size

    @Test
    fun `the arrow of 2D grows with the zoom up to level 17 and shrinks to six tenths`() {
        showWalkedSession()
        assertArrowIs(width = 26, height = 31)

        zoomTo(17f)
        assertArrowIs(width = 34, height = 42)
        zoomTo(20f)
        assertArrowIs(width = 34, height = 42)
        zoomTo(12f)
        assertArrowIs(width = 21, height = 25)
    }

    @Test
    fun `the arrow of 3D has its full size at the zoom of 3D, and less further out`() {
        showWalkedSession()
        robot.clickMapView(R.string.cd_switch_to_3d).waitForIdle()
        assertArrowIs(width = 64, height = 66)

        zoomTo(15f)
        assertArrowIs(width = 48, height = 50)
    }

    @Test
    fun `the arrow changes its size on the way of a zoom, in few steps`() {
        showWalkedSession()
        composeRule.mainClock.autoAdvance = false
        composeRule.onNodeWithContentDescription("Zoom in").performClick()
        val images = List(FRAMES_OF_A_ZOOM) {
            composeRule.mainClock.advanceTimeByFrame()
            composeRule.runOnIdle { fakeMap.markers.last { it.isOnMap }.icon }
        }.distinct()

        assertTrue(images.size in 3..7, "${images.size} images between zoom 15 and 16")
    }

    @Test
    fun `the arrow of the picture has the size of the picture's zoom`() {
        showWalkedSession()
        fixture.receiveLocation(END, millisAfterStart = 90_000L)
        robot.waitForIdle().clickMapView(R.string.cd_switch_to_3d).waitForIdle()
        var pictured: Int? = null
        camera.onSnapshot = { pictured = fakeMap.markers.last { it.isOnMap }.icon?.width }

        robot.clickStop().waitForIdle().clickSheetSave().waitForIdle()

        assertEquals(MovingCamera.FITTED_ZOOM, camera.position.zoom)
        assertEquals(21, pictured, "the smallest arrow's width")
    }

    // endregion

    private companion object {
        /** A quarter of a dp at zoom 15: the map has its padding in whole pixels. */
        const val TOLERANCE = 1e-5
        const val FRAMES_OF_A_ZOOM = 180
        val ELSEWHERE = Coordinates(latitude = 52.050, longitude = 13.050)
    }
}
