package dev.roozbahani.trailmetrics.feature.tracking

import android.Manifest
import androidx.compose.runtime.mutableStateOf
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.activity.result.contract.ActivityResultContracts.RequestMultiplePermissions
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.lifecycle.Lifecycle
import dev.roozbahani.trailmetrics.core.error.RouteUiError
import dev.roozbahani.trailmetrics.core.error.stringRes
import dev.roozbahani.trailmetrics.core.ui.permission.LOCATION_PERMISSIONS
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.model.RouteError
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.feature.tracking.TrackingScreenFixture.Companion.END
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
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * [TrackingRoot] with the real [TrackingViewModel] from `trackingUiModule`, on fakes, under
 * Robolectric. The map is not rendered, so location fixes come from the fake location repository
 * and the Finish button has no map to snapshot (`TrackingScreenSnapshotTest` covers that path).
 * Navigation lives in `androidApp/app`, so "went back" is a call of the `onNavigateBack` callback;
 * `TrackingEvent.Saved` is seen the same way, as the Root's only reaction to it. Stop, Back and the stop sheet are in
 * [TrackingScreenStopSheetTest].
 */
@RunWith(RobolectricTestRunner::class)
// A phone-sized screen, as in the other feature modules' UI tests; en-IE, an English metric locale with "." as the
// decimal separator, so the metric literals below do not depend on the machine's locale (plan D9).
@Config(sdk = [35], qualifiers = "en-rIE-w411dp-h891dp")
class TrackingScreenTest {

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

    /** Starts a session and walks the planned route to its end, which stops the session. */
    private fun showReachedDestination(): TrackingScreenRobot {
        showStartedSession()
        fixture.receiveLocation(END, millisAfterStart = 60_000L)
        return robot.waitForIdle()
    }

    private fun storeSession(state: TrackingState) {
        fixture.store.stored = state
        fixture.store.storedActivityType = ActivityType.Cycling
        fixture.store.storedStartedAtEpochMillis = TrackingScreenFixture.STARTED_AT
    }

    private fun trackingState(): TrackingState = fixture.sessionManager.currentState.value

    private fun lastPermissionRequest(): ShadowActivity.PermissionsRequest? =
        shadowOf(composeRule.activity).lastRequestedPermission

    private fun TrackingScreenRobot.assertWalkedMetricsShown() = assertMetricsShown(
        distance = WALKED_DISTANCE,
        time = WALKED_TIME,
        speed = WALKED_SPEED,
        calories = WALKED_CALORIES
    )

    private fun lastRequestedPermissions(): Array<String> =
        assertNotNull(lastPermissionRequest(), "a permission request").requestedPermissions

    // region state rendering

    @Test
    fun `a stored tracking session comes back Paused with Resume and Stop and no Start`() {
        storeSession(TrackingState.Tracking(STORED_METRICS))

        showScreen()
            .assertPausedControls()
            .assertDistanceShown(STORED_DISTANCE)
            .assertCompletedCardNotShown()
        assertIs<TrackingState.Paused>(trackingState())
    }

    @Test
    fun `a stored paused session shows the paused UI with Resume and no Start`() {
        storeSession(TrackingState.Paused(STORED_METRICS))

        showScreen().assertPausedControls().assertDistanceShown(STORED_DISTANCE)
        assertIs<TrackingState.Paused>(trackingState())
    }

    @Test
    fun `a stored finished session shows the completed card with its distance and Finish`() {
        storeSession(TrackingState.Finished(STORED_METRICS))

        showScreen()
            .assertCompletedCard()
            .assertDistanceShown(STORED_DISTANCE)
        assertIs<TrackingState.Finished>(trackingState())
    }

    @Test
    fun `a stored finished session saved with a speed shows its average speed, not the stored one`() {
        // A session stopped while tracking was stored with the speed of its last fix (2.5 m/s, 9.0 km/h) by an
        // older version.
        storeSession(TrackingState.Finished(STORED_METRICS.copy(currentSpeedMetersPerSecond = 2.5f)))

        showScreen()
            .assertCompletedCard()
            .assertAverageSpeedShown(STORED_AVERAGE_SPEED)
        composeRule.onNodeWithText("9.0 km/h").assertDoesNotExist()
        assertIs<TrackingState.Finished>(trackingState())
    }

