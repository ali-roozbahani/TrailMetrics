package dev.roozbahani.trailmetrics.feature.tracking

import android.Manifest
import android.animation.ValueAnimator
import android.content.res.Configuration
import androidx.activity.ComponentActivity
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import com.google.android.gms.maps.model.CameraPosition
import com.google.android.gms.maps.model.LatLng
import dev.roozbahani.trailmetrics.core.testing.FakeGoogleMap
import dev.roozbahani.trailmetrics.core.testing.ShadowMapView
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.MapViewMode
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.route.DrawnPath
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
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import org.robolectric.util.ReflectionHelpers
import org.robolectric.util.ReflectionHelpers.ClassParameter
import kotlin.math.abs
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/** What the map's camera does on the real screen, over a map whose camera moves ([MovingCamera]). */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE) // Text has its real width only with it, and so the card its height.
@Config(sdk = [35], qualifiers = "en-rIE-w411dp-h891dp", shadows = [ShadowMapView::class])
class TrackingScreenCameraTest {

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

    /** Opens the screen on a stored paused session, which walked [START], [NEXT] and [END]. */
    private fun showRestoredSession(): TrackingScreenRobot {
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
        return showScreen()
    }

    private fun assertCameraAt(expected: Coordinates) = assertTargetAt(expected.latitude, expected.longitude)

    private fun assertTargetAt(latitude: Double, longitude: Double) {
        assertEquals(latitude, camera.position.target.latitude, TOLERANCE, "the camera is at ${camera.position}")
        assertEquals(longitude, camera.position.target.longitude, TOLERANCE, "the camera is at ${camera.position}")
    }

    /** The middle of the restored path: all of it is in view, not its last point in the centre. */
    private fun assertWholePathShown() = assertCameraAt(NEXT)

    @Test
    fun `a session that records when its path is first seen is followed, also with two points already`() {
        fixture.sessionManager.start(START, ActivityType.Running, emptyList())
        fixture.receiveLocation(NEXT, millisAfterStart = 0L)

        showScreen()
        assertCameraAt(NEXT)

        robot.clickPause().waitForIdle().clickResume().waitForIdle()
        assertCameraAt(NEXT)
    }

    @Test
    fun `a restored session is shown whole while paused, and Resume follows the location at once`() {
        showRestoredSession()
        assertWholePathShown()

        robot.clickResume().waitForIdle()

        assertCameraAt(END)
    }

    // region following

    @Test
    fun `2D follows each location north up, and the app's own moves never show Re-center`() {
        showScreen()
        fixture.receiveFirstFixAtStart()
        fixture.receiveLocation(FAR_EAST, millisAfterStart = 60_000L)
        robot.waitForIdle().assertRecenterShown(false)

        assertCameraAt(FAR_EAST)
        assertView(tilt = 0f, bearing = 0f)
        assertEquals(15f, camera.position.zoom)
        val onTheWay = camera.moves.map { it.position.target.longitude }.filter { it in 13.001..13.009 }
        assertTrue(onTheWay.size > 10, "the camera glides: $onTheWay")
    }

    @Test
    fun `3D is tilted, turned along the path and has buildings, and 2D has a flat arrow along the path`() {
        fixture.mapViewModeRepository.finishFirstRead(MapViewMode.ThreeD)
        fixture.sessionManager.start(START, ActivityType.Running, emptyList())
        fixture.receiveFirstFixAtStart()
        fixture.receiveLocation(FAR_EAST, millisAfterStart = 60_000L)
        showScreen()

        assertCameraAt(FAR_EAST)
        assertView(tilt = 60f, bearing = 90f)
        // Upright on the screen: the map turns, and the image has the arrow's turn on it.
        val solid = fakeMap.markers.last { it.isOnMap }
        assertEquals(false to 0f, solid.isFlat to solid.rotation)
        assertEquals(true, fakeMap.buildingsEnabled)

        robot.clickMapView(R.string.cd_switch_to_2d).waitForIdle()
        assertCameraAt(FAR_EAST)
        assertView(tilt = 0f, bearing = 0f)
        val flat = fakeMap.markers.last { it.isOnMap }
        assertTrue(flat.isFlat)
        assertEquals(90f, flat.rotation, 0.1f)
        assertEquals(false, fakeMap.buildingsEnabled)
    }

