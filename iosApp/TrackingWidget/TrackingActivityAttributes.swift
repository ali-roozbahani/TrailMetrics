//
//  TrackingActivityAttributes.swift
//  TrackingWidgetExtension
//
//  Extension-side twin. The canonical copy lives at
//  iosApp/Packages/Tracking/Sources/Tracking/TrackingActivityAttributes.swift,
//  used by TrackingViewModel. This target can't depend on that SPM package
//  (it pulls in SharedKit/the Kotlin runtime, which this process should not
//  load), and SPM packages have no visibility into loose files owned by the
//  host Xcode project — so the usual "one shared file, dual target
//  membership" pattern for ActivityAttributes can't cross an SPM package
//  boundary here. Keep both copies byte-identical when editing either.
//

import ActivityKit
import Foundation

public struct TrackingActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        public var distanceMeters: Double
        public var currentSpeedMetersPerSecond: Double?
        /// The elapsed time is drawn by the system from this date, with no update needed: the date the
        /// timer would have started at had it never been paused (now minus the elapsed time).
        public var timerStart: Date
        /// Set while the session is paused: the timer shows the time as of this date and does not advance.
        public var pausedAt: Date?

        public init(
            distanceMeters: Double,
            currentSpeedMetersPerSecond: Double?,
            timerStart: Date,
            pausedAt: Date?
        ) {
            self.distanceMeters = distanceMeters
            self.currentSpeedMetersPerSecond = currentSpeedMetersPerSecond
            self.timerStart = timerStart
            self.pausedAt = pausedAt
        }
    }

    public var activityType: String

    public init(activityType: String) {
        self.activityType = activityType
    }
}

/// What the Live Activity shows of a state's numbers, as text. The widget draws these, and the app's controller
/// compares them to decide whether an update has anything new to show; one definition keeps the two the same.
/// Plain-Swift equivalents of domain/src/commonMain/.../util/MetricsFormatter.kt, kept visually consistent with
/// MetricsDisplay.swift (same units, thresholds and decimal places). Not shared with that Kotlin file: the widget
/// must not link SharedKit, and `String(format:)` is plain Swift.
public extension TrackingActivityAttributes.ContentState {
    var shownDistance: String {
        if distanceMeters >= 1000 {
            return String(format: "%.2f km", distanceMeters / 1000)
        }
        return "\(Int(distanceMeters)) m"
    }

    var shownSpeed: String {
        guard let currentSpeedMetersPerSecond else { return "-- km/h" }
        return String(format: "%.1f km/h", currentSpeedMetersPerSecond * 3.6)
    }
}

public enum TrackingLiveActivityConstants {
    public static let urlScheme = "trailmetrics"
    public static let trackingHost = "tracking"
    public static let appGroupIdentifier = "group.dev.roozbahani.TrailMetrics"

    public static var deepLinkURL: URL {
        guard let url = URL(string: "\(urlScheme)://\(trackingHost)") else {
            preconditionFailure("Static tracking deep link URL must always be valid")
        }
        return url
    }
}