    @Test
    fun `Back from a restored finished session leaves it stored`() {
        storeSession(TrackingState.Finished(STORED_METRICS))

        showScreen().clickBackButton()

        assertEquals(1, navigateBackCalls)
        assertIs<TrackingState.Finished>(fixture.store.stored)
    }

    @Test
    fun `before the first fix the card shows zeros, the chip is shown and only Stop can be tapped`() {
        showStartedSession()
            .assertWaitingForLocation()
            .assertMetricsShown(distance = "0 m", time = "00:00", speed = "0.0 km/h", calories = "0 kcal")

        fixture.passTime(5_000L)
        robot.waitForIdle().assertWaitingForLocation().assertTimeShown("00:00")
    }

    @Test
    fun `the first fix removes the chip, makes Pause usable and shows what is not known yet as unknown`() {
        showStartedSession()

        fixture.receiveFirstFixAtStart()

        robot.waitForIdle()
            .assertRecording()
            .assertMetricsShown(distance = "0 m", time = "00:00", speed = NO_SPEED, calories = "-- kcal")
    }

    @Test
    fun `Tracking shows the metrics of the walked path as MetricsDisplay formats them`() {
        showStartedSession()
        fixture.walkTwoFixes()

        robot.waitForIdle()
            .assertTrackingControls()
            .assertWalkedMetricsShown()
    }

    // The locale reaches the screen: the method's qualifiers replace the class's for this case only.
    @Test
    @Config(qualifiers = "en-rUS-w411dp-h891dp")
    fun `en-US shows the metrics in miles and mph`() {
        showStartedSession()
            .assertMetricsShown(distance = "0.00 mi", time = "00:00", speed = "0.0 mph", calories = "0 kcal")
        fixture.walkTwoFixes()

        // ~166.8 m is 0.10 mi; ~55.6 m in 60 s is 2.1 mph (3.34 km/h); calories and time do not depend on the units.
        robot.waitForIdle()
            .assertMetricsShown(distance = "0.10 mi", time = WALKED_TIME, speed = "2.1 mph", calories = WALKED_CALORIES)
    }

    @Test
    fun `Paused shows Resume and Stop, keeps the metrics and shows the average speed`() {
        showStartedSession()
        fixture.walkTwoFixes()

        robot.clickPause()
            .assertPausedControls()
            // A paused session records nothing, so it has no current speed: the recorded average is shown instead.
            .assertStoppedMetricsShown(
                distance = WALKED_DISTANCE,
                time = WALKED_TIME,
                averageSpeed = WALKED_AVERAGE_SPEED,
                calories = WALKED_CALORIES
            )
        assertIs<TrackingState.Paused>(trackingState())
    }

    @Test
    fun `Paused with no distance yet shows an unknown average speed`() {
        showStartedSession()
        fixture.receiveFirstFixAtStart()

        robot.waitForIdle().clickPause()
            .assertPausedControls()
            .assertAverageSpeedShown(NO_SPEED)
    }

    @Test
    fun `the Time cell moves each second while tracking with no location event`() {
        showStartedSession().assertTimeShown("00:00")
        fixture.receiveFirstFixAtStart()

        fixture.passTime(1_000L)
        robot.waitForIdle().assertTimeShown("00:01")
        fixture.passTime(1_000L)

        robot.waitForIdle().assertTimeShown("00:02")
        assertIs<TrackingState.Tracking>(trackingState())
    }

    @Test
    fun `the Time cell stands still while paused`() {
        showStartedSession()
        fixture.walkTwoFixes()
        robot.clickPause().assertTimeShown(WALKED_TIME)

        fixture.passTime(5_000L)

        robot.waitForIdle().assertTimeShown(WALKED_TIME)
        assertIs<TrackingState.Paused>(trackingState())
    }

    @Test
    fun `the Time cell shows the final time of a finished session and does not move`() {
        showStartedSession()
        fixture.receiveFirstFixAtStart()
        fixture.receiveLocation(END, millisAfterStart = 60_000L)
        robot.waitForIdle().assertTimeShown(WALKED_TIME)

        fixture.passTime(5_000L)

        robot.waitForIdle().assertTimeShown(WALKED_TIME)
        assertIs<TrackingState.Finished>(trackingState())
    }

