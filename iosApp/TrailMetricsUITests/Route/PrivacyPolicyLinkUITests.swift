//
//  PrivacyPolicyLinkUITests.swift
//  TrailMetricsUITests
//

import XCTest

// Scenario NoProfile (docs/epics/ios-ui-tests.md): no saved user profile, so Start Tracking opens the profile sheet,
// the one place that links the published privacy policy (owner decision of 2026-12-10). Its "Privacy Policy" link
// hands the URL to the system, which opens Safari; the test checks that Safari comes to the front. Which page Safari
// shows is not read: the simulator may be offline, and the URL itself is covered by the Route package's
// `PrivacyPolicyTests`.
final class PrivacyPolicyLinkUITests: XCTestCase {

    private let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDownWithError() throws {
        // Safari stays in front otherwise, over the next test's launch.
        safari.terminate()
    }

    @MainActor
    func test_privacyPolicyLink_inTheProfileSheet_opensSafari() throws {
        let app = launchedRouteScenario("NoProfile")
        try app.addRouteWaypoints(count: 3)
        app.buttons["route.generateButton"].tap()

        let startTracking = app.buttons["Start Tracking"]
        XCTAssertTrue(startTracking.waitForExistence(timeout: 10), "Start Tracking not shown after Generate")
        startTracking.tap()

        XCTAssertTrue(
            app.navigationBars["User Profile"].waitForExistence(timeout: 10),
            "Start Tracking without a saved profile did not open the profile sheet"
        )
        let link = app.buttons["Privacy Policy"]
        XCTAssertTrue(link.waitForExistence(timeout: 10), "The profile sheet has no Privacy Policy link")
        link.tap()

        XCTAssertTrue(
            safari.wait(for: .runningForeground, timeout: 10),
            "The Privacy Policy link did not bring Safari to the front"
        )
    }
}
