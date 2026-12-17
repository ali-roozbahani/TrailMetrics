//
//  LaunchPerformanceTests+TrackingSession.swift
//  TrailMetricsUITests
//

import XCTest

// The UI part of the two-hour tracking measurement (`tracking_2h_memory_mb`, `tracking_2h_cpu_pct`,
// docs/performance/ios-tracking-2h.md). It is in `LaunchPerformanceTests` because that class runs on request only
// (scripts/ios-ui-tests.sh skips it, and this test must never run in the gate). It starts a session as a user does
// (the activity type Running, three long presses on the Route map, Generate, Start Tracking, the weight when asked,
// Start), prints a marker line, and keeps the app in the foreground for the duration. The host script
// scripts/perf/ios-tracking-2h.sh feeds the location and samples the app's process meanwhile; this test measures
// nothing itself. The duration comes from the
// runner's environment (`TEST_RUNNER_TM_TRACKING_MINUTES`, which that script sets); without it the test fails.
extension LaunchPerformanceTests {

    /// The host script waits for this line in the xcodebuild log before it feeds and samples.
    private static let trackingStartedMarker = "TM_TRACKING_SESSION_STARTED"

    /// Normalized points of the three presses inside the map area, away from the start marker at the centre and
    /// from the controls at the edges (the area of `XCUIApplication+RouteMap.swift`).
    private static let trackingWaypointPoints = [
        CGVector(dx: 0.25, dy: 0.42),
        CGVector(dx: 0.75, dy: 0.42),
        CGVector(dx: 0.5, dy: 0.6)
    ]

    @MainActor
    func test_trackingSession_staysRecordingForTheDuration() {
        let value = ProcessInfo.processInfo.environment["TM_TRACKING_MINUTES"]
        guard let minutes = value.flatMap(Int.init), minutes > 0 else {
            XCTFail("TM_TRACKING_MINUTES must be a positive number, got '\(value ?? "nothing")'")
            return
        }

        let app = XCUIApplication()
        app.launchArguments += XCUIApplication.localeArguments() + XCUIApplication.noScenarioArguments
        app.launchArguments += XCUIApplication.disclosureAcceptedArguments
        app.launch()
        Self.allowSystemAlert(named: "Allow While Using App")

        let map = app.descendants(matching: .any)["route.map.loaded"]
        XCTAssertTrue(map.waitForExistence(timeout: 60), "The Route map did not render its tiles")
        app.chooseRouteActivityType()
        for point in Self.trackingWaypointPoints {
            // A shorter press does not register (`RouteMapLongPressUITests`).
            map.coordinate(withNormalizedOffset: point).press(forDuration: 1.0)
        }
        let generate = app.buttons["route.generateButton"]
        XCTAssertTrue(Self.waitUntilEnabled(generate, timeout: 20), "Generate not enabled after three presses")
        generate.tap()

        let startTracking = app.buttons["Start Tracking"]
        XCTAssertTrue(startTracking.waitForExistence(timeout: 60), "Start Tracking not shown after Generate")
        startTracking.tap()
        // A new install has no weight: the profile sheet asks for it before the session starts.
        let weight = app.textFields["Weight (kg)"]
        if weight.waitForExistence(timeout: 10) {
            weight.tap()
            weight.typeText("70")
            app.buttons["Save"].tap()
            if startTracking.waitForExistence(timeout: 10) { startTracking.tap() }
        }

        let start = app.buttons["Start"]
        XCTAssertTrue(start.waitForExistence(timeout: 30), "The Tracking screen's Start not shown")
        start.tap()
        Self.allowSystemAlert(named: "Allow")
        let pause = app.buttons["Pause"]
        XCTAssertTrue(pause.waitForExistence(timeout: 30), "The session did not start (no Pause)")
        print(Self.trackingStartedMarker)

        // The duration plus one minute, so the app stays up through the host's last sample. The wait reads only the
        // app's state: a query of its elements would make the app build its accessibility tree, which counts in its
        // CPU. Leaving the foreground ends the wait at once and fails.
        let leftForeground = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in app.state != .runningForeground }, object: nil
        )
        let result = XCTWaiter().wait(for: [leftForeground], timeout: TimeInterval((minutes + 1) * 60))
        XCTAssertEqual(result, .timedOut, "The app left the foreground or ended during the session")
        XCTAssertTrue(pause.exists, "The session is no longer recording at the end")
    }

    /// Taps the system alert's button when the system asks; nothing when it does not (answered before).
    @MainActor
    private static func allowSystemAlert(named button: String) {
        let allow = Springboard().app.alerts.buttons[button]
        if allow.waitForExistence(timeout: 10) { allow.tap() }
    }

    @MainActor
    private static func waitUntilEnabled(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let isEnabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: element)
        return XCTWaiter().wait(for: [isEnabled], timeout: timeout) == .completed
    }
}