    @Test
    fun `3D has the location in the lower third and 2D in the middle of the free part`() {
        showScreen()
        fixture.receiveFirstFixAtStart()
        robot.waitForIdle()
        val flat = assertNotNull(fakeMap.padding)

        robot.clickMapView(R.string.cd_switch_to_3d).waitForIdle()

        val tilted = assertNotNull(fakeMap.padding)
        val height = composeRule.activity.window.decorView.height
        val locationY = (tilted[TOP] + height - tilted[BOTTOM]) / 2
        assertTrue(locationY > height * 2 / 3, "the location is at $locationY of $height")
        assertEquals(flat[BOTTOM], tilted[BOTTOM], "the logo stays where it is")

        robot.clickMapView(R.string.cd_switch_to_2d).waitForIdle()
        assertEquals(flat, fakeMap.padding)
    }

    @Test
    fun `with the system's animations off the camera is not animated`() {
        setAnimatorDurationScale(0f)
        showScreen()
        fixture.receiveFirstFixAtStart()
        fixture.receiveLocation(NEXT, millisAfterStart = 60_000L)
        robot.waitForIdle()
        val latitudes = camera.moves.map { it.position.target.latitude }
        assertTrue(
            latitudes.all { abs(it - START.latitude) < TOLERANCE || abs(it - NEXT.latitude) < TOLERANCE },
            "nothing between two locations: $latitudes"
        )

        robot.clickMapView(R.string.cd_switch_to_3d).waitForIdle()

        assertCameraAt(NEXT)
        assertEquals(setOf(0f, 60f), camera.moves.map { it.position.tilt }.toSet())
        assertTrue(camera.moves.none { it.isAnimated }, "the moves: ${camera.moves}")
    }

    @Test
    fun `Pause moves nothing`() {
        showWalkedSession()
        val moves = camera.moves.size

        robot.clickPause().waitForIdle()

        assertEquals(moves, camera.moves.size)
    }

    @Test
    fun `the map stays at the last location when its session ends elsewhere`() {
        showWalkedSession()

        fixture.discardSessionElsewhere()
        robot.waitForIdle()

        assertCameraAt(NEXT)
    }

    // endregion

    // region moved by hand

    @Test
    fun `a pan stops the following until Re-center, which follows at the current zoom`() {
        showWalkedSession()

        moveByHand(positionAt(ELSEWHERE, zoom = 13f))
        robot.assertRecenterShown(true)
        fixture.receiveLocation(END, millisAfterStart = 90_000L)
        robot.waitForIdle()
        assertCameraAt(ELSEWHERE)

        robot.clickRecenter().waitForIdle().assertRecenterShown(false)
        assertCameraAt(END)
        assertEquals(13f, camera.position.zoom)
    }

    @Test
    fun `a rotation and a tilt by hand stop the following`() {
        showWalkedSession()
        val followed = camera.position
        listOf(
            CameraPosition(followed.target, followed.zoom, 0f, 40f),
            CameraPosition(followed.target, followed.zoom, 30f, 0f)
        ).forEach { turned ->
            moveByHand(turned)
            robot.assertRecenterShown(true).clickRecenter().waitForIdle().assertRecenterShown(false)
            assertView(tilt = 0f, bearing = 0f)
        }
    }

    @Test
    fun `a pinch zoom alone keeps following at the new zoom`() {
        showWalkedSession()
        val target = LatLng(NEXT.latitude, NEXT.longitude + 0.0005)

        moveByHand(CameraPosition(target, 17f, 0f, 3f))

        robot.assertRecenterShown(false)
        assertCameraAt(NEXT)
        assertView(tilt = 0f, bearing = 0f)
        fixture.receiveLocation(END, millisAfterStart = 90_000L)
        robot.waitForIdle()
        assertCameraAt(END)
        assertEquals(17f, camera.position.zoom)
    }

    @Test
    fun `each view keeps its own zoom, and a pinch changes only the one it happens in`() {
        showWalkedSession()
        moveByHand(CameraPosition(camera.position.target, 14f, 0f, 0f))
        assertEquals(14f, camera.position.zoom)

        robot.clickMapView(R.string.cd_switch_to_3d).waitForIdle()
        assertEquals(17.5f, camera.position.zoom)
        moveByHand(CameraPosition(camera.position.target, 18f, 60f, 0f))
        robot.assertRecenterShown(false).recreateActivity()
        assertEquals(18f, camera.position.zoom)

        robot.clickMapView(R.string.cd_switch_to_2d).waitForIdle()
        assertEquals(14f, camera.position.zoom)
        robot.clickMapView(R.string.cd_switch_to_3d).waitForIdle()
        assertEquals(18f, camera.position.zoom)
        assertCameraAt(NEXT)
    }

