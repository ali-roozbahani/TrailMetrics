//
//  FirstMapFrameSignpost.swift
//  Route
//

import os

/// The `os_signpost` interval of `first_map_frame_ms` (docs/performance/ios-first-map-frame.md): from the start of
/// `TrailMetricsApp.init` to the first time the Route map has rendered its tiles, once per process. It is in the
/// app's `Startup` category, which `LaunchPerformanceTests` reads by subsystem, category and name: change them
/// together.
/// A signpost costs next to nothing while no tool records it.
public enum FirstMapFrameSignpost {
    private static let signposter = OSSignposter(subsystem: "dev.roozbahani.TrailMetrics", category: "Startup")
    private static let name: StaticString = "FirstMapFrame"
    private static var interval: OSSignpostIntervalState?
    private static var hasBegun = false

    /// Begins the interval; only the first call of the process counts. Called on the main thread.
    public static func begin() {
        guard !hasBegun else { return }
        hasBegun = true
        interval = signposter.beginInterval(name)
    }

    /// Ends the interval at the Route map's first tile rendering; a later call does nothing. Called on the main thread.
    static func end() {
        guard let interval else { return }
        signposter.endInterval(name, interval)
        self.interval = nil
    }
}
