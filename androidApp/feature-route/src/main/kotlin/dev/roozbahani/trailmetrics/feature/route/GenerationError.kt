package dev.roozbahani.trailmetrics.feature.route

import dev.roozbahani.trailmetrics.core.error.RouteUiError
import dev.roozbahani.trailmetrics.core.error.toUiError
import dev.roozbahani.trailmetrics.domain.model.RouteError

/**
 * Why the last directions call failed, as the panel's error banner says it
 * (`design/route/spec.md#route.error-offline`). Route uses texts of its own for the banner, not the shared
 * [RouteUiError] messages that other screens show (D2).
 */
sealed interface GenerationError {
    /** "No connection. Your points are kept." */
    data object NoConnection : GenerationError

    /** The directions call found no route for the points: "No <type> route found here." */
    data object NoRoute : GenerationError

    /**
     * A failure the directions call does not report itself (the location), shown with the shared text until the spec's
     * own banner exists for it (A8: "Location permission is off." with Settings).
     */
    data class Shared(val error: RouteUiError) : GenerationError
}

/** The banner's error for a failed generation of the route. */
internal fun RouteError.toGenerationError(): GenerationError = when (this) {
    is RouteError.NoConnection -> GenerationError.NoConnection
    is RouteError.DirectionsApiError,
    is RouteError.InsufficientWaypoints -> GenerationError.NoRoute
    is RouteError.LocationUnavailable,
    is RouteError.MissingLocationPermission -> GenerationError.Shared(toUiError())
}
