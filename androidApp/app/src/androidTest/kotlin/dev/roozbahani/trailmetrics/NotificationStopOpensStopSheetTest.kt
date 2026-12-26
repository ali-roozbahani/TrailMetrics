package dev.roozbahani.trailmetrics

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import androidx.test.uiautomator.BySelector
import androidx.test.uiautomator.StaleObjectException
import androidx.test.uiautomator.UiObject2
import androidx.test.uiautomator.Until
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.util.regex.Pattern
import kotlin.test.assertNotNull

/**
 * The notification's own Stop ends the session: the real tap crosses the `PendingIntent` that carries
 * the `StopTrackingAuthorization` secret, the Activity launch and the discard that `MainActivity` requests
 * from `SavedSessionOfferViewModel`.
 *
 * Another app's notification can rank above the service's one and be shown expanded (a Google Play Protect
 * notification on a freshly wiped emulator, `CI_FLAKES.md` `android-ui-notification-stop-action-hidden`), which
 * collapses the service's notification and hides its Stop. So the test expands its own notification (found by its
 * body text) when its Stop is not shown; it never touches another notification.
 */
@RunWith(AndroidJUnit4::class)
class NotificationStopEndsSessionTest {

    @get:Rule
    val session = LiveSessionRule()

    @Test
    fun tappingTheNotificationStopEndsTheSession() {
        val device = session.device
        device.openNotification()
        assertNotNull(
            device.wait(Until.findObject(OWN_BODY), LiveSessionRule.WAIT_MS),
            "the service's notification never appeared",
        )
        // Matched case-insensitively: a notification action label can render in capitals.
        val stop = By.text(Pattern.compile("Stop", Pattern.CASE_INSENSITIVE))
        // Collapsed under another app's expanded notification, the service's own one is expanded; its button says
        // "Expand" only while collapsed, so an expanded notification is never collapsed again, and a tap lost to a
        // re-post of the notification is followed by another.
        session.eventually({ "the notification's Stop action never appeared. ${shade()}" }) {
            device.hasObject(stop) || expandOwnNotificationIfCollapsed()
        }

        session.clickInShade(stop, "the notification's Stop action could not be tapped")

        session.eventually({
            "the session is still ${session.manager.currentState.value::class.simpleName} " +
                "after the notification's Stop"
        }) {
            session.manager.currentState.value == TrackingState.Idle
        }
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
        const val SYSTEM_UI = "com.android.systemui"
        const val NOTIFICATION_ROW = "$SYSTEM_UI:id/expandableNotificationRow"

        /** The expand button's content description while its notification is collapsed (English, as on the AVD). */
        const val COLLAPSED = "Expand"

        /** How far up from the body text the notification's row can be (7 levels on the API 37 image). */
        const val MAX_ROW_DEPTH = 10
    }
}
