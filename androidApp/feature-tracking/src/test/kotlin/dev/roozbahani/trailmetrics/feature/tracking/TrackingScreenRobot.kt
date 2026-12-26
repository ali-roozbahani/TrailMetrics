package dev.roozbahani.trailmetrics.feature.tracking

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import androidx.activity.ComponentActivity
import androidx.activity.ComponentDialog
import androidx.activity.result.contract.ActivityResultContracts.RequestMultiplePermissions
import androidx.activity.compose.setContent
import androidx.annotation.StringRes
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.State
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasAnyDescendant
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.isEnabled
import androidx.compose.ui.test.isNotEnabled
import androidx.compose.ui.test.junit4.AndroidComposeTestRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTouchInput
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import org.robolectric.Shadows.shadowOf
import org.robolectric.shadows.ShadowDialog
import kotlin.test.assertIs
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * Drives the real [TrackingRoot] (ViewModel from Koin) and reads what it shows. By default the
 * map is not rendered ([LocalInspectionMode]); with `inspectionMode = false` maps-compose runs
 * over whatever `MapView` the test class provides (see `ShadowMapView`).
 */
class TrackingScreenRobot(private val rule: AndroidComposeTestRule<*, ComponentActivity>) {

    private var shownContent: @Composable () -> Unit = {}

    fun setContent(
        startPoint: Coordinates,
        plannedRoutePoints: List<Coordinates>,
        onNavigateBack: () -> Unit,
        inspectionMode: Boolean = true,
        isRootShown: State<Boolean> = mutableStateOf(true),
        isDarkTheme: State<Boolean> = mutableStateOf(false)
    ) = apply {
        val content: @Composable () -> Unit = {
            TrailMetricsTheme(darkTheme = isDarkTheme.value) {
                CompositionLocalProvider(LocalInspectionMode provides inspectionMode) {
                    // When not shown, the Root is out of composition: its effects are cancelled, the Activity's
                    // ViewModel stays (as across a recreated Activity).
                    if (isRootShown.value) {
                        TrackingRoot(
                            initialStartPoint = startPoint,
                            plannedRoutePoints = plannedRoutePoints,
                            activityType = ActivityType.Running,
                            onNavigateBack = onNavigateBack
                        )
                    }
                }
            }
        }
        shownContent = content
        rule.setContent(content)
    }

    /** As a rotation: a new Activity composes the same content; the ViewModel stays. */
    fun recreateActivity() = apply {
        rule.waitForIdle()
        rule.runOnUiThread { rule.activity.recreate() }
        rule.runOnUiThread { rule.activity.setContent(content = shownContent) }
        rule.waitForIdle()
    }

    /** Start of the not-started state: tries again. */
    fun clickStart() = apply { button(R.string.btn_tracking_start).performClick() }

    fun clickPause() = apply { button(R.string.btn_tracking_pause).performClick() }

    fun clickResume() = apply { button(R.string.btn_tracking_resume).performClick() }

    fun clickStop() = apply { button(R.string.btn_tracking_stop).performClick() }

    fun clickFinish() = apply { button(R.string.btn_tracking_finish).performClick() }

    fun clickDiscard() = apply { button(R.string.btn_tracking_discard).performClick() }

    /** Two taps with no move in between, so the second lands before any recomposition can react to the first. */
    fun doubleTapFinish() = apply {
        button(R.string.btn_tracking_finish).performTouchInput {
            down(center)
            up()
            down(center)
            up()
        }
    }

    /** The top-left icon button. */
    fun clickBackButton() = apply {
        rule.onNodeWithContentDescription(string(R.string.cd_navigate_back)).performClick()
    }

    /** The 2D/3D button, by the view it names: [R.string.cd_switch_to_2d] or [R.string.cd_switch_to_3d]. */
    fun clickMapView(@StringRes label: Int) = apply {
        rule.onNodeWithContentDescription(string(label)).assertIsEnabled().performClick()
    }

    fun assertMapViewButton(@StringRes label: Int) = apply {
        MAP_VIEW_BUTTONS.forEach {
            val button = rule.onNodeWithContentDescription(string(it))
            if (it == label) button.assertIsDisplayed() else button.assertDoesNotExist()
        }
    }

