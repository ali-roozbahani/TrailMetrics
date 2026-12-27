package dev.roozbahani.trailmetrics.feature.tracking

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.activity.result.contract.ActivityResultContracts.RequestMultiplePermissions
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.lifecycle.Lifecycle
import dev.roozbahani.trailmetrics.core.error.RouteUiError
import dev.roozbahani.trailmetrics.core.error.stringRes
import dev.roozbahani.trailmetrics.core.ui.permission.LOCATION_PERMISSIONS
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.RouteError
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.feature.tracking.TrackingScreenFixture.Companion.NEXT
import dev.roozbahani.trailmetrics.feature.tracking.TrackingScreenFixture.Companion.START
import dev.roozbahani.trailmetrics.feature.tracking.TrackingScreenFixture.Companion.WALKED_ROUTE
import dev.roozbahani.trailmetrics.core.testing.FakeGoogleMap
import kotlinx.coroutines.CompletableDeferred
import org.junit.After
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowActivity
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * How [TrackingRoot] starts a recording when it opens, what it shows when it cannot, and when it asks for which
 * permission: with the real [TrackingViewModel] on fakes, as [TrackingScreenTest].
 */
@RunWith(RobolectricTestRunner::class)
// A phone-sized screen and an English locale, as in TrackingScreenTest.
@Config(sdk = [35], qualifiers = "en-rIE-w411dp-h891dp")
class TrackingScreenStartTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private val fixture = TrackingScreenFixture()
    private val robot = TrackingScreenRobot(composeRule)
    private var navigateBackCalls = 0

    @Before
    fun setUp() {
        // The map is not rendered here, so no Maps SDK is initialized, as when Google Play services is missing.
        FakeGoogleMap.uninstallFactories()
        fixture.setUp()
    }

    @After
    fun tearDown() {
        fixture.tearDown()
    }

    /**
     * The screen as Route's Start opens it: it starts by itself. With [notificationsGranted], the notification
     * permission is granted already, so nothing is asked about it.
     */
    private fun showScreen(notificationsGranted: Boolean = true): TrackingScreenRobot {
        if (notificationsGranted) {
            shadowOf(composeRule.activity.application).grantPermissions(Manifest.permission.POST_NOTIFICATIONS)
        }
        return robot.setContent(
            startPoint = START,
            plannedRoutePoints = WALKED_ROUTE,
            onNavigateBack = { navigateBackCalls++ }
        )
    }

    private fun grantLocationPermission() {
        shadowOf(composeRule.activity.application).grantPermissions(*LOCATION_PERMISSIONS)
    }

    /** Opens the screen with the permission granted, which starts a session; it has no fix yet. */
    private fun showStartedSession(): TrackingScreenRobot {
        grantLocationPermission()
        return showScreen().waitForIdle()
    }

    /** Opens the screen without the location permission and answers its disclosure, then the system, with a refusal. */
    private fun showRefusedLocation(notificationsGranted: Boolean = true): TrackingScreenRobot {
        showScreen(notificationsGranted).waitForIdle().clickLocationContinue().waitForIdle()
        answerLocationPermissionRequest(granted = false)
        return robot.waitForIdle()
    }

    /** As the system answers once it no longer asks (true: it asks again, and wants an explanation first). */
    private fun setLocationRationaleDue(isDue: Boolean) {
        val packageManager = shadowOf(composeRule.activity.packageManager)
        LOCATION_PERMISSIONS.forEach { packageManager.setShouldShowRequestPermissionRationale(it, isDue) }
    }

    private fun storeSession(state: TrackingState) {
        fixture.store.stored = state
        fixture.store.storedActivityType = ActivityType.Cycling
        fixture.store.storedStartedAtEpochMillis = TrackingScreenFixture.STARTED_AT
    }

    private fun trackingState(): TrackingState = fixture.sessionManager.currentState.value

    private fun lastPermissionRequest(): ShadowActivity.PermissionsRequest? =
        shadowOf(composeRule.activity).lastRequestedPermission

    private fun lastRequestedPermissions(): Array<String> =
        assertNotNull(lastPermissionRequest(), "a permission request").requestedPermissions

    // region the start on opening and the location permission

    @Test
    fun `the screen opened from Route records without a tap`() {
        showStartedSession().assertTrackingControls()

        val tracking = assertIs<TrackingState.Tracking>(trackingState())
        assertEquals(listOf(START), tracking.metrics.path)
        assertEquals(1, fixture.trackingServiceLauncher.startCalls)
        assertNull(lastPermissionRequest(), "no permission request")
    }

    @Test
    fun `the screen records with only the coarse location permission granted`() {
        shadowOf(composeRule.activity.application).grantPermissions(Manifest.permission.ACCESS_COARSE_LOCATION)

        showScreen().waitForIdle().assertTrackingControls()

        assertIs<TrackingState.Tracking>(trackingState())
        assertNull(lastPermissionRequest(), "no permission request")
    }

    @Test
    fun `nothing is asked or started while the stored session is read`() {
        val loadGate = CompletableDeferred<Unit>()
        fixture.store.loadGate = loadGate

        showScreen().waitForIdle().assertNoControls().assertLocationDisclosureNotShown()
        assertEquals(TrackingState.Idle, trackingState())

        grantLocationPermission()
        loadGate.complete(Unit)
        robot.waitForIdle().assertTrackingControls()
        assertEquals(1, fixture.trackingServiceLauncher.startCalls)
    }

    @Test
    fun `an app that left the screen before the stored session was read starts only once it is visible`() {
        val loadGate = CompletableDeferred<Unit>()
        fixture.store.loadGate = loadGate
        showStartedSession()
        composeRule.activityRule.scenario.moveToState(Lifecycle.State.CREATED)

        loadGate.complete(Unit)
        robot.waitForIdle()
        assertEquals(0, fixture.trackingServiceLauncher.startCalls, "the service started from the background")

        composeRule.activityRule.scenario.moveToState(Lifecycle.State.RESUMED)
        robot.waitForIdle().assertTrackingControls()
        assertEquals(1, fixture.trackingServiceLauncher.startCalls)
    }

    @Test
    fun `a rotation does not start a second session`() {
        showStartedSession()
        fixture.receiveFirstFixAtStart()

        robot.recreateActivity().assertRecording()

        assertEquals(1, fixture.trackingServiceLauncher.startCalls)
        assertEquals(listOf(START, START), assertIs<TrackingState.Tracking>(trackingState()).metrics.path)
    }

    @Test
    fun `a rotation while the disclosure is open keeps it, and the answer starts one session`() {
        showScreen().waitForIdle().assertLocationDisclosureShown()

        robot.recreateActivity().assertLocationDisclosureShown().clickLocationContinue().waitForIdle()
        answerLocationPermissionRequest(granted = true)

        robot.waitForIdle().assertTrackingControls()
        assertEquals(1, fixture.trackingServiceLauncher.startCalls)
    }

    @Test
    fun `without the location permission the disclosure is shown, not the system request, and nothing starts`() {
        showScreen().waitForIdle()

        robot.assertLocationDisclosureShown()
        assertNull(lastPermissionRequest(), "no system request before Continue")
        assertIs<TrackingState.Idle>(trackingState())
        assertEquals(0, fixture.trackingServiceLauncher.startCalls)
    }

    @Test
    fun `Continue on the disclosure asks the system for location`() {
        showScreen().waitForIdle().clickLocationContinue().waitForIdle()

        robot.assertLocationDisclosureNotShown()
        assertContentEquals(LOCATION_PERMISSIONS, lastRequestedPermissions())
        assertIs<TrackingState.Idle>(trackingState())
    }

    @Test
    fun `granting the requested location permission starts a session at the start point`() {
        showScreen().waitForIdle().clickLocationContinue().waitForIdle()

        answerLocationPermissionRequest(granted = true)

        robot.waitForIdle().assertTrackingControls()
        val tracking = assertIs<TrackingState.Tracking>(trackingState())
        assertEquals(listOf(START), tracking.metrics.path)
    }

    // endregion

    // region not started

    @Test
    fun `a refused location permission shows Back, the message and Start, which asks again`() {
        setLocationRationaleDue(true)
        showRefusedLocation().assertNotStarted(PERMISSION_OFF).assertCompletedCardNotShown()
        assertIs<TrackingState.Idle>(trackingState())
        assertEquals(0, fixture.trackingServiceLauncher.startCalls)

        // Not answered through the system again: Robolectric's Activity keeps the first request as pending for good.
        robot.clickStart().waitForIdle().assertLocationDisclosureShown().clickLocationNotNow().waitForIdle()
            .assertNotStarted(PERMISSION_OFF)
        grantLocationPermission()

        robot.clickStart().waitForIdle().assertWaitingForLocation().assertTextNotShown(PERMISSION_OFF)
        assertEquals(1, fixture.trackingServiceLauncher.startCalls)
    }

    @Test
    fun `a disclosure closed with Not now shows Start and asks the system nothing`() {
        showScreen(notificationsGranted = false).waitForIdle().clickLocationNotNow().waitForIdle()
            .assertNotStarted(PERMISSION_OFF)

        assertNull(lastPermissionRequest(), "no system request")
        assertIs<TrackingState.Idle>(trackingState())
    }

    @Test
    fun `Back after a refused permission leaves at once without a sheet`() {
        setLocationRationaleDue(true)
        showRefusedLocation().clickBackButton().waitForIdle().assertStopSheetNotShown()

        assertEquals(1, navigateBackCalls)
    }

    @Test
    fun `a location permission refused for good offers the app's settings`() {
        setLocationRationaleDue(false)
        showRefusedLocation().clickOpenLocationSettings().waitForIdle().assertNotStarted(PERMISSION_OFF)

        val started = assertNotNull(shadowOf(composeRule.activity).nextStartedActivity, "an activity started")
        assertEquals(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, started.action)
    }

    @Test
    fun `an unavailable location before the first fix ends the session and shows Start, which tries again`() {
        showStartedSession()

        fixture.receiveUnavailable(RouteError.LocationUnavailable())

        val message = composeRule.activity.getString(RouteUiError.LocationUnavailable.stringRes)
        robot.waitForIdle().assertNotStarted(message).assertCompletedCardNotShown()
        assertEquals(TrackingState.Idle, trackingState())
        assertNull(fixture.store.stored)
        assertEquals(1, fixture.trackingServiceLauncher.stopCalls)
        assertEquals(0, navigateBackCalls, "the screen stays")

        robot.clickStart().waitForIdle().assertWaitingForLocation().assertTextNotShown(message)
        assertEquals(2, fixture.trackingServiceLauncher.startCalls)
    }

    @Test
    fun `the not-started state is still shown after a rotation and starts nothing`() {
        showStartedSession()
        fixture.receiveUnavailable(RouteError.LocationUnavailable())

        robot.recreateActivity()
            .assertNotStarted(composeRule.activity.getString(RouteUiError.LocationUnavailable.stringRes))
        assertEquals(1, fixture.trackingServiceLauncher.startCalls)
        assertEquals(0, navigateBackCalls)
    }

    @Test
    fun `a stored session that cannot be read starts nothing by itself and Start is offered`() {
        fixture.store.loadFailure = IllegalStateException("unreadable")

        showStartedSession().assertNotStarted(composeRule.activity.getString(RouteUiError.General.stringRes))
        assertEquals(0, fixture.trackingServiceLauncher.startCalls)

        robot.clickStart().waitForIdle().assertTrackingControls()
    }

    // endregion

    // region the notification permission

    @Test
    fun `a new screen asks for notifications only after the location permission is granted`() {
        showScreen(notificationsGranted = false).waitForIdle().assertLocationDisclosureShown()
        assertNull(lastPermissionRequest(), "no system request under the disclosure")
        robot.clickLocationContinue().waitForIdle()
        assertContentEquals(LOCATION_PERMISSIONS, lastRequestedPermissions())

        answerLocationPermissionRequest(granted = true)

        robot.waitForIdle()
        assertContentEquals(arrayOf(Manifest.permission.POST_NOTIFICATIONS), lastRequestedPermissions())
    }

    @Test
    fun `a new screen asks for notifications after a refused location permission too`() {
        setLocationRationaleDue(true)

        showRefusedLocation(notificationsGranted = false).assertNotStarted(PERMISSION_OFF)

        assertContentEquals(arrayOf(Manifest.permission.POST_NOTIFICATIONS), lastRequestedPermissions())
    }

    @Test
    fun `after a refusal for good notifications are asked for once its dialog is closed`() {
        setLocationRationaleDue(false)
        showRefusedLocation(notificationsGranted = false)
        assertContentEquals(LOCATION_PERMISSIONS, lastRequestedPermissions())

        robot.dismissLocationRefusedForGood().waitForIdle()

        assertContentEquals(arrayOf(Manifest.permission.POST_NOTIFICATIONS), lastRequestedPermissions())
    }

    @Test
    fun `with location granted a new screen asks for notifications once its session has started`() {
        grantLocationPermission()

        showScreen(notificationsGranted = false).waitForIdle().assertTrackingControls()

        assertContentEquals(arrayOf(Manifest.permission.POST_NOTIFICATIONS), lastRequestedPermissions())
    }

    @Test
    fun `a screen of a restored session asks for notifications on entry and nothing about location`() {
        storeSession(TrackingState.Paused(STORED_METRICS))

        showScreen(notificationsGranted = false).waitForIdle().assertLocationDisclosureNotShown().assertPausedControls()

        assertContentEquals(arrayOf(Manifest.permission.POST_NOTIFICATIONS), lastRequestedPermissions())
    }

    @Test
    fun `a refused notification permission is explained and its Settings action opens the notification settings`() {
        grantLocationPermission()
        showScreen(notificationsGranted = false).waitForIdle()

        robot.answerLastPermissionRequest(granted = false).waitForIdle()

        robot.assertMessageShown(R.string.msg_notifications_denied)
        robot.clickNotificationSettings().waitForIdle()
        val started = assertNotNull(shadowOf(composeRule.activity).nextStartedActivity, "an activity started")
        assertEquals(Settings.ACTION_APP_NOTIFICATION_SETTINGS, started.action)
        assertEquals(composeRule.activity.packageName, started.getStringExtra(Settings.EXTRA_APP_PACKAGE))
    }

    @Test
    fun `a granted notification permission is not asked for and nothing is shown about it`() {
        showStartedSession()

        assertNull(lastPermissionRequest(), "no permission request")
        robot.assertMessageNotShown(R.string.msg_notifications_denied)
    }

    @Test
    fun `a notification permission granted by the user is not explained`() {
        grantLocationPermission()
        showScreen(notificationsGranted = false).waitForIdle()

        robot.answerLastPermissionRequest(granted = true).waitForIdle()

        robot.assertMessageNotShown(R.string.msg_notifications_denied)
    }

    // endregion

    /** What the system's permission dialog returns for the location request the screen made. */
    private fun answerLocationPermissionRequest(granted: Boolean) {
        val request = assertNotNull(lastPermissionRequest(), "a permission request")
        assertContentEquals(LOCATION_PERMISSIONS, request.requestedPermissions)
        if (granted) grantLocationPermission()
        val result = if (granted) PackageManager.PERMISSION_GRANTED else PackageManager.PERMISSION_DENIED
        val grantResults = IntArray(request.requestedPermissions.size) { result }
        val data = Intent()
            .putExtra(RequestMultiplePermissions.EXTRA_PERMISSIONS, request.requestedPermissions)
            .putExtra(RequestMultiplePermissions.EXTRA_PERMISSION_GRANT_RESULTS, grantResults)
        composeRule.runOnUiThread {
            val registry = composeRule.activity.activityResultRegistry
            val delivered = registry.dispatchResult(request.requestCode, Activity.RESULT_OK, data)
            assertTrue(delivered, "a launcher waits for request ${request.requestCode}")
        }
    }

    private companion object {
        val STORED_METRICS = TrackingMetrics(
            elapsedMillis = 60_000L,
            lastUpdateElapsedRealtimeMillis = 60_000L,
            distanceMeters = 166.0,
            path = listOf(START, NEXT)
        )
        const val PERMISSION_OFF = "Location permission is off."
    }
}