    @Test
    fun `a pan on the way to 3D changes neither zoom`() {
        showWalkedSession()
        composeRule.mainClock.autoAdvance = false
        robot.clickMapView(R.string.cd_switch_to_3d)
        repeat(20) { composeRule.mainClock.advanceTimeByFrame() }
        val onTheWay = composeRule.runOnIdle { camera.position }
        assertTrue(onTheWay.zoom > 15.1f && onTheWay.zoom < 17.4f, "on the way: $onTheWay")
        composeRule.runOnUiThread {
            camera.startByHand()
            camera.moveByHandTo(onTheWay)
        }
        composeRule.mainClock.advanceTimeByFrame()
        val panned = LatLng(ELSEWHERE.latitude, ELSEWHERE.longitude)
        composeRule.runOnUiThread {
            camera.moveByHandTo(CameraPosition(panned, onTheWay.zoom, onTheWay.tilt, onTheWay.bearing))
            camera.comeToRest()
        }
        composeRule.mainClock.autoAdvance = true
        robot.waitForIdle().assertRecenterShown(true).clickRecenter().waitForIdle()

        assertEquals(17.5f, camera.position.zoom)
        robot.clickMapView(R.string.cd_switch_to_2d).waitForIdle()
        assertEquals(15f, camera.position.zoom)
    }

    @Test
    fun `a pan that is told before the last step to 3D is no pinch`() {
        showWalkedSession()
        composeRule.mainClock.autoAdvance = false
        robot.clickMapView(R.string.cd_switch_to_3d)
        repeat(20) { composeRule.mainClock.advanceTimeByFrame() }
        val told = composeRule.runOnIdle { camera.position }
        camera.isAppMoveUntold = true
        repeat(3) { composeRule.mainClock.advanceTimeByFrame() }
        val shown = composeRule.runOnIdle { camera.position }
        assertTrue(shown.zoom > told.zoom + 0.05f, "told: $told, shown: $shown")

        composeRule.runOnUiThread { camera.startByHand() }
        composeRule.mainClock.advanceTimeByFrame()
        composeRule.runOnUiThread {
            // Some 70 dp.
            val panned = LatLng(shown.target.latitude + 0.0005, shown.target.longitude)
            camera.moveByHandTo(CameraPosition(panned, shown.zoom, shown.tilt, shown.bearing))
        }
        composeRule.mainClock.advanceTimeByFrame()
        composeRule.runOnUiThread { camera.comeToRest() }
        camera.isAppMoveUntold = false
        composeRule.mainClock.autoAdvance = true
        robot.waitForIdle().assertRecenterShown(true).clickRecenter().waitForIdle()

        assertEquals(17.5f, camera.position.zoom)
    }

    @Test
    fun `a location that comes during a pinch waits for its end`() {
        showWalkedSession()
        onMap { camera.startByHand() }
        onMap { camera.moveByHandTo(positionAt(NEXT, zoom = 16f)) }
        val moves = camera.moves.size

        fixture.receiveLocation(END, millisAfterStart = 90_000L)
        robot.waitForIdle()
        assertEquals(moves, camera.moves.size)

        onMap { camera.comeToRest() }
        assertCameraAt(END)
    }

    @Test
    fun `the other view of a map moved by hand turns it in its place and does not follow`() {
        showWalkedSession()
        moveByHand(positionAt(ELSEWHERE, zoom = 16f))

        robot.clickMapView(R.string.cd_switch_to_3d).waitForIdle().assertRecenterShown(true)

        assertCameraAt(ELSEWHERE)
        assertView(tilt = 60f, bearing = 0f)
        assertEquals(17.5f, camera.position.zoom, "3D has a zoom of its own")
        fixture.receiveLocation(END, millisAfterStart = 90_000L)
        robot.waitForIdle()
        assertCameraAt(ELSEWHERE)
    }

