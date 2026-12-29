package dev.roozbahani.trailmetrics.seam

import android.Manifest
import android.animation.ValueAnimator
import android.graphics.PointF
import android.graphics.Rect
import android.os.Build
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.BySelector
import androidx.test.uiautomator.UiDevice
import androidx.test.uiautomator.UiObject2
import androidx.test.uiautomator.Until
import dev.roozbahani.trailmetrics.LiveSessionRule
import dev.roozbahani.trailmetrics.MainActivity
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.MapViewMode
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.repository.MapViewModeRepository
import dev.roozbahani.trailmetrics.domain.tracking.StoredTrackingSession
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.koin.core.context.GlobalContext
import org.koin.core.context.loadKoinModules
import org.koin.dsl.module
import kotlin.math.abs
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertTrue
import kotlin.test.fail

/**
 * Where the location rests on the screen after each animated move of the Tracking map, with no fix after the move: a
 * user who stands still keeps what the move left (design/tracking/spec.md#tracking.recording-3d). Not provable on the
 * JVM: where a move that turns the map or changes its padding ends is the Maps SDK's own rule, which
 * `positionToAskFor` makes up for.
 */
@RunWith(AndroidJUnit4::class)
class TrackingMapViewSwitchTest {

    @get:Rule
    val fakeEdges = FakeEdgesRule()

    private val map = RestoredTrackingMap(fakeEdges)

    @After
    fun endSessionAndSystemBack() = map.close()

    @Test
    fun locationRestsInItsPlaceInPortrait() = assertPlaces(isLandscape = false, areAnimationsOn = true)

    @Test
    fun locationRestsInItsPlaceInLandscape() = assertPlaces(isLandscape = true, areAnimationsOn = true)

    @Test
    fun locationRestsInItsPlaceWithoutAnimations() = assertPlaces(isLandscape = false, areAnimationsOn = false)

    private fun assertPlaces(isLandscape: Boolean, areAnimationsOn: Boolean) = map.open(
        isLandscape,
        areAnimationsOn
    ) {
        map.resume()
        val flat = map.settledLocation("after Resume")

        map.switchTo("3D")
        val tilted = map.settledLocation("after 2D to 3D")
        val tolerance = RestoredTrackingMap.TOLERANCE_DP
        assertEquals(flat.x, tilted.x, tolerance, "2D to 3D: the location is at $tilted dp, in 2D it was at $flat")
        // In landscape the controls beside it leave the location less room.
        if (!isLandscape) {
            assertTrue(tilted.y > map.heightDp() * 2 / 3, "2D to 3D: not in the lower third, at $tilted dp")
        }
        assertFalse(map.isMovedByHand(), "the app's own move counted as one by hand")

        map.switchTo("2D")
        map.assertSamePlace(flat, map.settledLocation("after 3D to 2D"), "3D to 2D")

        map.switchTo("3D")
        map.pan()
        map.recenter()
        // The view stays the same in this move, as in one to a new fix: the SDK alone puts the location in its place.
        map.assertSamePlace(map.settledLocation("after Re-center"), tilted, "2D to 3D, against Re-center in 3D")

        // On a map moved by hand its middle stays, so there and back the location is where it was.
        map.pan()
        val moved = map.settledLocation("after a pan")
        map.switchTo("2D")
        map.settledLocation("after 3D to 2D on a moved map")
        map.switchTo("3D")
        val movedBack = map.settledLocation("after 2D to 3D on a moved map")
        map.assertSamePlace(moved, movedBack, "there and back on a moved map")
    }
}

/**
 * The app's Tracking screen on a stored paused session, opened by a test on the real map: what the tests of the map do
 * there and read from its pictures. The session is on the open sea, where the map has no tile that loads late.
 */
class RestoredTrackingMap(private val fakeEdges: FakeEdgesRule) {

    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    val device: UiDevice = UiDevice.getInstance(instrumentation)
    val packageName: String = instrumentation.targetContext.packageName
    private val density: Float = instrumentation.targetContext.resources.displayMetrics.density
    private val animatorScaleBefore = device.executeShellCommand("settings get global $ANIMATOR_SCALE").trim()

    fun close() {
        try {
            // Its service must not outlive the fakes it runs on.
            runBlocking { GlobalContext.get().get<TrackingSessionManager>().discard() }
        } finally {
            device.setOrientationNatural()
            device.unfreezeRotation()
            val restore = if (animatorScaleBefore == "null") "delete" else "put"
            val value = animatorScaleBefore.takeUnless { it == "null" }.orEmpty()
            device.executeShellCommand("settings $restore global $ANIMATOR_SCALE $value".trim())
        }
    }

