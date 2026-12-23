package dev.roozbahani.trailmetrics.feature.route

import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.route.RepeatPosition
import dev.roozbahani.trailmetrics.domain.route.repeatedLineToTrack

/**
 * What Start opens Tracking with; null when this state no longer allows the start that was tapped.
 * [isStartWithoutRoute] is what the tap asked for: a Reset while the profile is read never turns a start with a route
 * into one without.
 */
internal fun RouteState.trackingStart(isStartWithoutRoute: Boolean): RouteEvent.NavigateToTracking? {
    val start = trackingStartPoint() ?: return null
    val activityType = selectedActivityType ?: return null
    val plannedRoutePoints = lineToTrack(start, isStartWithoutRoute) ?: return null
    return RouteEvent.NavigateToTracking(start, plannedRoutePoints, activityType)
}

/** For a repeated route the user's location near its line, because Tracking records from the start point. */
private fun RouteState.trackingStartPoint(): Coordinates? {
    val position = repeatPosition
    return when {
        !isRepeatedRoute -> startPoint
        position is RepeatPosition.Near -> position.location
        else -> null
    }
}

private fun RouteState.lineToTrack(start: Coordinates, isStartWithoutRoute: Boolean): List<Coordinates>? = when {
    isStartWithoutRoute -> emptyList<Coordinates>().takeIf { isStartWithoutRouteEnabled }
    isRepeatedRoute -> repeatedLineToTrack(generatedRoutePath, start)
    else -> generatedRoutePath.takeIf { it.isNotEmpty() }
}
