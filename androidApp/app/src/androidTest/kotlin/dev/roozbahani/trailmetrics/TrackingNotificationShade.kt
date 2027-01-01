package dev.roozbahani.trailmetrics

import androidx.test.uiautomator.By
import androidx.test.uiautomator.BySelector
import androidx.test.uiautomator.StaleObjectException
import androidx.test.uiautomator.UiObject2
import androidx.test.uiautomator.Until
import java.util.regex.Pattern
import kotlin.test.assertNotNull

/**
 * The service's own notification in the real shade.
 *
 * Another app's notification can rank above it and be shown expanded (a Google Play Protect notification on a freshly
 * wiped emulator, `CI_FLAKES.md` `android-ui-notification-stop-action-hidden`), which collapses the service's
 * notification and hides its buttons. So its own one is expanded when a button is not shown; no other notification is
 * ever touched.
 */
class TrackingNotificationShade(private val session: LiveSessionRule) {

    private val device = session.device

    fun open() {
        device.openNotification()
        assertNotNull(
            device.wait(Until.findObject(BODY), LiveSessionRule.WAIT_MS),
            "the service's notification never appeared. ${contents()}"
        )
    }

    fun tapBody() = session.clickInShade(BODY, "the notification body could not be tapped")

    /** Taps the button with this [label], with the shade open. */
    fun tapButton(label: String) {
        // Only the shade's own: the Tracking screen behind it has buttons of the same names.
        val button = By.pkg(SYSTEM_UI).text(label)
        // The expand button says "Expand" only while collapsed, so an expanded notification is never collapsed again,
        // and a tap lost to a re-post of the notification is followed by another.
        session.eventually({ "the notification's $label never appeared. ${contents()}" }) {
            device.hasObject(button) || expandIfCollapsed()
        }
        session.clickInShade(button, "the notification's $label could not be tapped")
    }

    /**
     * Taps the expand button of the service's own notification while it is collapsed (its content description is
     * "Expand"): the button inside the shade row (`expandableNotificationRow`) that holds the notification's body,
     * and only inside that row, so another app's notification is never touched. Always false, so the caller polls again
     * and looks for its button; a node replaced by a re-post of the notification is stale, which is "not yet" as well.
     */
    private fun expandIfCollapsed(): Boolean {
        try {
            var node: UiObject2? = device.findObject(BODY)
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

    /** The texts the notification shade shows, for a failure message. */
    private fun contents(): String {
        val texts = device.findObjects(By.pkg(SYSTEM_UI).text(Pattern.compile(".+")))
            .mapNotNull { node ->
                try {
                    node.text
                } catch (_: StaleObjectException) {
                    null
                }
            }
        val expandButtons = device.findObjects(EXPAND_BUTTON).size
        return "The shade shows $texts with $expandButtons expand buttons. ${session.screenState()}"
    }

    private companion object {
        const val SYSTEM_UI = "com.android.systemui"

        /**
         * The collapsed form's line ("12 m · 00:05 · 3.1 km/h") or, expanded, the label of the first metric. Not the
         * header above it, where a tap can expand or collapse the notification instead of opening the app.
         */
        val BODY: BySelector = By.pkg(SYSTEM_UI).text(Pattern.compile("Distance|.+ · [0-9:]+ · .+"))
        val EXPAND_BUTTON: BySelector = By.res("android", "expand_button")
        const val NOTIFICATION_ROW = "$SYSTEM_UI:id/expandableNotificationRow"

        /** The expand button's content description while its notification is collapsed (English, as on the AVD). */
        const val COLLAPSED = "Expand"

        /** How far up from the body the notification's row can be; more than any image is known to need. */
        const val MAX_ROW_DEPTH = 20
    }
}
