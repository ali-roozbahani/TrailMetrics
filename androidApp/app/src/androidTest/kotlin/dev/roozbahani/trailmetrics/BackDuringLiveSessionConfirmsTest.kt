package dev.roozbahani.trailmetrics

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.Until
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import kotlin.test.assertIs
import kotlin.test.assertNotNull
import kotlin.test.assertTrue
import dev.roozbahani.trailmetrics.feature.tracking.R as TrackingR

/**
 * With `android:enableOnBackInvokedCallback="true"` (predictive back), the system sends back to the app's
 * `OnBackInvokedCallback` instead of calling `onBackPressed`; the Tracking screen's `BackHandler` must still ask, with
 * the stop sheet, before a live session is left, and back on the sheet, which has a window of its own, must close it.
 * Not provable on the JVM: Robolectric's manifest parser does not read the attribute, and only a real device sends a
 * system back through `OnBackInvokedCallback`. (Names are camelCase: backtick names do not dex at minSdk 26.)
 */
@RunWith(AndroidJUnit4::class)
class BackDuringLiveSessionConfirmsTest {

    @get:Rule
    val session = LiveSessionRule()

    private val context = InstrumentationRegistry.getInstrumentation().targetContext

    @Test
    fun systemBackOnTheTrackingScreenOfALiveSessionAsksBeforeLeavingIt() {
        val device = session.device
        openTrackingScreenFromTheNotification()

        device.pressBack()

        val sheetTitle = By.pkg(session.packageName).text(context.getString(TrackingR.string.title_stop_sheet))
        assertNotNull(
            device.wait(Until.findObject(sheetTitle), LiveSessionRule.WAIT_MS),
            "system back on the Tracking screen of a live session did not ask before leaving it. " +
                session.screenState()
        )
        assertIs<TrackingState.Paused>(session.manager.currentState.value, "the session is not paused under the sheet")

        device.pressBack()

        assertNotNull(
            device.wait(Until.findObject(By.pkg(session.packageName).text(pauseLabel())), LiveSessionRule.WAIT_MS),
            "system back on the stop sheet did not go back to the recording Tracking screen. ${session.screenState()}"
        )
        assertIs<TrackingState.Tracking>(session.manager.currentState.value, "the session did not go on recording")
        assertTrue(device.wait(Until.gone(sheetTitle), LiveSessionRule.WAIT_MS), "the stop sheet is still shown")
    }

    private fun pauseLabel() = context.getString(TrackingR.string.btn_tracking_pause)

    private fun openTrackingScreenFromTheNotification() {
        val device = session.device
        device.openNotification()
        val body = By.textContains("Tracking ·")
        assertNotNull(
            device.wait(Until.findObject(body), LiveSessionRule.WAIT_MS),
            "the service's notification never appeared"
        )
        session.clickInShade(body, "the notification body could not be tapped")
        assertNotNull(
            device.wait(Until.findObject(By.pkg(session.packageName).text(pauseLabel())), LiveSessionRule.WAIT_MS),
            "the Tracking screen (its Pause button) is not shown after tapping the notification body"
        )
    }
}
