package dev.roozbahani.trailmetrics.navigation

import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.navigation.NavController
import androidx.navigation.NavDestination.Companion.hasRoute
import dev.roozbahani.trailmetrics.core.map.MapKeeper
import dev.roozbahani.trailmetrics.core.navigation.AppRoute

/** Route keeps its map while a screen without a map is shown; Tracking and an activity's details show their own. */
@Composable
internal fun OneMapAtATimeEffect(navController: NavController, routeMap: MapKeeper) {
    DisposableEffect(navController, routeMap) {
        val listener = NavController.OnDestinationChangedListener { _, destination, _ ->
            if (destination.hasRoute<AppRoute.Tracking>() || destination.hasRoute<AppRoute.ActivityDetails>()) {
                routeMap.release()
            }
        }
        navController.addOnDestinationChangedListener(listener)
        onDispose { navController.removeOnDestinationChangedListener(listener) }
    }
}
