//
//  LiveActivityStaleUITests.swift
//  TrailMetricsUITests
//

import XCTest

/// A Live Activity whose app process is gone (owner decision of 2026-11-28): once its stale date passes, it hides
/// the time and the metrics, keeps Stop, and says that tracking stopped. Scenario RestoredPausedSession
/// (docs/epics/ios-ui-tests.md): Resume starts the Live Activity, and the scenario's location fake sends no fix,
/// so only the heartbeat keeps it current; then the app is terminated and the heartbeat stops.
///
/// What the simulator cannot show: that a live app in the background is never marked stale (the scenario's
/// location is a fake, so nothing keeps a backgrounded app running, as real location updates do on a device),
/// and the delay of a real device. Both are the device check of the PR; `TrackingLiveActivityHeartbeatTests`
/// shows the heartbeat's rule. The delay this test measured is printed for the PR.
final class LiveActivityStaleUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func test_afterTheAppIsTerminated_theLiveActivitySaysTrackingStopped_andKeepsStop() {
        let app = XCUIApplication.launched(scenario: "RestoredPausedSession")
        let resumeButton = app.buttons["Resume"]
        XCTAssertTrue(resumeButton.waitForExistence(timeout: 10), "The restored session was not offered: no Resume")
        resumeButton.tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 10), "The session did not resume")

        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let terminatedAt = ContinuousClock.now
        app.terminate()
        openNotificationCenter(springboard)

        // Positive signal: the Live Activity is shown (its Stop), then the stale text.
        XCTAssertTrue(springboard.buttons["Stop"].waitForExistence(timeout: 10), "No Live Activity with a Stop button")
        let stopped = springboard.staticTexts["Tracking stopped"]
        XCTAssertTrue(stopped.waitForExistence(timeout: 10), "The Live Activity did not say that tracking stopped")
        let delay = ContinuousClock.now - terminatedAt
        print("LiveActivityStaleUITests: 'Tracking stopped' shown \(delay) after terminate")
        XCTAssertTrue(springboard.buttons["Stop"].exists, "A stale Live Activity keeps its Stop button")
        XCTAssertFalse(springboard.staticTexts["Distance"].exists, "A stale Live Activity hides its metrics")

        // The Live Activity is not left for the next test.
        springboard.buttons["Stop"].tap()
        XCUIDevice.shared.press(.home)
    }

    @MainActor
    private func openNotificationCenter(_ springboard: XCUIApplication) {
        let top = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.005))
        let bottom = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.7))
        top.press(forDuration: 0.1, thenDragTo: bottom)
    }
}