    fun assertMapViewButtonNotShown() = apply {
        MAP_VIEW_BUTTONS.forEach { rule.onNodeWithContentDescription(string(it)).assertDoesNotExist() }
    }

    fun clickRecenter() = apply { button(R.string.btn_map_recenter).performClick() }

    fun assertRecenterShown(isShown: Boolean) = apply {
        val recenter = button(R.string.btn_map_recenter)
        if (isShown) recenter.assertIsDisplayed() else recenter.assertDoesNotExist()
    }

    /** The system back gesture or key. */
    fun pressSystemBack() = apply {
        rule.runOnUiThread { rule.activity.onBackPressedDispatcher.onBackPressed() }
    }

    fun clickSheetSave() = apply { clickInSheet(R.string.btn_stop_sheet_save) }

    fun clickSheetResume() = apply { clickInSheet(R.string.btn_tracking_resume) }

    fun clickSheetDiscard() = apply { clickInSheet(R.string.btn_tracking_discard) }

    /** Two taps with no recomposition in between, so the buttons still look enabled at the second. */
    fun tapInSheetAtOnce(@StringRes first: Int, @StringRes second: Int) = apply {
        val clicks = listOf(first, second).map { label ->
            assertNotNull(sheetButton(label).fetchSemanticsNode().config[SemanticsActions.OnClick].action)
        }
        rule.runOnUiThread { clicks.forEach { it() } }
    }

    /** What a swipe down or a tap outside does; the sheet offers it to accessibility services as this action. */
    fun closeStopSheet() = apply {
        rule.onNode(SemanticsMatcher.keyIsDefined(SemanticsActions.Dismiss) and inWindowOf(R.string.title_stop_sheet))
            .performSemanticsAction(SemanticsActions.Dismiss)
        rule.waitForIdle()
    }

    /** System back while a sheet or a dialog is open goes to its own window. */
    fun pressSystemBackOnTopWindow() = apply {
        rule.runOnUiThread {
            val dialog = assertIs<ComponentDialog>(ShadowDialog.getLatestDialog(), "a window over the screen")
            dialog.onBackPressedDispatcher.onBackPressed()
        }
        rule.waitForIdle()
    }

    fun confirmDiscard() = apply {
        dialogButton(R.string.dialog_discard_confirm, R.string.dialog_discard_title).performClick()
    }

    fun dismissDiscard() = apply {
        dialogButton(R.string.dialog_discard_dismiss, R.string.dialog_discard_title).performClick()
    }

    /** The Continue button of the location disclosure, which launches the system request. */
    fun clickLocationContinue() = apply {
        dialogButton(
            CoreStrings.permission_location_continue,
            CoreStrings.permission_location_disclosure_title
        ).performClick()
    }

    /** The Not now button of the location disclosure: the system is not asked. */
    fun clickLocationNotNow() = apply {
        dialogButton(
            CoreStrings.permission_location_not_now,
            CoreStrings.permission_location_disclosure_title
        ).performClick()
    }

    /** The button of the dialog that a refusal for good shows, which opens the app's settings. */
    fun clickOpenLocationSettings() = apply {
        dialogButton(
            CoreStrings.permission_location_open_settings,
            CoreStrings.permission_location_denied_title
        ).performClick()
    }

    fun dismissLocationRefusedForGood() = apply {
        dialogButton(
            CoreStrings.permission_location_not_now,
            CoreStrings.permission_location_denied_title
        ).performClick()
    }

    /** The Settings action of the notifications-denied snackbar. */
    fun clickNotificationSettings() = apply {
        rule.onNode(hasText(string(R.string.btn_notification_settings)) and hasClickAction()).performClick()
    }