    @Test
    fun `there and back between the views leaves a map moved by hand where it is, also with the animations off`() {
        setAnimatorDurationScale(0f)
        showWalkedSession()
        moveByHand(positionAt(ELSEWHERE, zoom = 16f))

        robot.clickMapView(R.string.cd_switch_to_3d).waitForIdle()
        assertCameraAt(ELSEWHERE)
        robot.clickMapView(R.string.cd_switch_to_2d).waitForIdle()
        assertCameraAt(ELSEWHERE)
    }

    @Test
    fun `Resume leaves a map moved by hand where it is`() {
        showRestoredSession()
        moveByHand(positionAt(ELSEWHERE, zoom = 13f))

        robot.clickResume().waitForIdle().assertRecenterShown(true)

        assertCameraAt(ELSEWHERE)
    }

    // endregion

    // region a recreated screen

    @Test
    fun `a turn of the phone keeps the chosen view and the stopped following`() {
        showWalkedSession()
        robot.clickMapView(R.string.cd_switch_to_3d).waitForIdle()
        val panned = CameraPosition(LatLng(ELSEWHERE.latitude, ELSEWHERE.longitude), camera.position.zoom, 60f, 0f)
        moveByHand(panned)
        robot.assertRecenterShown(true)
        val moves = camera.moves.size

        robot.recreateActivity().assertRecenterShown(true).assertMapViewButton(R.string.cd_switch_to_2d)

        // maps-compose puts the new map where the saved camera is; nothing else moves it.
        assertEquals(setOf(panned), camera.moves.drop(moves).map { it.position }.toSet())
    }

    @Test
    fun `a turn to landscape keeps the session, the open sheet and a stopped following in its place`() {
        // Only that nothing asks the new map for another place: on the SDK's map the padding set after the turn still
        // moves the target.
        camera.ignoresPadding = true
        showWalkedSession()
        robot.clickMapView(R.string.cd_switch_to_3d).waitForIdle()
        val panned = CameraPosition(LatLng(ELSEWHERE.latitude, ELSEWHERE.longitude), camera.position.zoom, 60f, 0f)
        moveByHand(panned)
        robot.assertRecenterShown(true)
        robot.clickStop().waitForIdle().assertStopSheetShown()

        turnToLandscape()

        robot.assertStopSheetShown().closeStopSheet()
        robot.assertRecording().assertRecenterShown(true).assertMapViewButton(R.string.cd_switch_to_2d)
        assertEquals(panned, camera.position)
    }

    @Test
    fun `a turn to landscape follows a followed location in the new layout`() {
        showWalkedSession()
        moveByHand(CameraPosition(camera.position.target, 17f, 0f, 0f))
        val portrait = fakeMap.padding

        turnToLandscape()

        assertTrue(portrait != fakeMap.padding, "the map has the padding of the new layout")
        assertCameraAt(NEXT)
        assertEquals(17f, camera.position.zoom)
        fixture.receiveLocation(END, millisAfterStart = 90_000L)
        robot.waitForIdle().assertRecenterShown(false)
        assertCameraAt(END)
    }

    @Test
    fun `a turn of the phone leaves a restored path whole and a followed session followed, also when paused`() {
        showRestoredSession().recreateActivity()
        assertWholePathShown()

        robot.clickResume().waitForIdle()
        moveByHand(CameraPosition(camera.position.target, 17f, 0f, 0f))
        robot.clickPause().waitForIdle().recreateActivity()

        assertCameraAt(END)
        assertEquals(17f, camera.position.zoom)
    }

    @Test
    fun `a screen rebuilt after process death shows its restored path whole`() {
        val metrics = TrackingMetrics(
            elapsedMillis = 30_000L,
            lastUpdateElapsedRealtimeMillis = 30_000L,
            distanceMeters = 222.0,
            path = WALKED_ROUTE
        )
        var compositions = 0
        var rebuilt by mutableStateOf(TrackingScreenState(isRestoring = true))
        val drawnPath = DrawnPath.of(emptyList()).after(metrics)
        val live = TrackingScreenState(trackingState = TrackingState.Tracking(metrics), drawnPath = drawnPath)
        val restoration = StateRestorationTester(composeRule)
        restoration.setContent {
            val composition = remember { ++compositions }
            TrackingScreen(
                state = if (composition == 1) live else rebuilt,
                liveValues = TrackingLiveValues(elapsedMillis = { 0L }, compassHeading = { null }),
                onAction = {},
                initialStartPoint = START,
                snackBarHostState = remember { SnackbarHostState() },
                platformActions = TrackingPlatformActions({}, { null }, {})
            )
        }
        composeRule.waitForIdle()
        assertCameraAt(END)

        restoration.emulateSavedInstanceStateRestore()
        rebuilt = TrackingScreenState(trackingState = TrackingState.Paused(metrics), drawnPath = drawnPath)
        composeRule.waitForIdle()

        assertEquals(2, compositions)
        assertWholePathShown()
    }

