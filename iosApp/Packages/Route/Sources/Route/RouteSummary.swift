//
//  RouteSummary.swift
//  Route
//

import DesignSystem
import Foundation
import SharedKit

/// What the routed panel shows of a generated route (design/route/spec.md#route.routed): its distance and the estimated
/// time of the chosen type, with that time's label.
public struct RouteSummary: Equatable {
    public let distanceMeters: Double
    /// Of the shared rule (`estimatedMinutes`, epic route-redesign D1): at least 1.
    public let estimatedMinutes: Int
    public let activityType: ActivityType

    /// The distance in the locale's unit ("4.20 km", "2.61 mi").
    public func distanceText(locale: Locale) -> String {
        MetricsFormat(locale: locale).distance(meters: distanceMeters)
    }

    /// "≈ 25 min", "≈ 1 h 10 min", "≈ 2 h".
    public func estimatedTimeText(locale: Locale) -> String {
        EstimatedTimeFormat.text(minutes: estimatedMinutes, locale: locale)
    }

    /// "Estimated time · running".
    public func estimatedTimeLabel(locale: Locale) -> String {
        switch activityType {
        case .running: String(localized: "route_estimated_time_label_running", bundle: .module, locale: locale)
        case .cycling: String(localized: "route_estimated_time_label_cycling", bundle: .module, locale: locale)
        case .walking: String(localized: "route_estimated_time_label_walking", bundle: .module, locale: locale)
        }
    }
}

/// The text of an estimated time (epic route-redesign D1, the owner's answer to Q2): under an hour "≈ 25 min", from an
/// hour "≈ 1 h 10 min", a whole number of hours "≈ 2 h". Below the rule's minimum of 1 minute it shows 1 minute.
enum EstimatedTimeFormat {
    private static let minutesPerHour = 60

    static func text(minutes: Int, locale: Locale) -> String {
        let shown = max(minutes, 1)
        let hours = shown / minutesPerHour
        let remainder = shown % minutesPerHour
        if hours == 0 {
            return String(localized: "route_estimated_time_minutes \(shown)", bundle: .module, locale: locale)
        }
        if remainder == 0 {
            return String(localized: "route_estimated_time_hours \(hours)", bundle: .module, locale: locale)
        }
        return String(
            localized: "route_estimated_time_hours_minutes \(hours) \(remainder)",
            bundle: .module,
            locale: locale
        )
    }
}
