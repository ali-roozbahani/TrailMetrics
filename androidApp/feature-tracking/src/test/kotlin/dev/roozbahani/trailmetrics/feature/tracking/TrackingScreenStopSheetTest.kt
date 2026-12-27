package dev.roozbahani.trailmetrics.feature.tracking

import android.Manifest
import androidx.activity.ComponentActivity
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import dev.roozbahani.trailmetrics.core.error.RouteUiError
import dev.roozbahani.trailmetrics.core.error.stringRes
import dev.roozbahani.trailmetrics.core.testing.FakeGoogleMap
import dev.roozbahani.trailmetrics.core.ui.permission.LOCATION_PERMISSIONS
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.RouteError
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.feature.tracking.TrackingScreenFixture.Companion.END
import dev.roozbahani.trailmetrics.feature.tracking.TrackingScreenFixture.Companion.NEXT
import dev.roozbahani.trailmetrics.feature.tracking.TrackingScreenFixture.Companion.START
import dev.roozbahani.trailmetrics.feature.tracking.TrackingScreenFixture.Companion.WALKED_ROUTE
import kotlinx.coroutines.CompletableDeferred
import org.junit.After
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertNull

/**
 * Stop, Back and the stop sheet (`design/tracking/spec.md#tracking.stop-sheet`, `#tracking.stop-sheet-short`,
 * `#tracking.discard-confirm`), set up as in [TrackingScreenTest]. The picture that Save takes of a rendered map is in
 * [TrackingScreenSnapshotTest].
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], qualifiers = "en-rIE-w411dp-h891dp")
class TrackingScreenStopSheetTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private val fixture = TrackingScreenFixture()
    private val robot = TrackingScreenRobot(composeRule)
    private var navigateBackCalls = 0

    @Before
    fun setUp() {
        FakeGoogleMap.uninstallFactories()
        fixture.setUp()
    }

    @After
    fun tearDown() {
        fixture.tearDown()
    }

    private fun showScreen(plannedRoutePoints: List<Coordinates> = WALKED_ROUTE): TrackingScreenRobot {
        shadowOf(composeRule.activity.application)
            .grantPermissions(Manifest.permission.POST_NOTIFICATIONS, *LOCATION_PERMISSIONS)
        return robot.setContent(
            startPoint = START,
            plannedRoutePoints = plannedRoutePoints,
            onNavigateBack = { navigateBackCalls++ }
        )
    }

    /** Opens the screen, which starts a session; it has no fix yet. */
    private fun showStartedSession() = showScreen().waitForIdle()

    /** [showStartedSession] with the first fix at [START], so the session can be paused. */
    private fun showRecordingSession(): TrackingScreenRobot {
        showStartedSession()
        fixture.receiveFirstFixAtStart()
        return robot.waitForIdle()
    }

    /** Starts a session and walks the planned route to its end, which stops the session. */
    private fun showReachedDestination(): TrackingScreenRobot {
        showStartedSession()
        fixture.receiveLocation(END, millisAfterStart = 60_000L)
        return robot.waitForIdle()
    }

    /** Starts a session with no plan, so nothing but the user ends it, and walks more than 200 m. */
    private fun showSaveableSession(): TrackingScreenRobot {
        showScreen(plannedRoutePoints = emptyList()).waitForIdle()
        fixture.walkSaveableDistance()
        return robot.waitForIdle()
    }

    private fun assertNothingSavedAndNoWayBack() {
        assertEquals(emptyList(), fixture.activityHistoryRepository.savedActivities)
        assertEquals(0, navigateBackCalls)
    }

    private fun trackingState(): TrackingState = fixture.sessionManager.currentState.value

    @Test
    fun `Stop while tracking pauses and shows the sheet with distance and time`() {
        showSaveableSession().clickStop().waitForIdle()
            .assertStopSheetShown(distance = SAVEABLE_DISTANCE, time = WALKED_TIME)

        assertIs<TrackingState.Paused>(trackingState())
        assertEquals(0, fixture.trackingServiceLauncher.stopCalls)
        assertNothingSavedAndNoWayBack()
    }

    @Test
    fun `Stop while paused shows the sheet`() {
        showSaveableSession().clickPause().clickStop().waitForIdle()
            .assertStopSheetShown(distance = SAVEABLE_DISTANCE, time = WALKED_TIME)

        assertIs<TrackingState.Paused>(trackingState())
        assertNothingSavedAndNoWayBack()
    }

    @Test
    fun `the Back button while tracking pauses and shows the sheet`() {
        showSaveableSession().clickBackButton().waitForIdle()
            .assertStopSheetShown(distance = SAVEABLE_DISTANCE, time = WALKED_TIME)

        assertIs<TrackingState.Paused>(trackingState())
        assertNothingSavedAndNoWayBack()
    }

    @Test
    fun `the Back button while paused shows the sheet`() {
        showRecordingSession().clickPause().clickBackButton().waitForIdle().assertStopSheetShown()

        assertIs<TrackingState.Paused>(trackingState())
        assertEquals(0, navigateBackCalls)
    }

    @Test
    fun `system Back while tracking pauses and shows the sheet`() {
        showStartedSession().waitForIdle().pressSystemBack().waitForIdle().assertStopSheetShown()

        assertIs<TrackingState.Paused>(trackingState())
        assertEquals(0, navigateBackCalls)
    }

    @Test
    fun `Stop before the first fix shows the short sheet with 0 m`() {
        showStartedSession().assertWaitingForLocation().clickStop().waitForIdle()
            .assertStopSheetShown(distance = "0 m", time = "00:00", tooShortReason = "Record at least 200 m to save.")

        robot.closeStopSheet().assertStopSheetNotShown().assertWaitingForLocation()
        assertNothingSavedAndNoWayBack()
    }

    @Test
    fun `system Back during a paused session shows the sheet`() {
        showRecordingSession().clickPause().pressSystemBack().waitForIdle().assertStopSheetShown()

        assertIs<TrackingState.Paused>(trackingState())
        assertEquals(0, navigateBackCalls)
    }

    @Test
    fun `Back with no active session navigates back at once without a sheet`() {
        showStartedSession()
        fixture.receiveUnavailable(RouteError.LocationUnavailable())
        assertEquals(TrackingState.Idle, trackingState())

        robot.waitForIdle().clickBackButton().waitForIdle().assertStopSheetNotShown().assertDiscardDialogNotShown()

        assertEquals(1, navigateBackCalls)
    }

    @Test
    fun `Back from a completed route leaves without a sheet and keeps the session stored`() {
        showReachedDestination().clickBackButton().waitForIdle().assertStopSheetNotShown()

        assertEquals(1, navigateBackCalls)
        assertIs<TrackingState.Finished>(fixture.store.stored)
    }

    @Test
    fun `a session records nothing while the sheet is open and records on once it is closed`() {
        showStartedSession().clickStop().waitForIdle()
        fixture.receiveLocation(NEXT, millisAfterStart = 30_000L)
        assertEquals(listOf(START), assertIs<TrackingState.Paused>(trackingState()).metrics.path)

        robot.closeStopSheet().assertStopSheetNotShown().assertTrackingControls()

        fixture.receiveLocation(NEXT, millisAfterStart = 60_000L)
        assertEquals(listOf(START, NEXT), assertIs<TrackingState.Tracking>(trackingState()).metrics.path)
        assertEquals(0, fixture.trackingServiceLauncher.stopCalls)
        assertEquals(0, navigateBackCalls)
    }

    @Test
    fun `system Back on the sheet closes it and the session records on`() {
        showStartedSession().clickStop().waitForIdle().pressSystemBackOnTopWindow()
            .assertStopSheetNotShown()
            .assertTrackingControls()

        assertIs<TrackingState.Tracking>(trackingState())
        assertEquals(0, navigateBackCalls)
    }

    @Test
    fun `closing the sheet of a session that was paused leaves it paused`() {
        showRecordingSession().clickPause().clickStop().waitForIdle().closeStopSheet()
            .assertStopSheetNotShown()
            .assertPausedControls()

        assertIs<TrackingState.Paused>(trackingState())
        assertEquals(0, navigateBackCalls)
    }

    @Test
    fun `Resume in the sheet records also when the session was paused before Stop`() {
        showRecordingSession().clickPause().clickStop().waitForIdle().clickSheetResume().waitForIdle()
            .assertStopSheetNotShown()
            .assertTrackingControls()

        assertIs<TrackingState.Tracking>(trackingState())
        assertEquals(0, navigateBackCalls)
    }

    @Test
    fun `under 200 m the sheet has no Save and says why`() {
        showStartedSession()
        fixture.walkTwoFixes()

        robot.clickStop().waitForIdle().assertStopSheetShown(
            distance = WALKED_DISTANCE,
            time = WALKED_TIME,
            tooShortReason = "Record at least 200 m to save."
        )
    }

    @Test
    @Config(qualifiers = "en-rUS-w411dp-h891dp")
    fun `en-US shows the sheet's distances in miles`() {
        showStartedSession()
        fixture.walkTwoFixes()

        robot.clickStop().waitForIdle().assertStopSheetShown(
            distance = "0.10 mi",
            time = WALKED_TIME,
            tooShortReason = "Record at least 0.13 mi to save."
        )
    }

    @Test
    fun `Save in the sheet saves the activity, clears the session and navigates back once`() {
        showSaveableSession().clickStop().waitForIdle().clickSheetSave().waitForIdle()
            .assertStopSheetNotShown()
            .assertCompletedCardNotShown()

        val record = fixture.activityHistoryRepository.savedActivities.single()
        assertEquals(listOf(START, START, END), record.actualPath)
        assertEquals(TrackingState.Idle, trackingState())
        assertNull(fixture.store.stored)
        assertEquals(1, navigateBackCalls)
    }

    @Test
    fun `a double tap on Save saves one activity and navigates back once`() {
        showSaveableSession().clickStop().waitForIdle()
            .tapInSheetAtOnce(R.string.btn_stop_sheet_save, R.string.btn_stop_sheet_save)
            .waitForIdle()

        assertEquals(1, fixture.activityHistoryRepository.savedActivities.size)
        assertEquals(1, navigateBackCalls)
    }

    @Test
    fun `while a save runs the sheet cannot be closed or answered`() {
        val gate = CompletableDeferred<Unit>()
        fixture.activityHistoryRepository.saveActivityGate = gate
        showSaveableSession().clickStop().waitForIdle().assertSheetButtonsEnabled(true).clickSheetSave().waitForIdle()

        robot.assertSheetButtonsEnabled(false)
            .closeStopSheet()
            .pressSystemBackOnTopWindow()
            .assertStopSheetShown()
        assertIs<TrackingState.Paused>(trackingState())
        assertNothingSavedAndNoWayBack()

        gate.complete(Unit)
        robot.waitForIdle().assertStopSheetNotShown()
        assertEquals(1, fixture.activityHistoryRepository.savedActivities.size)
        assertEquals(1, navigateBackCalls)
    }

    @Test
    fun `a failed save keeps the sheet open with the error and a second Save works`() {
        fixture.activityHistoryRepository.saveActivityFailure = IllegalStateException("disk full")
        showSaveableSession().clickStop().waitForIdle().clickSheetSave().waitForIdle()
            .assertStopSheetShown(distance = SAVEABLE_DISTANCE, time = WALKED_TIME)
            .assertErrorAnnouncedInStopSheet(RouteUiError.General.stringRes)
            .assertCompletedCardNotShown()
        assertIs<TrackingState.Paused>(trackingState())
        assertIs<TrackingState.Paused>(fixture.store.stored)
        assertNothingSavedAndNoWayBack()

        fixture.activityHistoryRepository.saveActivityFailure = null
        robot.clickSheetSave().waitForIdle()

        assertEquals(1, fixture.activityHistoryRepository.savedActivities.size)
        assertEquals(1, navigateBackCalls)
    }

    @Test
    fun `Discard in the sheet asks first and Cancel goes back to the sheet`() {
        showSaveableSession().clickStop().waitForIdle().clickSheetDiscard().waitForIdle().assertDiscardDialogShown()
        assertIs<TrackingState.Paused>(fixture.store.stored)

        robot.dismissDiscard().waitForIdle()
            .assertDiscardDialogNotShown()
            .assertStopSheetShown(distance = SAVEABLE_DISTANCE, time = WALKED_TIME)
        assertIs<TrackingState.Paused>(trackingState())
        assertEquals(0, fixture.store.clearCallCount)
        assertEquals(0, navigateBackCalls)
    }

    @Test
    fun `confirming Discard in the sheet deletes the session and navigates back once with no Finish card`() {
        val clearGate = CompletableDeferred<Unit>()
        fixture.storeClearGate = clearGate
        showSaveableSession().clickStop().waitForIdle().clickSheetDiscard().waitForIdle()
            .confirmDiscard().waitForIdle()

        // The manager is Finished in memory until the store is cleared.
        assertIs<TrackingState.Finished>(trackingState())
        robot.assertCompletedCardNotShown().assertStopSheetNotShown().assertDiscardDialogNotShown()

        clearGate.complete(Unit)
        robot.waitForIdle().assertCompletedCardNotShown().assertStopSheetNotShown()
        assertEquals(TrackingState.Idle, trackingState())
        assertNull(fixture.store.stored)
        assertEquals(emptyList(), fixture.activityHistoryRepository.savedActivities)
        assertEquals(1, fixture.trackingServiceLauncher.stopCalls)
        assertEquals(1, navigateBackCalls)
    }

    @Test
    fun `the sheet is still open after a rotation and closing it records on`() {
        showSaveableSession().clickStop().waitForIdle().recreateActivity()
            .assertStopSheetShown(distance = SAVEABLE_DISTANCE, time = WALKED_TIME)
        assertIs<TrackingState.Paused>(trackingState())

        robot.closeStopSheet().assertStopSheetNotShown().assertTrackingControls()
        assertIs<TrackingState.Tracking>(trackingState())
        assertEquals(0, navigateBackCalls)
    }

    @Test
    fun `the discard question is still open over the sheet after a rotation`() {
        showSaveableSession().clickStop().waitForIdle().clickSheetDiscard().waitForIdle().recreateActivity()
            .assertDiscardDialogShown()
            .dismissDiscard()
            .waitForIdle()
            .assertStopSheetShown()
    }

    @Test
    @Config(qualifiers = "en-rIE-w320dp-h480dp", fontScale = 2f)
    fun `at the largest text size every button of the sheet can be reached`() {
        showSaveableSession().clickStop().waitForIdle().assertSheetButtonsReachable()
    }

    private companion object {
        /** START -> END, 0.002 degrees of latitude. */
        const val SAVEABLE_DISTANCE = "222 m"

        // START -> NEXT -> NEAR_END is 0.0015 degrees of latitude (~166.8 m) in one minute.
        const val WALKED_DISTANCE = "166 m"
        const val WALKED_TIME = "01:00"
    }
}
