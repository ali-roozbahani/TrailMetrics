package dev.roozbahani.trailmetrics.feature.history

import androidx.activity.ComponentActivity
import androidx.activity.ComponentDialog
import androidx.annotation.StringRes
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasProgressBarRangeInfo
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.junit4.AndroidComposeTestRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipe
import androidx.compose.ui.test.swipeLeft
import androidx.compose.ui.unit.dp
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.domain.model.ActivityRecord
import dev.roozbahani.trailmetrics.core.ui.format.MetricTexts
import org.robolectric.shadows.ShadowDialog
import java.util.Locale
import java.util.TimeZone
import kotlin.test.assertTrue

/**
 * Drives the real [HistoryRoot] (ViewModel from Koin) and reads what it shows.
 * The expected metric texts are those of en-IE, the locale the screen test classes pin.
 */
class HistoryScreenRobot(private val rule: AndroidComposeTestRule<*, ComponentActivity>) {

    private val metricTexts by lazy { MetricTexts(Locale.forLanguageTag("en-IE"), rule.activity.resources) }

    private val dateTexts by lazy {
        ActivityDateTexts(Locale.forLanguageTag("en-IE"), TimeZone.getDefault(), rule.activity.resources)
    }

    fun setContent(onActivityClicked: (Long) -> Unit = {}, onGoToRouteClicked: () -> Unit = {}) = apply {
        rule.setContent {
            TrailMetricsTheme {
                HistoryRoot(onActivityClicked = onActivityClicked, onGoToRouteClicked = onGoToRouteClicked)
            }
        }
    }

    /** Clicks the row through its type label, which sits on the row's card. */
    fun clickRow(@StringRes typeLabel: Int) = apply {
        rule.onNodeWithText(string(typeLabel)).performClick()
    }

    /** A slow drag of the row to the left, past half of the action's width, that rests on the Delete action. */
    fun swipeOpen(@StringRes typeLabel: Int) = apply {
        rule.onNodeWithText(string(typeLabel)).performTouchInput {
            swipe(
                start = center,
                end = center.copy(x = center.x - OPENING_DRAG.toPx()),
                durationMillis = SLOW_SWIPE_MILLIS
            )
        }
        rule.waitForIdle()
    }

    /** The row dragged over its whole width. */
    fun swipeFully(@StringRes typeLabel: Int) = apply {
        rule.onNodeWithText(string(typeLabel)).performTouchInput { swipeLeft() }
        rule.waitForIdle()
    }

    /** The action that the open swipe shows. */
    fun clickSwipeAction() = apply { rule.onNode(swipeAction).performClick() }

    /** The row's custom accessibility action, as a screen reader's menu calls it. */
    fun performDeleteAccessibilityAction(@StringRes typeLabel: Int) = apply {
        val actions = rule.onNodeWithText(string(typeLabel)).fetchSemanticsNode()
            .config[SemanticsActions.CustomActions]
        val delete = actions.single { it.label == string(R.string.action_delete) }
        rule.runOnUiThread { assertTrue(delete.action()) }
        rule.waitForIdle()
    }

    /** Opens the confirmation as a user does: swipe, then the action. */
    fun requestDelete(@StringRes typeLabel: Int) = apply {
        swipeOpen(typeLabel)
        clickSwipeAction()
    }

    fun clickGoToRoute() = apply {
        rule.onNodeWithText(string(R.string.btn_go_to_route)).performClick()
    }

    fun confirmDelete() = apply { rule.onNode(confirmButton).performClick() }

    /** Two taps in one frame, both delivered before the dialog closes (`DetailsScreenRobot.confirmDeleteTwice`). */
    fun confirmDeleteTwice() = apply {
        rule.onNode(confirmButton).performTouchInput {
            down(center)
            up()
            down(center)
            up()
        }
        rule.waitForIdle()
    }

    fun cancelDelete() = apply {
        rule.onNodeWithText(string(R.string.dialog_delete_activity_dismiss)).performClick()
        rule.waitForIdle()
    }

