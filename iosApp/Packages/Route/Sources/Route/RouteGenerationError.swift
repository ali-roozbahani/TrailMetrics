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
    /// Any other failure of the directions call.
    case other

    init(_ uiError: any RouteUiError) {
        switch onEnum(of: uiError) {
        case .noConnection:
            self = .noConnection
        case .general, .locationUnavailable, .missingLocationPermission:
            self = .other
        }
    }
}
