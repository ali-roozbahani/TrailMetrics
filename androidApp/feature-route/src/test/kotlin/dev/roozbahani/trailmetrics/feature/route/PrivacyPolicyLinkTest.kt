package dev.roozbahani.trailmetrics.feature.route

import android.content.Intent
import androidx.activity.ComponentActivity
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performSemanticsAction
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull

/** The profile sheet's link to the published privacy policy, under Robolectric. */
@RunWith(RobolectricTestRunner::class)
// A phone-sized screen, so the profile sheet opens fully and its entries are on screen.
@Config(sdk = [35], qualifiers = "w411dp-h891dp")
class PrivacyPolicyLinkTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private fun string(id: Int, vararg args: Any): String = composeRule.activity.getString(id, *args)

    private fun showSheet() {
        composeRule.setContent { UserProfileBottomSheet(initialWeightKg = null, onDismiss = {}, onAction = {}) }
    }

    // Through the click action: under Robolectric an injected touch does not reach a ModalBottomSheet's window
    // (`RouteScreenRobot.clickSave`).
    private fun clickPrivacyPolicy() {
        composeRule.onNodeWithText(string(R.string.btn_privacy_policy)).performSemanticsAction(SemanticsActions.OnClick)
        composeRule.waitForIdle()
    }

    @Test
    fun `the Privacy Policy entry opens the published policy in the browser`() {
        showSheet()

        clickPrivacyPolicy()

        val started = assertNotNull(shadowOf(composeRule.activity).nextStartedActivity, "an activity was started")
        assertEquals(Intent.ACTION_VIEW, started.action)
        assertEquals("https://ali-roozbahani.github.io/TrailMetrics/privacy-policy.html", started.dataString)
        composeRule.onNodeWithText(string(R.string.msg_privacy_policy_no_browser, PrivacyPolicy.URL))
            .assertDoesNotExist()
    }

    @Test
    fun `without an app that opens the link the sheet shows the policy's address`() {
        // Robolectric then refuses an intent that no installed activity resolves, as a device without a browser does.
        shadowOf(composeRule.activity.application).checkActivities(true)
        showSheet()

        clickPrivacyPolicy()

        assertNull(shadowOf(composeRule.activity).nextStartedActivity, "no activity was started")
        composeRule.onNodeWithText(string(R.string.msg_privacy_policy_no_browser, PrivacyPolicy.URL)).assertExists()
    }
}