    fun dismissDialogWithBack() = apply {
        rule.waitForIdle()
        rule.runOnUiThread {
            (ShadowDialog.getLatestDialog() as ComponentDialog).onBackPressedDispatcher.onBackPressed()
        }
        rule.waitForIdle()
    }

    fun assertSwipeOpen() = apply { rule.onNode(swipeAction).assertIsDisplayed() }

    fun assertSwipeClosed() = apply { rule.onNode(swipeAction).assertDoesNotExist() }

    private val swipeAction: SemanticsMatcher
        get() = hasText(string(R.string.action_delete)) and hasClickAction() and !hasAnyAncestor(isDialog())

    private val confirmButton: SemanticsMatcher
        get() = hasText(string(R.string.dialog_delete_activity_confirm)) and hasAnyAncestor(isDialog())

    fun assertLoading() = apply {
        rule.onNode(hasProgressBarRangeInfo(ProgressBarRangeInfo.Indeterminate)).assertExists()
    }

    fun assertNotLoading() = apply {
        rule.onNode(hasProgressBarRangeInfo(ProgressBarRangeInfo.Indeterminate)).assertDoesNotExist()
    }

    fun assertEmptyStateShown() = apply {
        rule.onNodeWithText(string(R.string.msg_no_activities)).assertExists()
    }

    fun assertEmptyStateNotShown() = apply {
        rule.onNodeWithText(string(R.string.msg_no_activities)).assertDoesNotExist()
    }

    /** One row (its card merges its texts) shows the type label, start time and metrics. */
    fun assertRowShown(activity: ActivityRecord, @StringRes typeLabel: Int) = apply {
        rule.onNode(
            hasText(string(typeLabel)) and
                hasText(startedAt(activity)) and
                hasText(metricTexts.distance(activity.distanceMeters)) and
                hasText(metricTexts.elapsedTime(activity.durationMillis)) and
                hasText(metricTexts.calories(activity.calories))
        ).assertExists()
    }

    /** A text on screen, inside a row (whose card merges its texts) or not. */
    fun assertTextShown(text: String) = apply {
        rule.onNode(hasText(text)).assertExists()
    }

    fun assertTextNotShown(text: String) = apply {
        rule.onNode(hasText(text)).assertDoesNotExist()
    }

    fun assertRowNotShown(activity: ActivityRecord) = apply {
        rule.onNodeWithText(startedAt(activity)).assertDoesNotExist()
    }

    fun assertDialogShown() = apply {
        rule.onNodeWithText(string(R.string.dialog_delete_activity_title)).assertExists()
    }

    fun assertDialogNotShown() = assertDialogClosed()

    fun assertDialogClosed() = apply {
        rule.onNodeWithText(string(R.string.dialog_delete_activity_title)).assertDoesNotExist()
    }

    fun assertErrorShown() = apply {
        rule.onNodeWithText(string(CoreStrings.msg_general_error)).assertExists()
    }

    /** Exactly one error message on screen: a second one waits for the first to be dismissed. */
    fun assertOneErrorShown() = apply {
        rule.onAllNodesWithText(string(CoreStrings.msg_general_error)).assertCountEquals(1)
    }

    fun assertErrorNotShown() = apply {
        rule.onNodeWithText(string(CoreStrings.msg_general_error)).assertDoesNotExist()
    }

    /** Lets the shown snackbar's short duration (4 s) and its exit pass on the test clock. */
    fun waitForSnackbarToHide() = apply {
        rule.mainClock.advanceTimeBy(SNACKBAR_SHORT_MILLIS)
        rule.waitForIdle()
    }

    private fun startedAt(activity: ActivityRecord): String =
        dateTexts.dayAndTime(activity.startedAtEpochMillis)

    private fun string(@StringRes id: Int): String = rule.activity.getString(id)

    private companion object {
        /** `SnackbarDuration.Short` without accessibility services, plus a margin. */
        const val SNACKBAR_SHORT_MILLIS = 5_000L
        const val SLOW_SWIPE_MILLIS = 1_000L

        /** Past half of the 96 dp action, touch slop included, and short of half of the way to a full swipe. */
        val OPENING_DRAG = 90.dp
    }
}
