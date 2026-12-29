package dev.roozbahani.trailmetrics.feature.tracking

import android.Manifest
import android.animation.ValueAnimator
import android.graphics.Bitmap
import android.view.View
import android.view.ViewGroup
import androidx.activity.ComponentActivity
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performTouchInput
import androidx.core.graphics.Insets
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import androidx.lifecycle.Lifecycle
import com.google.android.gms.maps.MapView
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
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.util.ReflectionHelpers
import org.robolectric.util.ReflectionHelpers.ClassParameter
import kotlin.math.abs
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/** The location's marker and the camera on the real screen, frame by frame while the location moves. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], qualifiers = "en-rIE-w411dp-h891dp", shadows = [ShadowMapView::class])
class TrackingFollowingTest {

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

    /** A live session that went north to [NEXT], at rest; from here on the test moves the clock. */
    private fun showFollowedSession(mode: MapViewMode) {
        fixture.mapViewModeRepository.finishFirstRead(mode)
        robot.setContent(START, plannedRoutePoints = emptyList(), onNavigateBack = {}, inspectionMode = false)
            .waitForIdle()
        fixture.receiveFirstFixAtStart()
        fixture.receiveLocation(NEXT, millisAfterStart = 60_000L)
        robot.waitForIdle()
        camera.holdsAnimations = true
        composeRule.mainClock.autoAdvance = false
    }

    /** [icon] is the image of the solid arrow for its turn on the map: the same one while the map turns with it. */
    private data class Frame(val marker: LatLng, val camera: CameraPosition, val icon: Bitmap?)

    private fun nextFrames(count: Int): List<Frame> = List(count) {
        composeRule.mainClock.advanceTimeByFrame()
        composeRule.runOnIdle {
            val marker = fakeMap.markers.last { it.isOnMap }
            Frame(assertNotNull(marker.position), camera.position, marker.icon)
        }
    }

    /** The arrow is in its place in every frame, and keeps pointing the way it did at the first one of [frames]. */
    private fun assertAgree(frames: List<Frame>) {
        frames.forEachIndexed { index, frame ->
            val target = frame.camera.target
            assertEquals(frame.marker.latitude, target.latitude, TOLERANCE, "frame $index: $frame")
            assertEquals(frame.marker.longitude, target.longitude, TOLERANCE, "frame $index: $frame")
        }
        assertEquals(1, frames.map { it.icon }.distinct().size, "one image: the arrow does not turn on the map")
    }

    private fun assertAt(expected: Coordinates, actual: LatLng) {
        assertEquals(expected.latitude, actual.latitude, TOLERANCE, "at $actual")
        assertEquals(expected.longitude, actual.longitude, TOLERANCE, "at $actual")
    }

    private fun onMap(step: () -> Unit) {
        composeRule.runOnUiThread(step)
        nextFrames(2)
    }

    // region one move for the marker and the camera

    @Test
    fun `the arrow and the camera agree in every frame of a move with a turn`() {
        showFollowedSession(MapViewMode.ThreeD)

        fixture.receiveLocation(EAST_OF_NEXT, millisAfterStart = 90_000L)
        val frames = nextFrames(SETTLED_FRAMES)

        assertAgree(frames)
        assertTrue(frames.count { it.camera.bearing in 5f..85f } > 10, "the turn takes several frames")
        assertAt(EAST_OF_NEXT, frames.last().marker)
        assertEquals(90f, frames.last().camera.bearing, 0.1f)
    }

    @Test
    fun `the arrow and the camera agree in every frame of a move in 2D`() {
        showFollowedSession(MapViewMode.TwoD)

        fixture.receiveLocation(EAST_OF_NEXT, millisAfterStart = 90_000L)
        val frames = nextFrames(SETTLED_FRAMES)

        assertAgree(frames)
        assertTrue(frames.map { it.marker.longitude }.distinct().size > 10, "the way takes several frames")
        assertAt(EAST_OF_NEXT, frames.last().marker)
    }

    @Test
    fun `a fix during a move goes on from where the map is, without a jump and without a stop`() {
        showFollowedSession(MapViewMode.ThreeD)
        fixture.receiveLocation(EAST_OF_NEXT, millisAfterStart = 90_000L)
        val before = nextFrames(30)

        fixture.receiveLocation(FURTHER_EAST, millisAfterStart = 91_000L)
        val after = nextFrames(SETTLED_FRAMES)

        assertAgree(before + after)
        val longitudes = (before.takeLast(5) + after.take(30)).map { it.marker.longitude }
        val steps = longitudes.zipWithNext { a, b -> b - a }
        assertTrue(steps.all { it > 0 }, "the way goes on in every frame: $steps")
        val whole = FURTHER_EAST.longitude - NEXT.longitude
        assertTrue(steps.all { it < whole / 10 }, "no step is a jump: $steps")
        assertAt(FURTHER_EAST, after.last().marker)
    }

    @Test
    fun `nothing moves once the location is reached`() {
        showFollowedSession(MapViewMode.ThreeD)
        fixture.receiveLocation(EAST_OF_NEXT, millisAfterStart = 90_000L)
        nextFrames(SETTLED_FRAMES)
        val moves = camera.moves.size

        nextFrames(30)

        assertEquals(moves, camera.moves.size)
    }

    @Test
    fun `a location further away than the map shows is there at once, with the camera`() {
        showFollowedSession(MapViewMode.ThreeD)

        fixture.receiveLocation(FAR_AWAY, millisAfterStart = 600_000L)
        val frames = nextFrames(5)

        assertAgree(frames)
        assertAt(FAR_AWAY, frames.last().marker)
        assertTrue(frames.map { it.marker }.distinct().size <= 2, "one jump: $frames")
    }

    @Test
    fun `with the system's animations off the arrow and the camera jump together`() {
        setAnimatorDurationScale(0f)
        showFollowedSession(MapViewMode.ThreeD)

        fixture.receiveLocation(EAST_OF_NEXT, millisAfterStart = 90_000L)
        val frames = nextFrames(5)

        assertAgree(frames)
        val bearings = frames.map { it.camera.bearing }
        assertTrue(bearings.all { it == 0f || abs(it - 90f) < 0.1f }, "no frame between: $bearings")
        assertAt(EAST_OF_NEXT, frames.last().marker)
    }

    // endregion

    // region moved by hand

    @Test
    fun `on a map moved by hand the arrow still glides and the camera stays`() {
        showFollowedSession(MapViewMode.ThreeD)
        val panned = CameraPosition(LatLng(NEXT.latitude + 0.002, NEXT.longitude), camera.position.zoom, 60f, 0f)
        onMap { camera.startByHand() }
        onMap { camera.moveByHandTo(panned) }
        onMap { camera.comeToRest() }

        fixture.receiveLocation(EAST_OF_NEXT, millisAfterStart = 90_000L)
        val frames = nextFrames(SETTLED_FRAMES)

        assertEquals(setOf(panned), frames.map { it.camera }.toSet())
        assertTrue(frames.map { it.marker.longitude }.distinct().size > 10, "the arrow glides")
        assertAt(EAST_OF_NEXT, frames.last().marker)
        robot.assertRecenterShown(true)
    }

    @Test
    fun `a pan during a move stops the camera and not the arrow`() {
        showFollowedSession(MapViewMode.ThreeD)
        fixture.receiveLocation(EAST_OF_NEXT, millisAfterStart = 90_000L)
        nextFrames(20)
        val panned = CameraPosition(LatLng(NEXT.latitude + 0.002, NEXT.longitude), camera.position.zoom, 60f, 0f)
        onMap { camera.startByHand() }
        onMap { camera.moveByHandTo(panned) }
        onMap { camera.comeToRest() }

        val frames = nextFrames(SETTLED_FRAMES)

        assertEquals(setOf(panned), frames.map { it.camera }.toSet())
        assertAt(EAST_OF_NEXT, frames.last().marker)
    }

    @Test
    fun `a fix during a pinch waits for its end, and then the arrow and the camera go there together`() {
        showFollowedSession(MapViewMode.TwoD)
        onMap { camera.startByHand() }
        onMap { camera.moveByHandTo(CameraPosition(camera.position.target, 16f, 0f, 0f)) }

        fixture.receiveLocation(EAST_OF_NEXT, millisAfterStart = 90_000L)
        nextFrames(20).forEach { assertAt(NEXT, it.marker) }

        composeRule.runOnUiThread { camera.comeToRest() }
        val frames = nextFrames(SETTLED_FRAMES)
        assertAgree(frames)
        assertAt(EAST_OF_NEXT, frames.last().marker)
        assertEquals(16f, frames.last().camera.zoom)
    }

    // endregion

    // region the system's gestures

    @Test
    fun `a touch that begins in a system gesture area does not reach the map, in portrait and in landscape`() {
        showFollowedSession(MapViewMode.TwoD)
        assertSystemGesturesKeptFromMap()

        RuntimeEnvironment.setQualifiers("w891dp-h411dp-land")
        composeRule.mainClock.autoAdvance = true
        robot.recreateActivity()
        assertSystemGesturesKeptFromMap()
    }

    @Test
    fun `a touch that the background cut off does not hold back the fixes after the return`() {
        showFollowedSession(MapViewMode.ThreeD)
        // Less than a pan, and the map of a stopped screen never says that it came to rest.
        val touched = CameraPosition(LatLng(NEXT.latitude + 0.00003, NEXT.longitude), camera.position.zoom, 60f, 0f)
        onMap { camera.startByHand() }
        onMap { camera.moveByHandTo(touched) }

        composeRule.mainClock.autoAdvance = true
        camera.holdsAnimations = false
        composeRule.activityRule.scenario.moveToState(Lifecycle.State.CREATED)
        composeRule.activityRule.scenario.moveToState(Lifecycle.State.RESUMED)
        composeRule.waitForIdle()
        robot.assertRecenterShown(false)
        assertAt(NEXT, camera.position.target)

        fixture.receiveLocation(EAST_OF_NEXT, millisAfterStart = 90_000L)
        composeRule.waitForIdle()
        assertAt(EAST_OF_NEXT, camera.position.target)
    }

    private fun assertSystemGesturesKeptFromMap() {
        composeRule.mainClock.autoAdvance = true
        val window = composeRule.activity.window.decorView
        composeRule.runOnUiThread {
            val insets = WindowInsetsCompat.Builder()
                .setInsets(WindowInsetsCompat.Type.systemGestures(), Insets.of(LEFT, TOP, RIGHT, BOTTOM))
                .build()
            ViewCompat.dispatchApplyWindowInsets(window, insets)
        }
        composeRule.waitForIdle()
        val map = assertNotNull(window.find { it is MapView }, "the map")
        var touches = 0
        composeRule.runOnUiThread {
            map.setOnTouchListener { _, _ ->
                touches++
                false
            }
        }
        fun touchesAfter(x: Int, y: Int): Int {
            touches = 0
            composeRule.onRoot().performTouchInput {
                down(Offset(x.toFloat(), y.toFloat()))
                up()
            }
            composeRule.waitForIdle()
            return touches
        }
        val (width, height) = window.width to window.height
        // At the sides over the free part, above the zoom buttons; at the top and the bottom beside the card and the
        // controls.
        val inside = listOf(
            LEFT - 1 to height * 4 / 10,
            width - RIGHT to height * 4 / 10,
            width / 2 to 0,
            width / 2 to height - 1
        )
        inside.forEach { (x, y) -> assertEquals(0, touchesAfter(x, y), "a touch at $x, $y of $width x $height") }
        val beside = listOf(LEFT, width - RIGHT - 1).map { it to height * 4 / 10 }
        beside.forEach { (x, y) -> assertTrue(touchesAfter(x, y) > 0, "a touch at $x, $y of $width x $height") }
    }

    private fun View.find(isWanted: (View) -> Boolean): View? = if (isWanted(this)) {
        this
    } else {
        (this as? ViewGroup)?.let { group ->
            (0 until group.childCount).firstNotNullOfOrNull { group.getChildAt(it).find(isWanted) }
        }
    }

    // endregion

    private companion object {

        /** A quarter of a dp at zoom 15: the map has its padding in whole pixels. */
        const val TOLERANCE = 1e-5

        /** 4 s, longer than any move. */
        const val SETTLED_FRAMES = 250

        val EAST_OF_NEXT = Coordinates(latitude = 52.001, longitude = 13.002)
        val FURTHER_EAST = Coordinates(latitude = 52.001, longitude = 13.004)
        val FAR_AWAY = Coordinates(latitude = 52.001, longitude = 13.200)

        // In pixels, which are dp here. The system bars, and so the controls, have none.
        const val LEFT = 30
        const val TOP = 3
        const val RIGHT = 32
        const val BOTTOM = 20
    }
}
