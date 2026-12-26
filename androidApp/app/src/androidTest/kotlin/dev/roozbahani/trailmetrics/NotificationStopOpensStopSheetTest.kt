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
import java.util.regex.Pattern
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
 *
 * Another app's notification can rank above the service's one and be shown expanded (a Google Play Protect
 * notification on a freshly wiped emulator, `CI_FLAKES.md` `android-ui-notification-stop-action-hidden`), which
 * collapses the service's notification and hides its Stop. So the test expands its own notification (found by its
 * body text) when its Stop is not shown; it never touches another notification.
 */
@RunWith(AndroidJUnit4::class)
class NotificationStopOpensStopSheetTest {

    @get:Rule
    val session = LiveSessionRule()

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
        session.device.openNotification()
        assertNotNull(
            session.device.wait(Until.findObject(OWN_BODY), LiveSessionRule.WAIT_MS),
            "the service's notification never appeared"
        )
        session.clickInShade(OWN_BODY, "the notification body could not be tapped")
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
        val device = session.device
        device.openNotification()
        assertNotNull(
            device.wait(Until.findObject(OWN_BODY), LiveSessionRule.WAIT_MS),
            "the service's notification never appeared",
        )
        // Matched case-insensitively: a notification action label can render in capitals. Only the shade's own: the
        // Tracking screen behind it has a Stop button too.
        val stop = By.pkg(SYSTEM_UI).text(Pattern.compile("Stop", Pattern.CASE_INSENSITIVE))
        // Collapsed under another app's expanded notification, the service's own one is expanded; its button says
        // "Expand" only while collapsed, so an expanded notification is never collapsed again, and a tap lost to a
        // re-post of the notification is followed by another.
        session.eventually({ "the notification's Stop action never appeared. ${shade()}" }) {
            device.hasObject(stop) || expandOwnNotificationIfCollapsed()
        }

        session.clickInShade(stop, "the notification's Stop action could not be tapped")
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

    /**
     * Taps the expand button of the service's own notification while it is collapsed (its content description is
     * "Expand"): the button inside the shade row (`expandableNotificationRow`) that holds the notification's body text,
     * and only inside that row, so another app's notification is never touched. Always false, so the caller polls again
     * and looks for Stop; a node replaced by a re-post of the notification is stale, which is "not yet" as well.
     */
    private fun expandOwnNotificationIfCollapsed(): Boolean {
        try {
            var node: UiObject2? = session.device.findObject(OWN_BODY)
            repeat(MAX_ROW_DEPTH) {
                val row = node ?: return false
                if (row.resourceName == NOTIFICATION_ROW) {
                    val expand = row.findObject(EXPAND_BUTTON) ?: return false
                    if (expand.contentDescription == COLLAPSED) expand.click()
                    return false
                }
                node = row.parent
            }
        } catch (_: StaleObjectException) {
            return false
        }
        return false
    }

    /** The titles and texts the notification shade shows, for a failure message. */
    private fun shade(): String {
        val texts = session.device.findObjects(By.res("android", "title"))
            .plus(session.device.findObjects(By.res("android", "text")))
            .mapNotNull { node ->
                try {
                    node.text
                } catch (_: StaleObjectException) {
                    null
                }
            }
        val expandButtons = session.device.findObjects(EXPAND_BUTTON).size
        return "The shade shows $texts with $expandButtons expand buttons. ${session.screenState()}"
    }

    private companion object {
        val OWN_BODY: BySelector = By.textContains("Tracking ·")
        val EXPAND_BUTTON: BySelector = By.res("android", "expand_button")
        const val ROUTE_TAB = "Route"
        const val HISTORY_TAB = "History"
        const val SYSTEM_UI = "com.android.systemui"
        const val NOTIFICATION_ROW = "$SYSTEM_UI:id/expandableNotificationRow"

        /** The expand button's content description while its notification is collapsed (English, as on the AVD). */
        const val COLLAPSED = "Expand"

        /** How far up from the body text the notification's row can be (7 levels on the API 37 image). */
        const val MAX_ROW_DEPTH = 10
    }
}
