package dev.roozbahani.trailmetrics.feature.tracking

import android.Manifest
import androidx.activity.ComponentActivity
import androidx.compose.ui.test.junit4.createAndroidComposeRule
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
import kotlin.test.assertEquals

/** What the map's camera does on the real screen, over a map whose camera moves ([MovingCamera]). */
@RunWith(RobolectricTestRunner::class)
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
        FakeGoogleMap.uninstallFactories()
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

    private companion object {
        const val TOLERANCE = 1e-6
    }
}