    @Test
    fun `reaching the end of the planned route shows the completed card with Finish`() {
        showReachedDestination()
            .assertCompletedCard()
        assertIs<TrackingState.Finished>(trackingState())
    }

    @Test
    fun `a location fix without an initialized Maps SDK keeps the session tracking`() {
        showStartedSession()

        fixture.receiveLocation(NEXT, millisAfterStart = 30_000L)

        robot.waitForIdle().assertTrackingControls()
        assertIs<TrackingState.Tracking>(trackingState())
    }

    // endregion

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

    // region the location permission removed during a session

    @Test
    fun `a missing location permission during a session asks for the permission again`() {
        showStartedSession()
        fixture.receiveFirstFixAtStart()
        shadowOf(composeRule.activity.application).denyPermissions(*LOCATION_PERMISSIONS)

        fixture.receiveUnavailable(RouteError.MissingLocationPermission())
        robot.waitForIdle().assertLocationDisclosureShown()
        assertNull(lastPermissionRequest(), "no system request before Continue")

        robot.clickLocationContinue().waitForIdle()
        assertContentEquals(LOCATION_PERMISSIONS, lastRequestedPermissions())
        assertIs<TrackingState.Tracking>(trackingState(), "the session goes on")
    }

    // endregion

    // region Pause, Resume

    @Test
    fun `Pause then Resume returns to Tracking`() {
        showStartedSession()
        fixture.receiveFirstFixAtStart()

        robot.waitForIdle()
            .clickPause()
            .assertPausedControls()
            .clickResume()
            .assertTrackingControls()

        assertIs<TrackingState.Tracking>(trackingState())
        assertEquals(0, navigateBackCalls)
    }

    // endregion

    // region errors

    @Test
    fun `a location error during a session shows its message`() {
        showStartedSession()
        fixture.receiveFirstFixAtStart()

        fixture.receiveUnavailable(RouteError.LocationUnavailable())

        robot.waitForIdle().assertMessageShown(RouteUiError.LocationUnavailable.stringRes).assertRecording()
        assertIs<TrackingState.Tracking>(trackingState())
    }

    @Test
    fun `a session whose save fails shows that the recording may not be saved`() {
        fixture.store.saveFailure = IllegalStateException("disk full")

        showStartedSession()

        robot.waitForIdle().assertMessageShown(R.string.msg_session_not_saved)
        // Shown but not yet gone: the warning counts as shown only once the snackbar has been on screen.
        assertTrue(fixture.sessionManager.unsavedSessionWarning.isRaised.value)

        robot.waitForLongSnackbarToHide()

        assertFalse(fixture.sessionManager.unsavedSessionWarning.isRaised.value)
    }

    @Test
    fun `a Root that left before the save warning had run its course shows it again when it comes back`() {
        fixture.store.saveFailure = IllegalStateException("disk full")
        val isRootShown = mutableStateOf(true)
        shadowOf(composeRule.activity.application).grantPermissions(Manifest.permission.POST_NOTIFICATIONS)
        grantLocationPermission()
        robot.setContent(
            startPoint = START,
            plannedRoutePoints = WALKED_ROUTE,
            onNavigateBack = { navigateBackCalls++ },
            isRootShown = isRootShown
        ).waitForIdle().assertMessageShown(R.string.msg_session_not_saved)

        // As a recreated Activity: the Root leaves composition while its snackbar shows, a new one comes.
        isRootShown.value = false
        robot.waitForIdle().assertMessageNotShown(R.string.msg_session_not_saved)
        isRootShown.value = true

        robot.waitForIdle().assertMessageShown(R.string.msg_session_not_saved)
        assertTrue(fixture.sessionManager.unsavedSessionWarning.isRaised.value)
    }

