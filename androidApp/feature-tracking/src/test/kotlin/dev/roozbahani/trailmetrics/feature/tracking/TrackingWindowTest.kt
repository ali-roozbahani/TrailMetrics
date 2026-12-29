package dev.roozbahani.trailmetrics.feature.tracking

import android.view.Window
import android.view.WindowInsets
import android.view.WindowInsetsController
import androidx.activity.ComponentActivity
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.performSemanticsAction
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.tracking.StopRequest
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowDialog
import kotlin.test.assertEquals
import kotlin.test.assertNotNull

/**
 * Which windows of Tracking ask the system to hide the status bar. What the system then shows is in
 * `TrackingRotationTest` (androidTest), where the card stays in [TrackingScreenLandscapeTest].
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], qualifiers = TrackingScreenLandscapeTest.PHONE)
class TrackingWindowTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private var isShown by mutableStateOf(true)

    private fun show(state: TrackingScreenState) {
        composeRule.setContent {
            CompositionLocalProvider(LocalInspectionMode provides true) {
                TrailMetricsTheme(darkTheme = false) {
                    if (isShown) {
                        TrackingScreen(
                            state = state,
                            liveValues = TrackingLiveValues(elapsedMillis = { 0L }, compassHeading = { null }),
                            onAction = {},
                            initialStartPoint = START,
                            snackBarHostState = remember { SnackbarHostState() },
                            platformActions = TrackingPlatformActions({}, { null }, {})
                        )
                    }
                }
            }
        }
        composeRule.waitForIdle()
    }

    /** Through the click action: under Robolectric an injected touch does not reach a ModalBottomSheet's window. */
    private fun openDiscardQuestion() {
        val sheet = topDialog()
        val discard = hasText(composeRule.activity.getString(R.string.btn_tracking_discard)) and hasClickAction()
        composeRule.onNode(discard and hasAnyAncestor(isDialog()))
            .performSemanticsAction(SemanticsActions.OnClick)
        composeRule.waitForIdle()
        check(topDialog() != sheet) { "the discard question is not open" }
    }

    private fun assertBars(window: Window, isStatusBarShown: Boolean, what: String) {
        val requested = window.requestedVisibleTypes()
        assertEquals(isStatusBarShown, requested and WindowInsets.Type.statusBars() != 0, "$what: the status bar")
        assertEquals(true, requested and WindowInsets.Type.navigationBars() != 0, "$what: the navigation bar")
    }

    /** The SDK hides the getter; Robolectric runs the framework's own controller. */
    private fun Window.requestedVisibleTypes(): Int {
        val controller = assertNotNull(insetsController, "the window has no insets controller")
        return WindowInsetsController::class.java.getMethod("getRequestedVisibleTypes").invoke(controller) as Int
    }

    private fun topDialog(): Window = assertNotNull(ShadowDialog.getLatestDialog()?.window, "no dialog is open")

    @Test
    fun `in landscape the status bar is hidden until the screen is left`() {
        show(RECORDING)
        assertBars(composeRule.activity.window, isStatusBarShown = false, what = "Tracking")

        isShown = false
        composeRule.waitForIdle()

        assertBars(composeRule.activity.window, isStatusBarShown = true, what = "the next screen")
    }

    @Test
    fun `in landscape the status bar stays hidden over the stop sheet and the discard question`() {
        show(STOPPED)
        assertBars(topDialog(), isStatusBarShown = false, what = "the sheet")

        openDiscardQuestion()

        assertBars(topDialog(), isStatusBarShown = false, what = "the question")
        assertBars(composeRule.activity.window, isStatusBarShown = false, what = "Tracking")
    }

    @Test
    fun `in landscape the status bar stays hidden over the way to the location settings`() {
        composeRule.setContent { TrailMetricsTheme { LocationRefusedForGoodDialog({}, {}) } }
        composeRule.waitForIdle()

        assertBars(topDialog(), isStatusBarShown = false, what = "the dialog")
    }

    @Test
    @Config(qualifiers = "en-rIE-w411dp-h891dp-port")
    fun `in portrait every window keeps the status bar`() {
        show(STOPPED)
        assertBars(topDialog(), isStatusBarShown = true, what = "the sheet")
        openDiscardQuestion()
        assertBars(topDialog(), isStatusBarShown = true, what = "the question")
        assertBars(composeRule.activity.window, isStatusBarShown = true, what = "Tracking")
    }

    private companion object {
        val START = Coordinates(latitude = 52.520, longitude = 13.405)
        val METRICS = TrackingMetrics(
            elapsedMillis = 0L,
            lastUpdateElapsedRealtimeMillis = 0L,
            distanceMeters = 12_340.0,
            path = listOf(START)
        )
        val RECORDING = TrackingScreenState(trackingState = TrackingState.Tracking(METRICS))
        val STOPPED = TrackingScreenState(
            trackingState = TrackingState.Paused(METRICS),
            stopRequest = StopRequest(wasRecording = false)
        )
    }
}
