package dev.roozbahani.trailmetrics.feature.route

import dev.roozbahani.trailmetrics.domain.model.RouteError
import dev.roozbahani.trailmetrics.domain.model.TravelMode

/**
 * Why the last directions call failed, as the panel's error banner says it
 * (`design/route/spec.md#route.error-offline`). Route uses texts of its own for the banner, not the shared
 * `RouteUiError` messages that other screens show (D2).
 */
enum class GenerationError {
    /** "No connection. Your points are kept." */
    NoConnection,

    /** The service has no cycling route through the points: "No cycling route found here." */
    NoCyclingRoute,

    /** The service has no walking route through the points, for a run or a walk: "No walking route found here." */
    NoWalkingRoute,

    /** Any other failure: "The route could not be generated. Your points are kept." (the text of iOS, I7). */
    NotGenerated
}

/** The banner's error for a failed generation of the route. */
internal fun RouteError.toGenerationError(): GenerationError = when (this) {
    is RouteError.NoConnection -> GenerationError.NoConnection
    is RouteError.NoRouteFound -> when (travelMode) {
        TravelMode.Bicycling -> GenerationError.NoCyclingRoute
        TravelMode.Walking -> GenerationError.NoWalkingRoute
    }
    is RouteError.DirectionsApiError,
    is RouteError.InsufficientWaypoints,
    is RouteError.LocationUnavailable,
    is RouteError.MissingLocationPermission -> GenerationError.NotGenerated
}
