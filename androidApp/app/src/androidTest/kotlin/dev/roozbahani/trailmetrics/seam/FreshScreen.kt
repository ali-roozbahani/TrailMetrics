package dev.roozbahani.trailmetrics.seam

import android.os.Build
import android.os.SystemClock
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.BySelector
import androidx.test.uiautomator.UiDevice
import androidx.test.uiautomator.UiObject2

/**
 * The object [selector] finds within [timeoutMs], else null. Read from the screen itself at each look: Compose tells
 * UiAutomator of no changed text or label (only a real accessibility service), so `UiDevice.wait` can go on finding, or
 * missing, what an old copy in UiAutomator's cache holds.
 */
fun UiDevice.waitForFresh(selector: BySelector, timeoutMs: Long): UiObject2? {
    val deadline = SystemClock.uptimeMillis() + timeoutMs
    while (true) {
        findFresh(selector)?.let { return it }
        if (SystemClock.uptimeMillis() > deadline) return null
        SystemClock.sleep(POLL_MS)
    }
}

/** Whether [selector] finds nothing any more within [timeoutMs]; as [waitForFresh], not read from the cache. */
fun UiDevice.waitUntilGoneFresh(selector: BySelector, timeoutMs: Long): Boolean {
    val deadline = SystemClock.uptimeMillis() + timeoutMs
    while (findFresh(selector) != null) {
        if (SystemClock.uptimeMillis() > deadline) return false
        SystemClock.sleep(POLL_MS)
    }
    return true
}

/** What [selector] finds on the screen now; as [waitForFresh], not read from the cache. */
fun UiDevice.findFresh(selector: BySelector): UiObject2? {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
        InstrumentationRegistry.getInstrumentation().uiAutomation.clearCache()
    }
    return findObject(selector)
}

private const val POLL_MS = 100L
