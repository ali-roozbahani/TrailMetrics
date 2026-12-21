//
//  ActivityType+RoutePanel.swift
//  Route
//
//  The Route panel's texts of an activity type, the hint and the generation error: the type selector's names and
//  icons, the hint, the text while generating and the error banner's text (design/route/spec.md, "States").
//

import SharedKit
import SwiftUI

extension ActivityType {
    /// The type selector's name of the type.
    var displayName: String {
        switch self {
        case .running: return String(localized: "Running", bundle: .module)
        case .cycling: return String(localized: "Cycling", bundle: .module)
        case .walking: return String(localized: "Walking", bundle: .module)
        }
    }

    /// The type selector's SF Symbol of the type.
    var symbolName: String {
        switch self {
        case .running: return "figure.run"
        case .cycling: return "bicycle"
        case .walking: return "figure.walk"
        }
    }

    /// route.generating: "Generating your {type} route…".
    var generatingRouteText: Text {
        switch self {
        case .running: Text("route_generating_running", bundle: .module)
        case .cycling: Text("route_generating_cycling", bundle: .module)
        case .walking: Text("route_generating_walking", bundle: .module)
        }
    }
}

extension ActivityTypeHint {
    var text: Text {
        switch self {
        case .chooseToStart: Text("Choose an activity type to start.", bundle: .module)
        case .chooseFirst: Text("Choose an activity type first.", bundle: .module)
        }
    }
}

extension RouteGenerationError {
    /// route.error-offline's banner.
    var bannerText: Text {
        switch self {
        case .noConnection: Text("route_error_no_connection", bundle: .module)
        case .noCyclingRoute: Text("route_error_no_cycling_route", bundle: .module)
        case .noWalkingRoute: Text("route_error_no_walking_route", bundle: .module)
        case .other: Text("route_error_other", bundle: .module)
        }
    }
}
