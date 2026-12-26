//
//  RouteUiError+Message.swift
//  Tracking
//

import Foundation
import SharedKit

extension RouteUiError {
    var message: String {
        switch onEnum(of: self) {
        case .general:
            return String(localized: "general_error_message", bundle: .module)
        case .locationUnavailable:
            return String(localized: "Unable to determine your current location.", bundle: .module)
        case .missingLocationPermission:
            return String(localized: "Location permission is required to track this activity.", bundle: .module)
        case .noConnection:
            return String(localized: "no_connection_message", bundle: .module)
        }
    }

    /// Why recording could not start (design/tracking/index.html, tracking.not-started).
    var startFailureMessage: String {
        guard case .missingLocationPermission = onEnum(of: self) else { return message }
        return String(localized: "Location permission is off.", bundle: .module)
    }
}
