package dev.roozbahani.trailmetrics.feature.route

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import androidx.activity.ComponentActivity
import androidx.activity.result.contract.ActivityResultContracts.RequestMultiplePermissions
import androidx.annotation.PluralsRes
import androidx.annotation.StringRes
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasAnyDescendant
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasProgressBarRangeInfo
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.AndroidComposeTestRule
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.text.AnnotatedString
import androidx.lifecycle.ViewModelProvider
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.RoutePoint
import dev.roozbahani.trailmetrics.domain.model.ThemeMode
import org.robolectric.Shadows.shadowOf
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * Drives the real [RouteRoot] (ViewModel from Koin) and reads what it shows. The map is not
 * rendered under [LocalInspectionMode], so a map long-press or a marker tap is the action the
 * map would dispatch, sent to the ViewModel the Root uses (the activity's, default key).
 */
class RouteScreenRobot(private val rule: AndroidComposeTestRule<*, ComponentActivity>) {

    private lateinit var viewModel: RouteViewModel
    private lateinit var colorScheme: ColorScheme

    fun setContent(
        onStartTrackingClicked: (Coordinates, List<Coordinates>, ActivityType) -> Unit = { _, _, _ -> }
    ) = apply {
        rule.setContent {
            TrailMetricsTheme {
                colorScheme = MaterialTheme.colorScheme
                CompositionLocalProvider(LocalInspectionMode provides true) {
                    RouteRoot(onStartTrackingClicked = onStartTrackingClicked)
                }
            }
        }
        viewModel = ViewModelProvider(rule.activity)[RouteViewModel::class.java]
    }

    /** What `onMapLongClicked` dispatches. */
    fun longPressMap(vararg coordinates: Coordinates) = apply {
        coordinates.forEach { viewModel.onAction(RouteAction.MapTapped(it)) }
    }

    /** What a waypoint marker's `onClick` dispatches. */
    fun tapWaypointMarker(waypoint: RoutePoint) = apply {
        viewModel.onAction(RouteAction.WaypointRemoved(waypoint))
    }

    fun clickGenerate() = apply {
        rule.onNodeWithText(string(R.string.btn_generate_route)).performClick()
    }

    /** The Retry action of the no-connection snackbar. */
    fun clickRetry() = apply {
        rule.onNodeWithText(string(R.string.btn_retry)).performClick()
    }

    fun doubleTapGenerate() = apply {
        doubleTap(R.string.btn_generate_route)
    }

    /** The panel's Reset button (its text), the only Reset of the screen. */
    fun clickResetInPanel() = apply {
        rule.onNodeWithText(string(R.string.btn_reset_route)).performClick()
    }

    fun selectActivityType(type: ActivityType) = apply {
        rule.onNodeWithText(string(labelOf(type))).performClick()
    }

    fun clickStartTracking() = apply {
        rule.onNodeWithText(string(R.string.btn_start_tracking)).performClick()
    }

    fun doubleTapStartTracking() = apply {
        doubleTap(R.string.btn_start_tracking)
    }

    /** Start without a route (`route.empty-type`): its label is exactly "Start", which "Start Tracking" is not. */
    fun clickStart() = apply {
        rule.onNodeWithText(string(R.string.btn_start)).performClick()
    }

    /** Start without a route and its hint are shown in the panel, Start enabled or not as [enabled] says. */
    fun assertStartWithoutRouteShown(enabled: Boolean) = apply {
        assertTypeSelectorAndContentInPanel(R.string.hint_start_without_route, R.string.btn_start)
        val start = rule.onNodeWithText(string(R.string.btn_start))
        if (enabled) start.assertIsEnabled() else start.assertIsNotEnabled()
    }

    /** Start (exactly "Start") is shown and cannot be tapped (`route.empty-no-type`). */
    fun assertStartDisabled() = apply {
        rule.onNodeWithText(string(R.string.btn_start)).assertIsNotEnabled()
    }

    fun assertStartWithoutRouteNotShown() = apply {
        rule.onNodeWithText(string(R.string.btn_start)).assertDoesNotExist()
        rule.onNodeWithText(string(R.string.hint_start_without_route)).assertDoesNotExist()
    }

    /** The top-left icon button, which opens the profile sheet. */
    fun clickProfileIcon() = apply {
        rule.onNodeWithContentDescription(string(R.string.cd_user_profile)).performClick()
    }

    /** Through the segment's click action, for the same reason as [clickSave]. */
    fun chooseTheme(themeMode: ThemeMode) = apply {
        rule.onNodeWithText(string(labelOf(themeMode))).performSemanticsAction(SemanticsActions.OnClick)
    }

    /** What a swipe down or a tap outside does; the sheet offers it to accessibility services as this action. */
    fun dismissProfileSheet() = apply {
        rule.onNode(SemanticsMatcher.keyIsDefined(SemanticsActions.Dismiss))
            .performSemanticsAction(SemanticsActions.Dismiss)
        rule.waitForIdle()
    }

    /** [themeMode] is the one selected segment; null: none is. */
    fun assertThemeSelected(themeMode: ThemeMode?) = apply {
        ThemeMode.entries.forEach {
            val segment = rule.onNodeWithText(string(labelOf(it)))
            if (it == themeMode) segment.assertIsSelected() else segment.assertIsNotSelected()
        }
    }

    fun enterWeight(text: String) = apply {
        rule.onNode(hasSetTextAction()).performTextReplacement(text)
    }

    /**
     * Through the button's click action: under Robolectric an injected touch does not reach a
     * ModalBottomSheet's window (checked with a bare sheet and button), while the action runs the
     * same `onClick`.
     */
    fun clickSave() = apply {
        rule.onNodeWithText(string(R.string.btn_save)).performSemanticsAction(SemanticsActions.OnClick)
    }

    /** Cancel of the profile sheet, through its click action as [clickSave]. */
    fun clickCancel() = apply {
        rule.onNodeWithText(string(R.string.btn_cancel)).performSemanticsAction(SemanticsActions.OnClick)
        rule.waitForIdle()
    }

    /** The Continue button of the location disclosure, which launches the system request. */
    fun clickLocationContinue() = apply {
        rule.onNodeWithText(string(CoreStrings.permission_location_continue)).performClick()
    }

    /**
     * What the system's permission dialog returns for the last request the screen made: with [granted], both
     * location permissions are granted first, as the system would have done.
     */
    fun answerLastPermissionRequest(granted: Boolean) = apply {
        val request = assertNotNull(shadowOf(rule.activity).lastRequestedPermission, "a permission request")
        if (granted) shadowOf(rule.activity.application).grantPermissions(*request.requestedPermissions)
        val result = if (granted) PackageManager.PERMISSION_GRANTED else PackageManager.PERMISSION_DENIED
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

    fun waitForIdle() = apply {
        rule.waitForIdle()
    }

    /**
     * Lets the shown snackbar's short duration (4 s) and its exit pass on the test clock, so the
     * next queued message shows.
     */
    fun waitForSnackbarToHide() = apply {
        rule.mainClock.advanceTimeBy(SNACKBAR_SHORT_MILLIS)
        rule.waitForIdle()
    }

    fun assertGenerateEnabled() = apply {
        rule.onNodeWithText(string(R.string.btn_generate_route)).assertIsEnabled()
    }

    fun assertGenerateDisabled() = apply {
        rule.onNodeWithText(string(R.string.btn_generate_route)).assertIsNotEnabled()
    }

    fun assertGenerateNotShown() = apply {
        rule.onNodeWithText(string(R.string.btn_generate_route)).assertDoesNotExist()
    }

    /** The Generate button shows its indicator instead of its label and can't be tapped. */
    fun assertGenerateLoading() = apply {
        rule.onNode(hasClickAction() and hasAnyDescendant(hasProgressBarRangeInfo(ProgressBarRangeInfo.Indeterminate)))
            .assertIsNotEnabled()
        rule.onNodeWithText(string(R.string.btn_generate_route)).assertDoesNotExist()
    }

    fun assertNotLoading() = apply {
        rule.onNode(hasProgressBarRangeInfo(ProgressBarRangeInfo.Indeterminate)).assertDoesNotExist()
    }

    /** The panel's routed content (Reset and Start Tracking); the type selector is in the panel in every state. */
    fun assertPanelShown() = apply {
        rule.onNodeWithText(string(R.string.btn_start_tracking)).assertExists()
        rule.onNodeWithText(string(R.string.btn_reset_route)).assertExists()
    }

    /**
     * No routed content in the panel; see [assertPanelShown]. For now only Start Tracking is checked: Reset is in the
     * panel while placing and when ready too. A5 (generating: Reset hidden) and A7 (the error banner) restore the
     * spec's assertion for their states.
     */
    fun assertPanelNotShown() = apply {
        rule.onNodeWithText(string(R.string.btn_start_tracking)).assertDoesNotExist()
    }

    /** The "Activity type" label, the three types and [contentTexts] are each inside the panel. */
    fun assertTypeSelectorAndContentInPanel(@StringRes vararg contentTexts: Int) = apply {
        val inPanel = hasAnyAncestor(hasTestTag(ROUTE_PANEL_TAG))
        val typeTexts = listOf(R.string.label_activity_type) + ActivityType.entries.map { labelOf(it) }
        val texts = typeTexts + contentTexts.toList()
        texts.forEach { rule.onNode(hasText(string(it)) and inPanel).assertExists() }
    }

    /**
     * `route.placing`: the counter "<n> of 3 points", the hint to remove a point, the bar with [count] of 3 segments
     * filled and Reset, in the panel; no Generate and no Start.
     */
    fun assertPlacingShown(count: Int) = apply {
        assertTypeSelectorAndContentInPanel(R.string.hint_tap_point_to_remove, R.string.btn_reset_route)
        rule.onNode(hasText(quantityString(R.plurals.route_points_of_required, count, REQUIRED_POINTS)) and inPanel)
            .assertExists()
        rule.onAllNodesWithTag(ROUTE_POINTS_SEGMENT_FILLED_TAG).assertCountEquals(count)
        rule.onAllNodesWithTag(ROUTE_POINTS_SEGMENT_EMPTY_TAG).assertCountEquals(REQUIRED_POINTS - count)
        assertGenerateNotShown()
        rule.onNodeWithText(string(R.string.btn_start)).assertDoesNotExist()
        rule.onNodeWithText(string(R.string.btn_start_tracking)).assertDoesNotExist()
    }

    /** `route.ready`: "<n> points placed", Reset and Generate route in the panel; no counter of missing points. */
    fun assertReadyShown(count: Int) = apply {
        assertTypeSelectorAndContentInPanel(R.string.btn_reset_route, R.string.btn_generate_route)
        rule.onNode(hasText(quantityString(R.plurals.route_points_placed, count)) and inPanel).assertExists()
        rule.onNodeWithText(string(R.string.hint_tap_point_to_remove)).assertDoesNotExist()
        rule.onAllNodesWithTag(ROUTE_POINTS_SEGMENT_FILLED_TAG).assertCountEquals(0)
        rule.onAllNodesWithTag(ROUTE_POINTS_SEGMENT_EMPTY_TAG).assertCountEquals(0)
    }

    /**
     * Reset is the panel's one button with its text, nothing on screen carries it as a content description (the
     * top-right icon button is gone), and it is filled with `secondary-container` (tonal), read at its left end,
     * where it has no icon or text. The window is drawn to a bitmap: `captureToImage` times out under Robolectric here.
     */
    fun assertResetIsTonalAndOnlyInPanel() = apply {
        rule.onNodeWithContentDescription(string(R.string.btn_reset_route)).assertDoesNotExist()
        rule.onAllNodesWithText(string(R.string.btn_reset_route)).assertCountEquals(1)
        val bounds = rule.onNode(hasText(string(R.string.btn_reset_route)) and hasClickAction() and inPanel)
            .fetchSemanticsNode()
            .boundsInWindow
        var pixel = 0
        rule.runOnUiThread {
            val window = rule.activity.window.decorView
            val bitmap = Bitmap.createBitmap(window.width, window.height, Bitmap.Config.ARGB_8888)
            window.draw(Canvas(bitmap))
            pixel = bitmap.getPixel((bounds.left + bounds.height / 4).toInt(), bounds.center.y.toInt())
            bitmap.recycle()
        }
        assertEquals(colorScheme.secondaryContainer.toArgb(), pixel, "Reset's container color")
    }

    fun assertActivityTypeSelected(type: ActivityType) = apply {
        rule.onNodeWithText(string(labelOf(type))).assertIsSelected()
    }

    fun assertNoActivityTypeSelected() = apply {
        ActivityType.entries.forEach { rule.onNodeWithText(string(labelOf(it))).assertIsNotSelected() }
    }

    /** Of the two hints that ask for a type, [hint] is shown, or none when it is null. */
    fun assertTypeHint(@StringRes hint: Int?) = apply {
        listOf(R.string.hint_choose_activity_type_to_start, R.string.hint_choose_activity_type_first).forEach {
            val node = rule.onNodeWithText(string(it))
            if (it == hint) node.assertExists() else node.assertDoesNotExist()
        }
    }

    fun assertProfileSheetShown() = apply {
        rule.onNodeWithText(string(R.string.title_profile_settings)).assertExists()
    }

    fun assertProfileSheetNotShown() = apply {
        rule.onNodeWithText(string(R.string.title_profile_settings)).assertDoesNotExist()
    }

    fun assertWeightShown(text: String) = apply {
        rule.onNode(hasSetTextAction())
            .assert(SemanticsMatcher.expectValue(SemanticsProperties.EditableText, AnnotatedString(text)))
    }

    /**
     * [message] is in the sheet's own window, which covers the snackbar, and a screen reader speaks it when it
     * appears.
     */
    fun assertErrorAnnouncedInProfileSheet(@StringRes message: Int) = apply {
        val isInSheet = hasAnyAncestor(hasAnyDescendant(hasText(string(R.string.title_profile_settings))))
        rule.onNode(hasText(string(message)) and isInSheet)
            .performScrollTo()
            .assertIsDisplayed()
            .assert(SemanticsMatcher.expectValue(SemanticsProperties.LiveRegion, LiveRegionMode.Polite))
    }

    fun assertSaveEnabled() = apply {
        rule.onNodeWithText(string(R.string.btn_save)).assertIsEnabled()
    }

    fun assertSaveDisabled() = apply {
        rule.onNodeWithText(string(R.string.btn_save)).assertIsNotEnabled()
    }

    fun assertMessageShown(@StringRes message: Int) = apply {
        rule.onNodeWithText(string(message)).assertExists()
    }

    fun assertMessageNotShown(@StringRes message: Int) = apply {
        rule.onNodeWithText(string(message)).assertDoesNotExist()
    }

    fun assertLocationDisclosureShown() = apply {
        rule.onNodeWithText(string(CoreStrings.permission_location_disclosure_title)).assertExists()
        rule.onNodeWithText(string(CoreStrings.permission_location_disclosure_text)).assertExists()
    }

    fun assertLocationDisclosureNotShown() = apply {
        rule.onNodeWithText(string(CoreStrings.permission_location_disclosure_title)).assertDoesNotExist()
    }

    /** Two taps with no move in between, so the second lands before any recomposition can remove the button. */
    private fun doubleTap(@StringRes text: Int) {
        rule.onNodeWithText(string(text)).performTouchInput {
            down(center)
            up()
            down(center)
            up()
        }
    }

    @StringRes
    private fun labelOf(type: ActivityType): Int = when (type) {
        ActivityType.Running -> CoreStrings.activity_type_running
        ActivityType.Cycling -> CoreStrings.activity_type_cycling
        ActivityType.Walking -> CoreStrings.activity_type_walking
    }

    @StringRes
    private fun labelOf(themeMode: ThemeMode): Int = when (themeMode) {
        ThemeMode.System -> R.string.theme_mode_system
        ThemeMode.Light -> R.string.theme_mode_light
        ThemeMode.Dark -> R.string.theme_mode_dark
    }

    private fun string(@StringRes id: Int): String = rule.activity.getString(id)

    private fun quantityString(@PluralsRes id: Int, count: Int, vararg more: Any): String =
        rule.activity.resources.getQuantityString(id, count, count, *more)

    private val inPanel = hasAnyAncestor(hasTestTag(ROUTE_PANEL_TAG))

    private companion object {
        /** Longer than Material 3's `SnackbarDuration.Short` (4 s) plus its exit animation. */
        const val SNACKBAR_SHORT_MILLIS = 5_000L

        /** The points of a route (`design/route/spec.md#route.ready`). */
        const val REQUIRED_POINTS = 3
    }
}

private typealias CoreStrings = dev.roozbahani.trailmetrics.core.ui.R.string