    /**
     * What the system's permission dialog returns for the last request the screen made, one permission or several:
     * with [granted], the permissions are granted first, as the system would have done.
     */
    fun answerLastPermissionRequest(granted: Boolean) = apply {
        val request = assertNotNull(shadowOf(rule.activity).lastRequestedPermission, "a permission request")
        if (granted) shadowOf(rule.activity.application).grantPermissions(*request.requestedPermissions)
        val result = if (granted) PackageManager.PERMISSION_GRANTED else PackageManager.PERMISSION_DENIED
        // RequestPermission and RequestMultiplePermissions read the same extras.
        val data = Intent()
            .putExtra(RequestMultiplePermissions.EXTRA_PERMISSIONS, request.requestedPermissions)
            .putExtra(
                RequestMultiplePermissions.EXTRA_PERMISSION_GRANT_RESULTS,
                IntArray(request.requestedPermissions.size) { result }
            )
        rule.runOnUiThread {
            val registry = rule.activity.activityResultRegistry
            val delivered = registry.dispatchResult(request.requestCode, Activity.RESULT_OK, data)
            assertTrue(delivered, "a launcher waits for request ${request.requestCode}")
        }
    }

    fun waitForIdle() = apply { rule.waitForIdle() }

    /** Whether the finish card's Discard can be tapped (not while a Finish waits for its snapshot). */
    fun assertDiscardEnabled(enabled: Boolean) = apply {
        val discard = button(R.string.btn_tracking_discard)
        if (enabled) discard.assertIsEnabled() else discard.assertIsNotEnabled()
    }

    /** The not-started state: Back, [message] and Start, and neither metrics nor a session's controls. */
    fun assertNotStarted(message: String) = apply {
        rule.onNodeWithText(message).assertIsDisplayed()
        rule.onNodeWithContentDescription(string(R.string.cd_navigate_back)).assertIsDisplayed()
        assertButtons(shown = listOf(R.string.btn_tracking_start))
        button(R.string.btn_tracking_start).assertIsEnabled()
        assertMetricsNotShown()
    }

    /** A screen with no session that is not to start one: it is opening, or it is being left. */
    fun assertNoControls() = apply { assertButtons(shown = emptyList()) }

    fun assertTrackingControls() = apply {
        assertButtons(shown = listOf(R.string.btn_tracking_pause, R.string.btn_tracking_stop))
    }

    /** A session without its first fix: the chip, Pause that cannot be tapped yet, and Stop. */
    fun assertWaitingForLocation() = apply {
        assertTrackingControls()
        rule.onNodeWithText(FINDING_LOCATION).assertIsDisplayed()
        button(R.string.btn_tracking_pause).assertIsNotEnabled()
        button(R.string.btn_tracking_stop).assertIsEnabled()
    }

    /** A session that has a fix: no chip, and Pause can be tapped. */
    fun assertRecording() = apply {
        assertTrackingControls()
        rule.onNodeWithText(FINDING_LOCATION).assertDoesNotExist()
        button(R.string.btn_tracking_pause).assertIsEnabled()
        button(R.string.btn_tracking_stop).assertIsEnabled()
    }

    fun assertPausedControls() = apply {
        assertButtons(shown = listOf(R.string.btn_tracking_resume, R.string.btn_tracking_stop))
    }

    /** The completed card: its message, Finish and Discard, and none of the session controls. */
    fun assertCompletedCard() = apply {
        rule.onNodeWithText(string(R.string.msg_route_completed)).assertExists()
        assertButtons(shown = listOf(R.string.btn_tracking_finish, R.string.btn_tracking_discard))
    }

    fun assertCompletedCardNotShown() = apply {
        rule.onNodeWithText(string(R.string.msg_route_completed)).assertDoesNotExist()
        button(R.string.btn_tracking_finish).assertDoesNotExist()
        button(R.string.btn_tracking_discard).assertDoesNotExist()
    }

    /**
     * Each metric's label and its value, as `MetricsDisplay` shows them; [speedLabel] is the current speed's while
     * Tracking, the average's while Paused and Finished.
     */
    fun assertMetricsShown(
        distance: String,
        time: String,
        speed: String,
        calories: String,
        speedLabel: Int = CoreStrings.label_speed
    ) = apply {
        listOf(
            CoreStrings.label_distance to distance,
            CoreStrings.label_time to time,
            speedLabel to speed,
            CoreStrings.label_calories to calories
        ).forEach { (label, value) ->
            rule.onNodeWithText(string(label)).assertExists()
            rule.onNodeWithText(value).assertExists()
        }
    }

    fun assertSpeedShown(speed: String) = apply {
        rule.onNodeWithText(string(CoreStrings.label_speed)).assertExists()
        rule.onNodeWithText(speed).assertExists()
    }