    @Test
    fun `a save warning whose snackbar runs out while the app is not visible stays raised and shows again`() {
        fixture.store.saveFailure = IllegalStateException("disk full")
        showStartedSession().waitForIdle().assertMessageShown(R.string.msg_session_not_saved)

        // The app goes to the background (the screen off) while the long snackbar shows, and its time runs out there.
        composeRule.activityRule.scenario.moveToState(Lifecycle.State.CREATED)
        robot.waitForLongSnackbarToHide()

        assertTrue(
            fixture.sessionManager.unsavedSessionWarning.isRaised.value,
            "the warning counted as shown while the app was not visible"
        )

        // Back in the foreground: the warning is shown again, and counts as shown once it ran its course there.
        composeRule.activityRule.scenario.moveToState(Lifecycle.State.RESUMED)
        robot.waitForIdle().assertMessageShown(R.string.msg_session_not_saved)
        robot.waitForLongSnackbarToHide()
        assertFalse(fixture.sessionManager.unsavedSessionWarning.isRaised.value)
    }

    @Test
    fun `a session finished before its save warning had run its course leaves no warning for the next screen`() {
        fixture.store.saveFailure = IllegalStateException("disk full")
        val isRootShown = mutableStateOf(true)
        shadowOf(composeRule.activity.application).grantPermissions(Manifest.permission.POST_NOTIFICATIONS)
        grantLocationPermission()
        robot.setContent(
            startPoint = START,
            plannedRoutePoints = WALKED_ROUTE,
            onNavigateBack = { navigateBackCalls++ },
            isRootShown = isRootShown
        ).waitForIdle().assertMessageShown(R.string.msg_session_not_saved)

        // Finish while the long snackbar is still up: the session ends and is saved as an activity.
        fixture.receiveLocation(END, millisAfterStart = 60_000L)
        robot.waitForIdle().clickFinish().waitForIdle()
        assertEquals(1, navigateBackCalls)

        // The next Tracking screen: nothing of the finished session's warning.
        isRootShown.value = false
        robot.waitForIdle()
        isRootShown.value = true

        robot.waitForIdle().assertMessageNotShown(R.string.msg_session_not_saved)
        assertFalse(fixture.sessionManager.unsavedSessionWarning.isRaised.value)
    }

    @Test
    fun `a profile that fails to load shows the general error`() {
        fixture.userProfileRepository.getUserProfileFailure = IllegalStateException("db closed")

        showScreen().waitForIdle().assertMessageShown(RouteUiError.General.stringRes)
    }

    @Test
    fun `the screen records although the profile read failed, and shows the error`() {
        fixture.userProfileRepository.getUserProfileFailure = IllegalStateException("db closed")

        // The test clock has not passed the snackbar's duration: the error is still shown.
        showStartedSession().assertTrackingControls().assertMessageShown(RouteUiError.General.stringRes)

        assertIs<TrackingState.Tracking>(trackingState())
        assertEquals(1, fixture.trackingServiceLauncher.startCalls)
    }

    @Test
    fun `two errors in a row are shown one after the other in order`() {
        // The profile read is held until the session runs, so its error is queued behind the location one.
        val profileGate = CompletableDeferred<Unit>()
        fixture.userProfileRepository.getUserProfileGate = profileGate
        fixture.userProfileRepository.getUserProfileFailure = IllegalStateException("db closed")
        showStartedSession()
        fixture.receiveFirstFixAtStart()
        fixture.receiveUnavailable(RouteError.LocationUnavailable())
        profileGate.complete(Unit)

        robot.waitForIdle()
            .assertMessageShown(RouteUiError.LocationUnavailable.stringRes)
            .assertMessageNotShown(RouteUiError.General.stringRes)
            .waitForSnackbarToHide()
            .assertMessageNotShown(RouteUiError.LocationUnavailable.stringRes)
            .assertMessageShown(RouteUiError.General.stringRes)
            .waitForSnackbarToHide()
            .assertMessageNotShown(RouteUiError.General.stringRes)
    }

    @Test
    fun `a missing location permission while a location error is shown shows the disclosure at once`() {
        showStartedSession()
        fixture.receiveFirstFixAtStart()
        fixture.receiveUnavailable(RouteError.LocationUnavailable())
        robot.waitForIdle().assertMessageShown(RouteUiError.LocationUnavailable.stringRes)
        assertNull(lastPermissionRequest(), "no permission request yet")
        shadowOf(composeRule.activity.application).denyPermissions(*LOCATION_PERMISSIONS)

        // One more failure past the threshold: the session manager reports it at once.
        fixture.locationRepository.emit(LocationUpdate.Unavailable(RouteError.MissingLocationPermission()))
        robot.waitForIdle()

        // The test clock has not passed the snackbar's duration: the error is still shown.
        robot.assertMessageShown(RouteUiError.LocationUnavailable.stringRes)
            .assertLocationDisclosureShown()
    }

