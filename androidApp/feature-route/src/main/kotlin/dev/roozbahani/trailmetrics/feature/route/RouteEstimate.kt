package dev.roozbahani.trailmetrics.feature.route

import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.route.estimatedMinutes

/**
 * What the routed panel shows of the route (`design/route/spec.md#route.routed`): its length and the minutes it takes
 * at the [activityType]'s default speed (D1).
 */
internal data class RouteEstimate(val distanceMeters: Double, val minutes: Int, val activityType: ActivityType)

/** The route's [RouteEstimate]; null without a route or without a type, which a generated route always has. */
internal val RouteState.routeEstimate: RouteEstimate?
    get() {
        val route = generatedRoute ?: return null
        val type = selectedActivityType ?: return null
        return RouteEstimate(route.distanceMeters, estimatedMinutes(route.distanceMeters, type), type)
    }
