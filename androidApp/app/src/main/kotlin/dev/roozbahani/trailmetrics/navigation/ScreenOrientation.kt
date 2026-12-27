package dev.roozbahani.trailmetrics.navigation

import android.content.pm.ActivityInfo
import androidx.activity.compose.LocalActivity
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.navigation.NavController
import androidx.navigation.NavDestination
import androidx.navigation.NavDestination.Companion.hasRoute
import dev.roozbahani.trailmetrics.core.navigation.AppRoute

/**
 * Only Tracking turns with the phone (the owner's decision, as on iOS); the manifest starts the app in portrait. Call
 * it after the NavHost.
 *
 * A listener and not the current back stack entry as state: it is told of a new destination before that is laid out,
 * and of nothing while a recreated Activity has no back stack yet, where a lock would turn Tracking there and back.
 */
@Composable
internal fun ScreenOrientationEffect(navController: NavController) {
    val activity = LocalActivity.current ?: return
    DisposableEffect(navController, activity) {
        val listener = NavController.OnDestinationChangedListener { _, destination, _ ->
            activity.requestedOrientation = destination.orientation
        }
        navController.addOnDestinationChangedListener(listener)
        onDispose { navController.removeOnDestinationChangedListener(listener) }
    }
}

/** `USER` and not a sensor value, so the user's rotation lock is respected. */
private val NavDestination.orientation: Int
    get() = if (hasRoute<AppRoute.Tracking>()) {
        ActivityInfo.SCREEN_ORIENTATION_USER
    } else {
        ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
    }