    /** As [assertMetricsShown] for a session that records nothing (Paused, Finished): its average speed is shown. */
    fun assertStoppedMetricsShown(distance: String, time: String, averageSpeed: String, calories: String) =
        assertMetricsShown(distance, time, averageSpeed, calories, speedLabel = CoreStrings.label_average_speed)
            .assertAverageSpeedShown(averageSpeed)

    /** The session's average speed in place of the current one (Paused, Finished). */
    fun assertAverageSpeedShown(speed: String) = apply {
        rule.onNodeWithText(string(CoreStrings.label_average_speed)).assertExists()
        rule.onNodeWithText(string(CoreStrings.label_speed)).assertDoesNotExist()
        rule.onNodeWithText(speed).assertExists()
    }

    fun assertTimeShown(time: String) = apply {
        rule.onNodeWithText(string(CoreStrings.label_time)).assertExists()
        rule.onNodeWithText(time).assertExists()
    }

    fun assertDistanceShown(distance: String) = apply {
        rule.onNodeWithText(string(CoreStrings.label_distance)).assertExists()
        rule.onNodeWithText(distance).assertExists()
    }

    fun assertMetricsNotShown() = apply {
        rule.onNodeWithText(string(CoreStrings.label_distance)).assertDoesNotExist()
        rule.onNodeWithText(string(CoreStrings.label_calories)).assertDoesNotExist()
    }

    /** The sheet with its title, [distance] and [time], Resume and Discard; Save or the reason why there is none. */
    fun assertStopSheetShown(distance: String, time: String, tooShortReason: String? = null) = apply {
        assertStopSheetShown()
        sheetText("$distance · $time").assertExists()
        sheetButton(R.string.btn_tracking_resume).assertExists()
        sheetButton(R.string.btn_tracking_discard).assertExists()
        if (tooShortReason == null) {
            sheetButton(R.string.btn_stop_sheet_save).assertExists()
            rule.onNodeWithText("Record at least", substring = true).assertDoesNotExist()
        } else {
            rule.onNodeWithText(string(R.string.btn_stop_sheet_save)).assertDoesNotExist()
            sheetText(tooShortReason).assertExists()
        }
    }

    /** Displayed, not only there: a sheet that was swiped out keeps its nodes. */
    fun assertStopSheetShown() = apply { sheetText(string(R.string.title_stop_sheet)).assertIsDisplayed() }

    fun assertStopSheetNotShown() = apply {
        rule.onNodeWithText(string(R.string.title_stop_sheet)).assertDoesNotExist()
    }

    /** While a save runs the sheet's buttons cannot be tapped. */
    fun assertSheetButtonsEnabled(enabled: Boolean) = apply {
        SHEET_BUTTONS.forEach { label ->
            sheetButton(label).assert(if (enabled) isEnabled() else isNotEnabled())
        }
    }

    /** Each button of the sheet can be scrolled to and is then on screen. */
    fun assertSheetButtonsReachable() = apply {
        SHEET_BUTTONS.forEach { label -> sheetButton(label).performScrollTo().assertIsDisplayed() }
    }

    /** [message] is in the sheet's own window, which covers the snackbar, and a screen reader speaks it. */
    fun assertErrorAnnouncedInStopSheet(@StringRes message: Int) = apply {
        sheetText(string(message))
            .assertExists()
            .assert(SemanticsMatcher.expectValue(SemanticsProperties.LiveRegion, LiveRegionMode.Polite))
    }

    /** The discard confirmation: it says the recording is deleted and cannot be recovered. */
    fun assertDiscardDialogShown() = apply {
        rule.onNode(windowOf(R.string.dialog_discard_title)).assertExists()
        rule.onNodeWithText(string(R.string.dialog_discard_message)).assertExists()
        dialogButton(R.string.dialog_discard_confirm, R.string.dialog_discard_title).assertExists()
        dialogButton(R.string.dialog_discard_dismiss, R.string.dialog_discard_title).assertExists()
    }

    /** No window over the screen but the stop sheet's, if that is open. */
    fun assertDiscardDialogNotShown() = apply {
        rule.onNode(isDialog() and !windowOf(R.string.title_stop_sheet)).assertDoesNotExist()
        rule.onNodeWithText(string(R.string.dialog_discard_title)).assertDoesNotExist()
    }

