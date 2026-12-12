package dev.roozbahani.trailmetrics.feature.tracking

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import androidx.activity.ComponentActivity
import androidx.activity.result.contract.ActivityResultContracts.RequestMultiplePermissions
import androidx.annotation.StringRes
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.State
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.junit4.AndroidComposeTestRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTouchInput
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import org.robolectric.Shadows.shadowOf
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * Drives the real [TrackingRoot] (ViewModel from Koin) and reads what it shows. By default the
 * map is not rendered ([LocalInspectionMode]); with `inspectionMode = false` maps-compose runs
 * over whatever `MapView` the test class provides (see `ShadowMapView`).
 */
class TrackingScreenRobot(private val rule: AndroidComposeTestRule<*, ComponentActivity>) {

    fun setContent(
        startPoint: Coordinates,
        plannedRoutePoints: List<Coordinates>,
        onNavigateBack: () -> Unit,
        inspectionMode: Boolean = true,
        isRootShown: State<Boolean> = mutableStateOf(true),
        isDarkTheme: State<Boolean> = mutableStateOf(false)
    ) = apply {
        rule.setContent {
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
    }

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

    /** The system back gesture or key. */
    fun pressSystemBack() = apply {
        rule.runOnUiThread { rule.activity.onBackPressedDispatcher.onBackPressed() }
    }

    fun confirmExit() = apply { dialogButton(R.string.dialog_exit_tracking_confirm).performClick() }

    fun dismissExit() = apply { dialogButton(R.string.dialog_exit_tracking_dismiss).performClick() }

    fun confirmDiscard() = apply { dialogButton(R.string.dialog_discard_finished_confirm).performClick() }

    fun dismissDiscard() = apply { dialogButton(R.string.dialog_discard_finished_dismiss).performClick() }

    /** The Continue button of the location disclosure, which launches the system request. */
    fun clickLocationContinue() = apply { dialogButton(CoreStrings.permission_location_continue).performClick() }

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

    fun assertIdleControls() = apply {
        assertButtons(shown = listOf(R.string.btn_tracking_start))
    }

    fun assertTrackingControls() = apply {
        assertButtons(shown = listOf(R.string.btn_tracking_pause, R.string.btn_tracking_stop))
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

    fun assertExitDialogShown() = apply {
        rule.onNode(isDialog()).assertExists()
        rule.onNodeWithText(string(R.string.dialog_exit_tracking_title)).assertExists()
        rule.onNodeWithText(string(R.string.dialog_exit_tracking_message)).assertExists()
    }

    fun assertExitDialogNotShown() = apply {
        rule.onNode(isDialog()).assertDoesNotExist()
        rule.onNodeWithText(string(R.string.dialog_exit_tracking_title)).assertDoesNotExist()
    }

    /** The discard confirmation: it says the recording is deleted and cannot be recovered. */
    fun assertDiscardDialogShown() = apply {
        rule.onNode(isDialog()).assertExists()
        rule.onNodeWithText(string(R.string.dialog_discard_finished_title)).assertExists()
        rule.onNodeWithText(string(R.string.dialog_discard_finished_message)).assertExists()
        dialogButton(R.string.dialog_discard_finished_confirm).assertExists()
        dialogButton(R.string.dialog_discard_finished_dismiss).assertExists()
    }

    fun assertDiscardDialogNotShown() = apply {
        rule.onNode(isDialog()).assertDoesNotExist()
        rule.onNodeWithText(string(R.string.dialog_discard_finished_title)).assertDoesNotExist()
    }

    fun assertMessageShown(@StringRes message: Int) = apply {
        rule.onNodeWithText(string(message)).assertExists()
    }

    fun assertMessageNotShown(@StringRes message: Int) = apply {
        rule.onNodeWithText(string(message)).assertDoesNotExist()
    }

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

    /** A screen button by its label; the exit dialog's confirm button has the same text as Stop. */
    private fun button(@StringRes label: Int): SemanticsNodeInteraction =
        rule.onNode(hasText(string(label)) and hasClickAction() and !hasAnyAncestor(isDialog()))

    private fun dialogButton(@StringRes label: Int): SemanticsNodeInteraction =
        rule.onNode(hasText(string(label)) and hasClickAction() and hasAnyAncestor(isDialog()))

    private fun string(@StringRes id: Int): String = rule.activity.getString(id)

    private companion object {
        /** `SnackbarDuration.Short` without accessibility services, plus a margin. */
        const val SNACKBAR_SHORT_MILLIS = 5_000L

        /** `SnackbarDuration.Long` without accessibility services, plus a margin. */
        const val SNACKBAR_LONG_MILLIS = 11_000L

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
