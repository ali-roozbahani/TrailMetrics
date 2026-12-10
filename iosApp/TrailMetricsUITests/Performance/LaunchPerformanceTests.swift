//
//  LaunchPerformanceTests.swift
//  TrailMetricsUITests
//

import XCTest

// Measures the app's cold start for docs/performance/ (metric `cold_start_first_frame_ms`): XCTest's launch
// metric, from the launch to the app's first frame, and the app's own startup intervals (`StartupSignposts`); and,
// in a test of its own, the first map frame (`first_map_frame_ms`, docs/performance/ios-first-map-frame.md).
// Its extension in `LaunchPerformanceTests+TrackingSession.swift` holds the UI part of the two-hour tracking measurement
// (docs/performance/ios-tracking-2h.md).
// Like `LaunchUITests` it launches the real app with no scenario, with the no-scenario flag (which only the
// Debug-UITest build reads: there it removes a scenario choice a test left behind). It asserts no timing and has
// no Xcode baseline, so a slow run never fails it: the numbers are read from the result bundle and recorded by hand
// (docs/performance/ says how). It runs on request only: scripts/ios-ui-tests.sh, which the gate and the
// full run on main use, skips it (tm-testing D5). Without an iteration count it uses XCTest's default; a
// measurement for the doc sets more through the runner's environment: `TEST_RUNNER_TM_LAUNCH_ITERATIONS=<n>`
// in the environment of xcodebuild (docs/performance/ios-cold-start.md has the command).
final class LaunchPerformanceTests: XCTestCase {

    // Must match `StartupSignposts` in the app target.
    private static let subsystem = "dev.roozbahani.TrailMetrics"
    private static let category = "Startup"
    private static let intervals = ["CrashReportingStart", "KoinStart", "MapsConfigure", "FirstScreenAppear"]

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func test_coldLaunch_measuresFirstFrameAndStartupIntervals() {
        let signpostMetrics: [XCTMetric] = Self.intervals.map {
            XCTOSSignpostMetric(subsystem: Self.subsystem, category: Self.category, name: $0)
        }
        guard let options = Self.measureOptions() else { return }

        measure(metrics: [XCTApplicationLaunchMetric()] + signpostMetrics, options: options) {
            let app = XCUIApplication()
            app.launchArguments += XCUIApplication.localeArguments() + XCUIApplication.noScenarioArguments
            app.launchArguments += XCUIApplication.disclosureAcceptedArguments
            app.launch()
        }
    }

    /// `first_map_frame_ms`: the app's `FirstMapFrame` interval, from `TrailMetricsApp.init` to the Route map's first
    /// tile rendering (`FirstMapFrameSignpost`). Each launch waits until the map carries its loaded identifier and
    /// fails when it never does: a build whose map never loads (no Maps key, no network) gives no number rather than a
    /// wrong one. Same launch arguments and iteration count as the launch measurement above; run it alone with
    /// `-only-testing:TrailMetricsUITests/LaunchPerformanceTests/test_coldLaunch_measuresFirstMapFrame`.
    @MainActor
    func test_coldLaunch_measuresFirstMapFrame() {
        let metric = XCTOSSignpostMetric(subsystem: Self.subsystem, category: Self.category, name: "FirstMapFrame")
        guard let options = Self.measureOptions() else { return }

        measure(metrics: [metric], options: options) {
            let app = XCUIApplication()
            app.launchArguments += XCUIApplication.localeArguments() + XCUIApplication.noScenarioArguments
            app.launchArguments += XCUIApplication.disclosureAcceptedArguments
            app.launch()
            let loadedMap = app.descendants(matching: .any)["route.map.loaded"]
            XCTAssertTrue(
                loadedMap.waitForExistence(timeout: Self.mapLoadTimeout),
                "The Route map did not render its tiles within \(Self.mapLoadTimeout) s"
            )
        }
    }

    private static let mapLoadTimeout: TimeInterval = 30

    /// The iteration count of `TM_LAUNCH_ITERATIONS`. Absent: XCTest's default. Present but not a positive number: a
    /// failure (nil), so a measurement for the doc is never taken with another count than the one asked for.
    private static func measureOptions() -> XCTMeasureOptions? {
        let options = XCTMeasureOptions()
        if let value = ProcessInfo.processInfo.environment["TM_LAUNCH_ITERATIONS"] {
            guard let iterations = Int(value), iterations > 0 else {
                XCTFail("TM_LAUNCH_ITERATIONS must be a positive number, got '\(value)'")
                return nil
            }
            options.iterationCount = iterations
        }
        return options
    }
}
