//
//  ActivityType+Display.swift
//  History
//

import Foundation
import SharedKit

extension ActivityType {
    /// The SF Symbols of design/route/spec.md, "Platform notes".
    var iconName: String {
        switch self {
        case .running: return "figure.run"
        case .cycling: return "bicycle"
        case .walking: return "figure.walk"
        }
    }

    var displayName: String {
        switch self {
        case .running: return String(localized: "Running", bundle: .module)
        case .cycling: return String(localized: "Cycling", bundle: .module)
        case .walking: return String(localized: "Walking", bundle: .module)
        }
    }
}