    fun assertMessageShown(@StringRes message: Int) = apply {
        rule.onNodeWithText(string(message)).assertExists()
    }

    fun assertMessageNotShown(@StringRes message: Int) = apply {
        rule.onNodeWithText(string(message)).assertDoesNotExist()
    }

    fun assertTextNotShown(text: String) = apply { rule.onNodeWithText(text).assertDoesNotExist() }

    /** Lets the shown snackbar's short duration (4 s) and its exit pass on the test clock. */
    fun waitForSnackbarToHide() = apply {
        rule.mainClock.advanceTimeBy(SNACKBAR_SHORT_MILLIS)
        rule.waitForIdle()
    }

    /** Lets a long snackbar's duration (10 s) and its exit pass on the test clock. */
    fun waitForLongSnackbarToHide() = apply {
        rule.mainClock.advanceTimeBy(SNACKBAR_LONG_MILLIS)
        rule.waitForIdle()
    }

    fun assertLocationDisclosureShown() = apply {
        rule.onNodeWithText(string(CoreStrings.permission_location_disclosure_title)).assertExists()
        rule.onNodeWithText(string(CoreStrings.permission_location_disclosure_text)).assertExists()
    }

    fun assertLocationDisclosureNotShown() = apply {
        rule.onNodeWithText(string(CoreStrings.permission_location_disclosure_title)).assertDoesNotExist()
    }

    private fun assertButtons(shown: List<Int>) {
        CONTROL_BUTTONS.forEach { label ->
            if (label in shown) button(label).assertExists() else button(label).assertDoesNotExist()
        }
    }

    /** A screen button by its label; the stop sheet has a Resume and a Discard too. */
    private fun button(@StringRes label: Int): SemanticsNodeInteraction =
        rule.onNode(hasText(string(label)) and hasClickAction() and !hasAnyAncestor(isDialog()))

    /** A button of the dialog with [title]. */
    private fun dialogButton(@StringRes label: Int, @StringRes title: Int): SemanticsNodeInteraction =
        rule.onNode(hasText(string(label)) and hasClickAction() and inWindowOf(title))

    private fun sheetButton(@StringRes label: Int) = dialogButton(label, R.string.title_stop_sheet)

    private fun sheetText(text: String): SemanticsNodeInteraction =
        rule.onNode(hasText(text) and inWindowOf(R.string.title_stop_sheet))

    /**
     * Through the button's click action: under Robolectric an injected touch does not reach a ModalBottomSheet's
     * window. As a touch, it does nothing to a disabled button.
     */
    private fun clickInSheet(@StringRes label: Int) {
        sheetButton(label).assertIsEnabled().performSemanticsAction(SemanticsActions.OnClick)
    }

    private fun windowOf(@StringRes title: Int): SemanticsMatcher =
        isDialog() and hasAnyDescendant(hasText(string(title)))

    private fun inWindowOf(@StringRes title: Int): SemanticsMatcher = hasAnyAncestor(windowOf(title))

    private fun string(@StringRes id: Int): String = rule.activity.getString(id)

    private companion object {
        /** Word for word from `design/tracking/spec.md#tracking.waiting`. */
        const val FINDING_LOCATION = "Finding your location…"

        /** `SnackbarDuration.Short` without accessibility services, plus a margin. */
        const val SNACKBAR_SHORT_MILLIS = 5_000L

        /** `SnackbarDuration.Long` without accessibility services, plus a margin. */
        const val SNACKBAR_LONG_MILLIS = 11_000L

        val SHEET_BUTTONS =
            listOf(R.string.btn_stop_sheet_save, R.string.btn_tracking_resume, R.string.btn_tracking_discard)

        val MAP_VIEW_BUTTONS = listOf(R.string.cd_switch_to_2d, R.string.cd_switch_to_3d)

        val CONTROL_BUTTONS = listOf(
            R.string.btn_tracking_start,
            R.string.btn_tracking_pause,
            R.string.btn_tracking_resume,
            R.string.btn_tracking_stop,
            R.string.btn_tracking_finish,
            R.string.btn_tracking_discard
        )
    }
}

private typealias CoreStrings = dev.roozbahani.trailmetrics.core.ui.R.string
