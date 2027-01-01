package dev.roozbahani.trailmetrics

import android.app.NotificationManager
import androidx.annotation.StringRes
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.BySelector
import androidx.test.uiautomator.StaleObjectException
import androidx.test.uiautomator.UiObject2
import androidx.test.uiautomator.Until
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionStore
import kotlinx.coroutines.runBlocking
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.koin.core.context.GlobalContext
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertNotNull
import kotlin.test.assertTrue
import dev.roozbahani.trailmetrics.feature.tracking.R as TrackingR

/**
 * The notification's own Stop pauses the session and shows the Tracking screen with the stop sheet
 * (`design/tracking/spec.md#tracking.stop-sheet`), whatever the app showed before. Not provable on the JVM: it needs
 * the real shade, the `PendingIntent` with the `StopTrackingAuthorization` secret, the Activity the system creates or
 * brings to the front, and the real service, whose notification stays until the sheet's Discard. A Stop on a session
 * that is only stored is `NotificationStopOnStoredSessionTest`, on the JVM.
 */
@RunWith(AndroidJUnit4::class)
class NotificationStopOpensStopSheetTest {

    @get:Rule
    val session = LiveSessionRule()

    private val shade = TrackingNotificationShade(session)

    private val context = InstrumentationRegistry.getInstrumentation().targetContext

    @Test
    fun withNoActivityTheStopOpensTheSheetAndClosingItRecordsOn() {
        tapTheNotificationStop()

        assertStopSheetOverThePausedSession()
        assertServiceNotificationIsShown()
        assertNotNull(
            runBlocking { GlobalContext.get().get<TrackingSessionStore>().load() },
            "the session is not stored any more"
        )

        session.device.pressBack()

        assertShown(text(TrackingR.string.btn_tracking_pause), "the recording Tracking screen after the sheet closed")
        assertIs<TrackingState.Tracking>(session.manager.currentState.value, "closing the sheet did not record on")
    }

    @Test
    fun fromHistoryTheStopOpensTheSheetAndDiscardGoesBackToHistory() {
        startTheSessionBehindTheHistoryTab()

        tapTheNotificationStop()
        assertStopSheetOverThePausedSession()
        assertServiceNotificationIsShown()

        discardFromTheSheet()

        // History, and no second Tracking screen in between.
        session.eventually({ "the History tab is not shown after Discard. ${session.screenState()}" }) {
            isTabSelected(HISTORY_TAB)
        }
        assertSessionAndNotificationAreGone()
    }

    @Test
    fun withTheTrackingScreenOpenTheStopOpensNoSecondOne() {
        shade.open()
        shade.tapBody()
        assertShown(text(TrackingR.string.btn_tracking_pause), "the Tracking screen after tapping the body")

        tapTheNotificationStop()
        assertStopSheetOverThePausedSession()

        discardFromTheSheet()

        // The only Tracking screen left: a second one under it would be shown now.
        session.eventually({ "Route is not shown after Discard. ${session.screenState()}" }) {
            isTabSelected(ROUTE_TAB)
        }
        assertSessionAndNotificationAreGone()
    }

    private fun tapTheNotificationStop() {
        shade.open()
        shade.tapButton("Stop")
    }

    private fun assertStopSheetOverThePausedSession() {
        assertShown(text(TrackingR.string.title_stop_sheet), "the stop sheet after the notification's Stop")
        assertIs<TrackingState.Paused>(session.manager.currentState.value, "the session is not paused under the sheet")
    }

    private fun assertServiceNotificationIsShown() =
        assertEquals(1, ownNotifications(), "the service's notification while the sheet is open")

    private fun assertSessionAndNotificationAreGone() {
        session.eventually({ "the session is still ${session.manager.currentState.value::class.simpleName}" }) {
            session.manager.currentState.value == TrackingState.Idle
        }
        session.eventually({ "the service's notification is still shown after Discard" }) { ownNotifications() == 0 }
    }

    private fun ownNotifications(): Int =
        context.getSystemService(NotificationManager::class.java).activeNotifications.size

    /** The app on its History tab, and a session that was started after it: no Tracking screen on the back stack. */
    private fun startTheSessionBehindTheHistoryTab() {
        // The rule's session is replaced. Not before its service is in the foreground: stopping it earlier is a crash.
        session.eventually({ "the service's notification never appeared" }) { ownNotifications() == 1 }
        runBlocking { session.manager.discard() }
        session.eventually({ "the service's notification is still shown" }) { ownNotifications() == 0 }
        val result = session.device.executeShellCommand("am start -n ${session.packageName}/.MainActivity")
        assertTrue(!result.contains("Error"), "am start failed: $result")
        assertShown(By.pkg(session.packageName).text(HISTORY_TAB), "the bottom bar").click()
        session.eventually({ "the History tab is not shown. ${session.screenState()}" }) { isTabSelected(HISTORY_TAB) }
        session.manager.start(Coordinates(47.0, 8.0), ActivityType.Running)
    }

    private fun discardFromTheSheet() {
        assertShown(text(TrackingR.string.btn_tracking_discard), "the sheet's Discard").click()
        val cancel = assertShown(text(TrackingR.string.dialog_discard_dismiss), "the question before the discard")
        // The sheet under the question has a button of the same name: the one next to Cancel is meant.
        val confirm = generateSequence(cancel.parent) { it.parent }
            .firstNotNullOfOrNull { it.findObject(By.text(context.getString(TrackingR.string.dialog_discard_confirm))) }
        assertNotNull(confirm, "the question has no Discard").click()
    }

    private fun text(@StringRes id: Int): BySelector = By.pkg(session.packageName).text(context.getString(id))

    private fun assertShown(selector: BySelector, what: String): UiObject2 = assertNotNull(
        session.device.wait(Until.findObject(selector), LiveSessionRule.WAIT_MS),
        "not shown: $what. ${session.screenState()}"
    )

    /**
     * The label's own node is not the tab: the selected state is on the node of the item around it. The screen can
     * show the same text as its title, so every node with it is looked at.
     */
    private fun isTabSelected(tab: String): Boolean = try {
        session.device.findObjects(By.pkg(session.packageName).text(tab))
            .any { label -> generateSequence(label) { it.parent }.any { it.isSelected } }
    } catch (_: StaleObjectException) {
        false
    }

    private companion object {
        const val ROUTE_TAB = "Route"
        const val HISTORY_TAB = "History"
    }
}
