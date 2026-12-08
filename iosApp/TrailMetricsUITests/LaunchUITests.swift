//
//  LaunchUITests.swift
//  TrailMetricsUITests
//

import XCTest

// Launches the real app with no fakes: it passes no -uiTestScenario argument, so the app runs the
// normal composition root (doInitKoinIos); the no-scenario flag removes a scenario choice an earlier test may
// have left (`launchedWithoutScenario()`). It passes with or without a Maps key: with an empty
// key the Route tab shows a message instead of the map (RouteMapConfiguration.isMapAvailable),
// and the tab bar is there either way. The test asks for no location, network or map content;
// the tab bar is checked by existence only, so a system location alert on top of it does not make
// the test fail. The real app asks for location at launch, so each test answers the alert and resets the location
// answer before and after (`resetsLocationAnswer(of:)`): an unanswered alert stays up after the app is terminated
// and reset, and the next test met it (the Route tests, `launchedRouteScenario(_:)`).
final class LaunchUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func test_launch_showsRouteAndHistoryTabs() {
        resetsLocationAnswer(of: XCUIApplication())
        let app = XCUIApplication.launchedWithoutScenario()

        let routeTab = app.tabBars.buttons["Route"]
        let historyTab = app.tabBars.buttons["History"]

        XCTAssertTrue(routeTab.waitForExistence(timeout: 10), "Route tab button not found after launch")
        XCTAssertTrue(historyTab.waitForExistence(timeout: 10), "History tab button not found after launch")
        Springboard().answerLocationAlertWithDontAllow()
    }

    /// A scenario choice a test left behind (its tear-down did not run) does not reach a launch without a scenario.
    /// The choice is given here as a launch argument: the app reads its key from UserDefaults, whose argument
    /// domain answers like the app's own (`UITestScenarioArgument`), so one launch stands for "persisted earlier".
    @MainActor
    func test_launchWithoutScenario_runsTheRealApp_evenWithAScenarioChoiceLeftBehind() {
        let app = XCUIApplication()
        resetsLocationAnswer(of: app)
        app.launchArguments += XCUIApplication.localeArguments()
        app.launchArguments += ["-uiTestPersistedScenario", "FailedDelete"] + XCUIApplication.noScenarioArguments
        app.launchArguments += XCUIApplication.disclosureAcceptedArguments
        app.launch()

        XCTAssertTrue(app.tabBars.buttons["Route"].waitForExistence(timeout: 10), "Route tab button not found")
        XCTAssertFalse(
            app.staticTexts["uitest.probe"].exists,
            "The launch ran the scenario left behind, not the real app"
        )
        Springboard().answerLocationAlertWithDontAllow()
    }

    /// Resets the system's location answer for the app now and again in the tear-down.
    @MainActor
    private func resetsLocationAnswer(of app: XCUIApplication) {
        app.resetAuthorizationStatus(for: .location)
        addTeardownBlock { @MainActor in app.resetAuthorizationStatus(for: .location) }
    }
}