    // endregion

    // region Finish

    @Test
    fun `Finish saves the activity once and navigates back once`() {
        showReachedDestination().clickFinish().waitForIdle()

        val record = fixture.activityHistoryRepository.savedActivities.single()
        assertEquals(WALKED_ROUTE, record.plannedRoutePoints)
        assertEquals(listOf(START, END), record.actualPath)
        assertNull(record.snapshotFilePath)
        assertEquals(1, navigateBackCalls)
    }

    @Test
    fun `a double tap on Finish saves one activity and signals Saved once`() {
        showReachedDestination().doubleTapFinish().waitForIdle()

        assertEquals(1, fixture.activityHistoryRepository.savedActivities.size)
        assertEquals(1, navigateBackCalls)
    }

    @Test
    fun `taps on Finish before and after a slow save completes save one activity`() {
        val gate = CompletableDeferred<Unit>()
        fixture.activityHistoryRepository.saveActivityGate = gate
        showReachedDestination().doubleTapFinish().waitForIdle()

        assertEquals(0, fixture.activityHistoryRepository.savedActivities.size)
        assertEquals(0, navigateBackCalls)

        gate.complete(Unit)
        robot.waitForIdle()
        assertEquals(1, fixture.activityHistoryRepository.savedActivities.size)
        assertEquals(1, navigateBackCalls)

        // The saved session is discarded: no card is left, so no later tap can save again.
        robot.assertCompletedCardNotShown()
        assertEquals(1, fixture.activityHistoryRepository.savedActivities.size)
        assertEquals(1, navigateBackCalls)
    }

    @Test
    fun `a Finish retried while the error of a failed save is shown navigates back at once`() {
        fixture.activityHistoryRepository.saveActivityFailure = IllegalStateException("disk full")
        showReachedDestination().clickFinish().waitForIdle()
            .assertMessageShown(RouteUiError.General.stringRes)
        assertEquals(0, navigateBackCalls)

        fixture.activityHistoryRepository.saveActivityFailure = null
        robot.clickFinish().waitForIdle()

        // The test clock has not passed the snackbar's duration: the error is still shown.
        robot.assertMessageShown(RouteUiError.General.stringRes)
        assertEquals(1, fixture.activityHistoryRepository.savedActivities.size, "the retry saved the activity")
        assertEquals(1, navigateBackCalls, "Saved is handled while the error is shown")
    }

    // endregion

    // region Discard of a finished session

    @Test
    fun `Discard on the completed card asks first and Cancel keeps the finished session`() {
        showReachedDestination()
            .assertCompletedCard()
            .clickDiscard()
            .waitForIdle()
            .assertDiscardDialogShown()

        robot.dismissDiscard().waitForIdle()
            .assertDiscardDialogNotShown()
            .assertCompletedCard()
        assertIs<TrackingState.Finished>(trackingState())
        assertIs<TrackingState.Finished>(fixture.store.stored)
        assertEquals(0, fixture.store.clearCallCount)
        assertEquals(0, navigateBackCalls)
    }

    @Test
    fun `confirming Discard deletes the finished session and navigates back once`() {
        showReachedDestination().clickDiscard().waitForIdle().confirmDiscard().waitForIdle()

        robot.assertDiscardDialogNotShown()
        assertEquals(TrackingState.Idle, trackingState())
        assertNull(fixture.store.stored)
        assertEquals(emptyList(), fixture.activityHistoryRepository.savedActivities)
        assertEquals(1, navigateBackCalls)
    }

    @Test
    fun `cancelling Discard does not navigate back`() {
        showReachedDestination().clickDiscard().waitForIdle()

        robot.dismissDiscard().waitForIdle().assertCompletedCard()
        assertEquals(0, navigateBackCalls)
    }

