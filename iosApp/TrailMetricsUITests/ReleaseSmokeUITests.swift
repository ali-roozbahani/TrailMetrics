//
//  ReleaseSmokeUITests.swift
//  TrailMetricsUITests
//

import XCTest

// The Release-configuration smoke test, the analogue of Android's MinifiedAppSmokeTest (owner decision of
// 2026-12-08). It runs only through `scripts/ios-ui-tests.sh --release-smoke`, which builds the app in Release: the
// release Kotlin framework, whole-module optimization, and no UI-test seam (`UITEST_SEAM` is a Debug-UITest
// condition). The full UI run of main and its release step run it (`scripts/main-ui-run.sh`); the gate and the full
// suite leave it out. It launches the real app on the empty simulator the script erased, accepts nothing but the
// location alert, and walks Route, History and back.
final class ReleaseSmokeUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func test_releaseBuild_launches_andShowsRouteAndHistory() {
        let app = XCUIApplication()
        app.launchArguments += XCUIApplication.localeArguments() + XCUIApplication.disclosureAcceptedArguments
        app.launch()

        let routeTab = app.tabBars.buttons["Route"]
        XCTAssertTrue(routeTab.waitForExistence(timeout: 20), "The Release build did not reach the Route screen")
        Springboard().allowLocationIfAsked()
        // A Release build has no UI-test seam: the probe overlay of a Debug-UITest build is not there.
        XCTAssertFalse(app.buttons["uitest.probe.refresh"].exists, "The Release build contains the UI-test seam")

        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(
            app.staticTexts["No Activities yet"].waitForExistence(timeout: 10),
            "History did not show its empty state"
        )

        routeTab.tap()
        XCTAssertTrue(routeTab.isSelected, "Route did not come back")
    }
}

/// SpringBoard (`Support/Springboard.swift`): the location alert the real app raises after the disclosure.
private extension Springboard {
    /// Allows location while using the app when the system asks (an erased simulator asks once).
    func allowLocationIfAsked() {
        let allow = app.alerts.buttons["Allow While Using App"]
        if allow.waitForExistence(timeout: 10) { allow.tap() }
    }
}