    // endregion

    // region after a failed save

    /** Opens the stop sheet, saves, lets the save fail and closes the sheet again. */
    private fun failToSave() {
        fixture.activityHistoryRepository.saveActivityFailure = IllegalStateException("disk full")
        robot.clickStop().waitForIdle().clickSheetSave().waitForIdle()
        assertEquals(MovingCamera.FITTED_ZOOM, camera.position.zoom, "the picture's camera")
        assertEquals(false, camera.settings["setScrollGesturesEnabled"], "nobody moves the map under the picture")
        composeRule.runOnUiThread { fakeMap.deliverSnapshot(null) }
        robot.waitForIdle()
    }

    @Test
    fun `after a failed save the map follows again at the user's zoom`() {
        showWalkedSession()
        fixture.receiveLocation(END, millisAfterStart = 90_000L)
        robot.waitForIdle().clickMapView(R.string.cd_switch_to_3d).waitForIdle()
        moveByHand(CameraPosition(camera.position.target, 17f, 60f, 0f))
        val before = camera.position to fakeMap.padding

        failToSave()

        val (position, padding) = before
        assertTargetAt(position.target.latitude, position.target.longitude)
        assertView(tilt = position.tilt, bearing = position.bearing)
        assertEquals(position.zoom to padding, camera.position.zoom to fakeMap.padding)
        assertEquals(true, camera.settings["setScrollGesturesEnabled"])
    }

    @Test
    fun `after a failed save a map moved by hand is where the user had left it`() {
        showWalkedSession()
        fixture.receiveLocation(END, millisAfterStart = 90_000L)
        robot.waitForIdle()
        moveByHand(positionAt(ELSEWHERE, zoom = 13f))

        failToSave()

        assertEquals(positionAt(ELSEWHERE, zoom = 13f), camera.position)
        robot.assertRecenterShown(true)
    }

    // endregion

    /** A live session at [NEXT], followed. */
    private fun showWalkedSession(): TrackingScreenRobot {
        showScreen()
        fixture.receiveFirstFixAtStart()
        fixture.receiveLocation(NEXT, millisAfterStart = 60_000L)
        return robot.waitForIdle()
    }

    private fun positionAt(coordinates: Coordinates, zoom: Float) =
        CameraPosition.fromLatLngZoom(LatLng(coordinates.latitude, coordinates.longitude), zoom)

    private fun turnToLandscape() {
        RuntimeEnvironment.setQualifiers("w891dp-h411dp-land")
        robot.recreateActivity()
        assertEquals(Configuration.ORIENTATION_LANDSCAPE, composeRule.activity.resources.configuration.orientation)
    }

    private fun assertView(tilt: Float, bearing: Float) {
        assertEquals(tilt, camera.position.tilt, 0.1f, "the camera is at ${camera.position}")
        assertEquals(bearing, camera.position.bearing, 0.1f, "the camera is at ${camera.position}")
    }

    /** Each step on its own, so the screen sees the map between two of them, as on a device. */
    private fun onMap(step: () -> Unit) {
        composeRule.runOnUiThread(step)
        composeRule.waitForIdle()
    }

    private fun moveByHand(to: CameraPosition) {
        onMap { camera.startByHand() }
        onMap { camera.moveByHandTo(to) }
        onMap { camera.comeToRest() }
    }

    private companion object {

        /** A quarter of a dp at zoom 15: the map has its padding in whole pixels. */
        const val TOLERANCE = 1e-5
        const val TOP = 1
        const val BOTTOM = 3
        val FAR_EAST = Coordinates(latitude = 52.000, longitude = 13.010)
        val ELSEWHERE = Coordinates(latitude = 52.050, longitude = 13.050)
    }
}