    @Test
    fun `the completed card keeps its Discard button while it fades out after the discard`() {
        showReachedDestination().clickDiscard().waitForIdle()
        composeRule.mainClock.autoAdvance = false
        robot.confirmDiscard()
        composeRule.mainClock.advanceTimeByFrame()
        composeRule.mainClock.advanceTimeByFrame()

        assertEquals(TrackingState.Idle, trackingState())
        // Mid-fade: the card that leaves still shows both of its buttons.
        robot.assertDiscardEnabled(true)
        composeRule.mainClock.autoAdvance = true
        robot.waitForIdle().assertCompletedCardNotShown().assertNoControls()
    }

    @Test
    fun `a confirmation left open when the session ends elsewhere does not open by itself on the next finish`() {
        showReachedDestination().clickDiscard().waitForIdle().assertDiscardDialogShown()

        fixture.discardSessionElsewhere()
        robot.waitForIdle().assertDiscardDialogNotShown().assertNoControls()

        fixture.sessionManager.start(START, ActivityType.Running, WALKED_ROUTE)
        fixture.receiveLocation(END, millisAfterStart = 120_000L)
        robot.waitForIdle().assertCompletedCard().assertDiscardDialogNotShown()
    }

    @Test
    fun `a screen whose session was discarded elsewhere is left once and starts nothing`() {
        showStartedSession()
        fixture.receiveFirstFixAtStart()

        fixture.discardSessionElsewhere()

        robot.waitForIdle().assertNoControls()
        assertEquals(1, navigateBackCalls)
        assertEquals(TrackingState.Idle, trackingState())
        assertEquals(1, fixture.trackingServiceLauncher.startCalls)
    }

    // A screen on its way out is not resumed; with the notification's Stop the app goes back to Route by itself.
    @Test
    fun `a screen that is not resumed does not go back until it is`() {
        showStartedSession()
        composeRule.activityRule.scenario.moveToState(Lifecycle.State.STARTED)

        fixture.discardSessionElsewhere()
        robot.waitForIdle()
        assertEquals(0, navigateBackCalls)

        composeRule.activityRule.scenario.moveToState(Lifecycle.State.RESUMED)
        robot.waitForIdle()
        assertEquals(1, navigateBackCalls)
    }

    @Test
    fun `Discard cannot be tapped while Finish saves the session`() {
        val saveGate = CompletableDeferred<Unit>()
        fixture.activityHistoryRepository.saveActivityGate = saveGate
        showReachedDestination().assertDiscardEnabled(true).clickFinish().waitForIdle()

        robot.assertDiscardEnabled(false)
        assertEquals(0, fixture.activityHistoryRepository.savedActivities.size, "the save is held")

        saveGate.complete(Unit)
        robot.waitForIdle()
        assertEquals(1, fixture.activityHistoryRepository.savedActivities.size)
        assertEquals(1, navigateBackCalls)
    }

    @Test
    fun `a restored finished session can be discarded, which leaves the screen and starts nothing`() {
        storeSession(TrackingState.Finished(STORED_METRICS))
        grantLocationPermission()
        showScreen().assertCompletedCard()

        robot.clickDiscard().waitForIdle().confirmDiscard().waitForIdle().assertNoControls()

        assertNull(fixture.store.stored)
        assertEquals(1, navigateBackCalls)
        assertEquals(TrackingState.Idle, trackingState())
        assertEquals(0, fixture.trackingServiceLauncher.startCalls)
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
        const val STORED_DISTANCE = "166 m"
        const val PERMISSION_OFF = "Location permission is off."

        // START -> NEXT -> NEAR_END is 0.0015 degrees of latitude (~166.8 m) in one minute.
        const val WALKED_DISTANCE = "166 m"
        const val WALKED_TIME = "01:00"

        // The speed over the last two fixes: ~55.6 m in 60 s, 3.34 km/h.
        const val WALKED_SPEED = "3.3 km/h"
        const val NO_SPEED = "-- km/h"

        // The recorded distance over the recorded time: ~166.8 m in 60 s, 10.0 km/h.
        const val WALKED_AVERAGE_SPEED = "10.0 km/h"

        // 166 m in 60 s: 9.96 km/h.
        const val STORED_AVERAGE_SPEED = "10.0 km/h"

        // Average 10.0 km/h: running MET 9.8 x 70 kg x 1/60 h = 11.4 kcal.
        const val WALKED_CALORIES = "11 kcal"
    }
}
