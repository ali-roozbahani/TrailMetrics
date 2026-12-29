package dev.roozbahani.trailmetrics.seam

import android.graphics.PointF
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import androidx.test.uiautomator.Until
import dev.roozbahani.trailmetrics.LiveSessionRule
import dev.roozbahani.trailmetrics.MainActivity
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import org.junit.After
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.sin
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * The Tracking map while it follows a location that moves. Not provable on the JVM: whether the Maps SDK draws the
 * marker and the camera of one frame together, how it takes a gesture during a move, and which part of a system
 * gesture the system leaves to the app.
 */
@RunWith(AndroidJUnit4::class)
class TrackingFollowingTest {

    @get:Rule
    val fakeEdges = FakeEdgesRule()

    private val map = RestoredTrackingMap(fakeEdges)

    /** The end of the stored path, which leads east. */
    private var location = Coordinates(0.0, -30.0)

    @After
    fun endSessionAndSystemBack() = map.close()

    @Test
    fun arrowRestsInItsPlaceWhileTheMapMovesAndTurns() = onFollowedSession { place ->
        var farthest = place
        var pictures = 0
        HEADINGS.forEach { heading ->
            sendFixTowards(heading)
            val nextFixAt = System.currentTimeMillis() + FIX_INTERVAL_MS
            while (System.currentTimeMillis() < nextFixAt) {
                val shown = assertNotNull(map.capture().locationShape(dark = false), "no arrow in a move").center
                if (shown.distanceTo(place) > farthest.distanceTo(place)) farthest = shown
                pictures++
            }
        }

        assertTrue(pictures >= HEADINGS.size * 2, "only $pictures pictures of ${HEADINGS.size} moves")
        val distance = farthest.distanceTo(place)
        assertTrue(
            distance <= MOVING_TOLERANCE_DP,
            "the arrow was $distance dp from its place $place, at $farthest, in $pictures pictures"
        )
        map.assertSamePlace(place, map.settledLocation("after the last fix"), "after the moves")
    }

    @Test
    fun panDuringAMoveStopsTheFollowing() = onFollowedSession {
        repeat(2) { sendFixTowards(NORTH) }

        map.pan()

        val moved = map.settledLocation("after the pan")
        map.recenter()
        map.waitUntil("Re-center does not follow again") { !map.isMovedByHand() }
        val followed = map.settledLocation("after Re-center")
        assertTrue(moved.distanceTo(followed) > MOVING_TOLERANCE_DP, "the pan moved nothing")
    }

    @Test
    fun slowSwipeHomeLeavesTheMapFollowing() = onFollowedSession { place ->
        val mode = map.device.executeShellCommand("settings get secure navigation_mode").trim()
        assertEquals(GESTURE_NAVIGATION, mode, "this test needs gesture navigation on the emulator: navigation_mode")
        val (middle, height) = map.device.displayWidth / 2 to map.device.displayHeight

        // How much of a swipe the map would get before the system takes it differs from one speed to the next.
        SLOW_SWIPES_MS.forEach { millis ->
            // Not UiDevice.swipe: its events come so slowly that the map would get nearly none.
            map.device.executeShellCommand("input swipe $middle ${height - 9} $middle ${height / 2} $millis")
            assertTrue(
                map.device.wait(Until.gone(By.pkg(map.packageName)), LiveSessionRule.WAIT_MS),
                "the swipe of $millis ms did not go home"
            )
            map.device.executeShellCommand(
                "am start -a android.intent.action.MAIN -c android.intent.category.LAUNCHER " +
                    "-n ${map.packageName}/${MainActivity::class.java.name}"
            )
            map.waitFor(By.text("Pause"), "the session is not shown again")
            sendFixTowards(NORTH)

            val shown = map.settledLocation("after the return")
            assertFalse(map.isMovedByHand(), "the swipe home of $millis ms stopped the following")
            map.assertSamePlace(place, shown, "after the return from a swipe of $millis ms")
        }
    }

    /** Runs [steps] on a session that records in 3D, with the place its arrow rests at. */
    private fun onFollowedSession(steps: (PointF) -> Unit) = map.open(isLandscape = false, areAnimationsOn = true) {
        map.resume()
        map.switchTo("3D")
        steps(map.settledLocation("in 3D"))
    }

    /** The next fix, a second's way on by bicycle. */
    private fun sendFixTowards(heading: Double) {
        val angle = Math.toRadians(heading)
        location = Coordinates(
            latitude = location.latitude + STEP_DEGREES * cos(angle),
            longitude = location.longitude + STEP_DEGREES * sin(angle)
        )
        val fix = LocationUpdate.Success(location, speedMetersPerSecond = null, accuracyMeters = null)
        assertTrue(fakeEdges.edges.location.send(fix), "the fix was not taken")
    }

    private fun PointF.distanceTo(other: PointF) = hypot(x - other.x, y - other.y)

    private companion object {
        /** Straight on, a turn to the north, and straight on again. */
        val HEADINGS = listOf(90.0, 90.0, 60.0, 30.0, 0.0, 0.0)
        const val NORTH = 0.0
        const val FIX_INTERVAL_MS = 1_000L

        /** 8 m at the equator. */
        const val STEP_DEGREES = 7.2e-5
        const val MOVING_TOLERANCE_DP = 4f
        const val GESTURE_NAVIGATION = "2"
        val SLOW_SWIPES_MS = listOf(600, 1_000, 800)
    }
}