    fun open(isLandscape: Boolean, areAnimationsOn: Boolean, steps: () -> Unit) {
        runBlocking { fakeEdges.edges.trackingSessionStore.save(STORED_SESSION) }
        loadKoinModules(module { single<MapViewModeRepository> { InMemoryMapViewMode() } })
        listOf(
            Manifest.permission.ACCESS_FINE_LOCATION,
            Manifest.permission.ACCESS_COARSE_LOCATION,
            Manifest.permission.POST_NOTIFICATIONS
        ).forEach { instrumentation.uiAutomation.grantRuntimePermission(packageName, it) }
        device.executeShellCommand("settings put global $ANIMATOR_SCALE ${if (areAnimationsOn) 1 else 0}")
        waitUntil("the animation setting did not reach the app") {
            ValueAnimator.areAnimatorsEnabled() == areAnimationsOn
        }
        ActivityScenario.launch(MainActivity::class.java).use {
            waitFor(By.text("Resume"), "the stored session is not offered")
            if (isLandscape) {
                device.setOrientationLandscape()
                waitUntil("the screen did not turn") { device.displayWidth > device.displayHeight }
            }
            steps()
        }
    }

    fun resume() {
        waitFor(By.text("Resume"), "no Resume").click()
        waitFor(By.text("Pause"), "the session does not record on")
    }

    fun recenter() = waitFor(By.text("Re-center"), "no Re-center").click()

    /** Whether the map offers Re-center. */
    fun isMovedByHand(): Boolean = isShown(By.text("Re-center"))

    /**
     * Read from the screen itself: Compose tells UiAutomator of no changed text or label (only a real accessibility
     * service), so without the clearing an old one can stay in UiAutomator's cache for the whole wait.
     */
    private fun isShown(selector: BySelector): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) instrumentation.uiAutomation.clearCache()
        return device.hasObject(selector.pkg(packageName))
    }

    fun switchTo(view: String) {
        waitFor(By.desc("Switch to $view"), "no $view button").click()
        waitUntil("the view did not switch to $view") { !isShown(By.desc("Switch to $view")) }
    }

    /** Up and to the left, where nothing covers the map and the location stays in view. */
    fun pan() {
        val (width, height) = device.displayWidth to device.displayHeight
        device.swipe(width * 4 / 10, height * 6 / 10, width * 3 / 10, height * 5 / 10, SWIPE_STEPS)
        waitFor(By.text("Re-center"), "the map did not move by hand")
    }

    fun assertSamePlace(expected: PointF, actual: PointF, move: String) = assertTrue(
        abs(expected.x - actual.x) <= TOLERANCE_DP && abs(expected.y - actual.y) <= TOLERANCE_DP,
        "$move: the location is at $actual dp, not at $expected, on ${widthDp()} x ${heightDp()}"
    )

    /** The center of the location's arrow in dp, once no pixel under the ticking time cell changed for [SETTLED_MS]. */
    fun settledLocation(step: String): PointF {
        val area = Rect(0, device.displayHeight * 2 / 5, device.displayWidth, device.displayHeight)
        val deadline = System.currentTimeMillis() + LiveSessionRule.WAIT_MS
        var last = capture()
        var sameSince = System.currentTimeMillis()
        while (System.currentTimeMillis() - sameSince < SETTLED_MS) {
            if (System.currentTimeMillis() > deadline) fail("the screen did not settle $step")
            val next = capture()
            if (!next.isSame(last, area)) sameSince = System.currentTimeMillis()
            last = next
        }
        return assertNotNull(last.locationShape(dark = false), "no location on the screen $step").center
    }

    fun capture() =
        ScreenPixels(checkNotNull(instrumentation.uiAutomation.takeScreenshot()) { "no screenshot" }, density)

    private fun widthDp() = device.displayWidth / density

    fun heightDp() = device.displayHeight / density

    fun waitFor(selector: BySelector, message: String): UiObject2 =
        assertNotNull(device.wait(Until.findObject(selector.pkg(packageName)), LiveSessionRule.WAIT_MS), message)

    fun waitUntil(message: String, condition: () -> Boolean) {
        val deadline = System.currentTimeMillis() + LiveSessionRule.WAIT_MS
        while (!condition()) {
            if (System.currentTimeMillis() > deadline) fail(message)
            device.waitForIdle()
        }
    }

    /** 2D at the launch, and nothing stored on the device. */
    private class InMemoryMapViewMode : MapViewModeRepository {
        private val mode = MutableStateFlow<MapViewMode?>(MapViewMode.TwoD)
        override val mapViewMode: StateFlow<MapViewMode?> = mode

        override suspend fun setMapViewMode(mode: MapViewMode) {
            this.mode.value = mode
        }
    }

    companion object {
        const val TOLERANCE_DP = 4f
        private const val ANIMATOR_SCALE = "animator_duration_scale"
        private const val SETTLED_MS = 1_000L
        private const val SWIPE_STEPS = 40

        /** Eastwards on the Atlantic, so the 3D view is also turned. */
        private val PATH = listOf(Coordinates(0.0, -30.004), Coordinates(0.0, -30.002), Coordinates(0.0, -30.0))
        private val STORED_SESSION = StoredTrackingSession(
            state = TrackingState.Paused(
                TrackingMetrics(
                    elapsedMillis = 200_000L,
                    lastUpdateElapsedRealtimeMillis = 200_000L,
                    distanceMeters = 445.0,
                    path = PATH
                )
            ),
            activityType = ActivityType.Running,
            startedAtEpochMillis = 1_760_100_000_000L,
            plannedRoute = emptyList()
        )
    }
}
