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
 * Zoom in and Zoom out of `design/tracking/spec.md`, "Behaviour", and the size that the arrow and the lines have at
 * each zoom, over a map whose camera moves ([MovingCamera]). Where the buttons are: `TrackingScreenLayoutTest` and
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

    // region the size of the arrow and the lines

    private fun arrow() = assertNotNull(fakeMap.markers.last { it.isOnMap }.icon, "the arrow is a bitmap")

    /** In dp: the screen has one pixel for each. */
    private fun lineWidths() = fakeMap.polylines.map { it.width }.toSet()

    @Test
    fun `in 2D the arrow and the lines grow and shrink with the zoom, between 0_6 and 1_4`() {
        showWalkedSession()
        assertArrowIs(width = 26, height = 31)
        assertEquals(setOf(8f), lineWidths())

        press("Zoom in")
        assertArrowIs(width = 31, height = 38)
        assertEquals(setOf(9.6f), lineWidths())
        zoomTo(20f)
        assertArrowIs(width = 36, height = 44)
        assertEquals(setOf(11.2f), lineWidths())
        zoomTo(12f)
        assertArrowIs(width = 16, height = 19)
        assertEquals(setOf(4.8f), lineWidths())
    }

    @Test
    fun `3D has the factor 1 at its own opening zoom`() {
        showWalkedSession()
        robot.clickMapView(R.string.cd_switch_to_3d).waitForIdle()
        assertArrowIs(width = 64, height = 66)
        assertEquals(setOf(8f), lineWidths())

        press("Zoom out")
        assertArrowIs(width = 51, height = 53)
        assertEquals(setOf(6.4f), lineWidths())
        zoomTo(20f)
        assertArrowIs(width = 90, height = 92)
        assertEquals(setOf(11.2f), lineWidths())
    }

    @Test
    fun `on the way from 2D to 3D and back the arrow and the lines keep their size`() {
        showWalkedSession()
        composeRule.mainClock.autoAdvance = false
        listOf(R.string.cd_switch_to_3d, R.string.cd_switch_to_2d).forEach { button ->
            robot.clickMapView(button)
            val widths = List(FRAMES_OF_A_ZOOM) {
                composeRule.mainClock.advanceTimeByFrame()
                composeRule.runOnIdle { lineWidths() }
            }.distinct()

            assertEquals(listOf(setOf(8f)), widths)
        }
        assertEquals(DEFAULT_ZOOM, camera.position.zoom)
    }

    @Test
    fun `on the way of a zoom the arrow and each line are drawn again only for another step`() {
        showWalkedSession()
        val before = fakeMap.polylines.sumOf { it.widthChanges }
        composeRule.mainClock.autoAdvance = false
        composeRule.onNodeWithContentDescription("Zoom in").performClick()
        val images = List(FRAMES_OF_A_ZOOM) {
            composeRule.mainClock.advanceTimeByFrame()
            composeRule.runOnIdle { arrow() }
        }.distinct()

        assertTrue(images.size in 5..11, "${images.size} images between zoom 15 and 16")
        val changes = fakeMap.polylines.sumOf { it.widthChanges } - before
        assertTrue(changes in 5..10 * fakeMap.polylines.size, "$changes changes of ${fakeMap.polylines.size} lines")
    }

    @Test
    fun `a new location at the same zoom changes no width`() {
        showWalkedSession()
        val before = fakeMap.polylines.sumOf { it.widthChanges }

        fixture.receiveLocation(END, millisAfterStart = 90_000L)
        robot.waitForIdle()

        assertEquals(before, fakeMap.polylines.sumOf { it.widthChanges })
    }

    @Test
    fun `the picture has the sizes of the factor 1, whatever its zoom`() {
        showWalkedSession()
        fixture.receiveLocation(END, millisAfterStart = 90_000L)
        robot.waitForIdle().clickMapView(R.string.cd_switch_to_3d).waitForIdle()
        press("Zoom in")
        assertEquals(setOf(9.6f), lineWidths())
        var pictured: Pair<Int, Set<Float>>? = null
        camera.onSnapshot = { pictured = arrow().width to lineWidths() }

        robot.clickStop().waitForIdle().clickSheetSave().waitForIdle()

        assertEquals(MovingCamera.FITTED_ZOOM, camera.position.zoom)
        assertEquals(26 to setOf(8f), pictured)
    }

    // endregion

    private companion object {
        /** A quarter of a dp at zoom 15: the map has its padding in whole pixels. */
        const val TOLERANCE = 1e-5
        const val FRAMES_OF_A_ZOOM = 180
        val ELSEWHERE = Coordinates(latitude = 52.050, longitude = 13.050)
    }
}
