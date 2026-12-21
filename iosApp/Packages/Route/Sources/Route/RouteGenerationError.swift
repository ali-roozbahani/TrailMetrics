//
//  RouteGenerationError.swift
//  Route
//

import SharedKit

/// Why the last route generation failed, shown in the panel's banner with Reset and Try again
/// (design/route/spec.md#route.error-offline). Route words it itself, not with the shared `RouteUiError` messages (D2).
public enum RouteGenerationError: Equatable {
    /// "No connection. Your points are kept."
    case noConnection
    /// "No cycling route found here."
    case noCyclingRoute
    /// "No walking route found here.", for a run or a walk.
    case noWalkingRoute
    /// Any other failure of the directions call.
    case other

    /// `nil` is an error that did not come from Kotlin as a `RouteError`: shown as any other failure.
    init(_ routeError: RouteError?) {
        guard let routeError else {
            self = .other
            return
        }
        switch onEnum(of: routeError) {
        case .noConnection:
            self = .noConnection
        case .noRouteFound(let noRoute):
            switch noRoute.travelMode {
            case .bicycling: self = .noCyclingRoute
            case .walking: self = .noWalkingRoute
            }
        case .directionsApiError, .insufficientWaypoints, .locationUnavailable, .missingLocationPermission:
            self = .other
        }
    }
}
