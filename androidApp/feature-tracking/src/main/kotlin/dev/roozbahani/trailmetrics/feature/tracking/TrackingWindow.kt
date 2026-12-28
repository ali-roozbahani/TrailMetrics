package dev.roozbahani.trailmetrics.feature.tracking

import android.content.res.Configuration
import android.view.Window
import androidx.activity.compose.LocalActivity
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.DialogWindowProvider
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat

/**
 * In landscape Tracking has no status bar, so its top margin is measured from the screen's edge as on iOS. The system
 * shows the bars that the window in front asks for: every sheet and dialog of Tracking calls this in its own content,
 * else the bar would come back over it.
 */
@Composable
internal fun HideStatusBarInLandscape() {
    val view = LocalView.current
    val dialogWindow = (view.parent as? DialogWindowProvider)?.window
    val window: Window = dialogWindow ?: LocalActivity.current?.window ?: return
    val isLandscape = LocalConfiguration.current.orientation == Configuration.ORIENTATION_LANDSCAPE

    DisposableEffect(window, isLandscape) {
        val controller = WindowCompat.getInsetsController(window, view)
        if (isLandscape) {
            controller.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            controller.hide(WindowInsetsCompat.Type.statusBars())
        }
        onDispose {
            // A dialog's window goes with it; the Activity's stays for the next screen.
            if (isLandscape && dialogWindow == null) controller.show(WindowInsetsCompat.Type.statusBars())
        }
    }
}

/**
 * In landscape a dialog of Tracking is as wide as Material allows (560 dp) instead of the system's 320 dp: a phone is low
 * then, and large text needs the width to be seen without scrolling.
 */
@Composable
internal fun trackingDialogProperties(): DialogProperties {
    val isLandscape = LocalConfiguration.current.orientation == Configuration.ORIENTATION_LANDSCAPE
    return DialogProperties(usePlatformDefaultWidth = !isLandscape)
}
