//
//  ThemeChoiceUITests.swift
//  TrailMetricsUITests
//

import XCTest

// Scenario ThemeInUserDefaults: its theme repository is the production one (user defaults), cleared at launch. The
// relaunch test is an exception of D5 like `RoutePlanRelaunchUITests`: with the persist flag, a later launch without
// arguments runs StoredTheme, which reads what the first launch left. The tear-down launches ThemeInUserDefaults
// without the flag: that clears the stored theme and the persisted scenario choice. Neither scenario prepares a Room
// store, so the probe's `prepared` stays 0 and is not waited for.
final class ThemeChoiceUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func test_chooseDarkAndSave_thenRelaunch_findsDarkSelected() {
        clearsTheStoredThemeInTheTearDown()
        let scenarioApp = launchedRouteScenario("ThemeInUserDefaults", persistsForLaterLaunches: true)
        openProfileSheet(in: scenarioApp)
        XCTAssertTrue(scenarioApp.buttons["System"].isSelected, "System is not the selected theme at first")
        scenarioApp.buttons["Dark"].tap()
        XCTAssertTrue(scenarioApp.buttons["Dark"].isSelected, "Dark is not selected after the tap")
        scenarioApp.buttons["Save"].tap()
        XCTAssertTrue(profileSheet(in: scenarioApp).waitForNonExistence(timeout: 10), "Save did not close the sheet")
        // The sheet reads the stored theme as it opens, so Dark here shows that the write is done.
        openProfileSheet(in: scenarioApp)
        XCTAssertTrue(scenarioApp.buttons["Dark"].isSelected, "The sheet does not show the saved theme")
        scenarioApp.terminate()

        let app = XCUIApplication()
        app.launchArguments += XCUIApplication.localeArguments() + XCUIApplication.disclosureAcceptedArguments
        app.launch()
        openProfileSheet(in: app)
        XCTAssertTrue(app.buttons["Dark"].isSelected, "The saved theme is not selected after the relaunch")
        XCTAssertFalse(app.buttons["System"].isSelected, "Two themes are selected after the relaunch")
        app.terminate()
    }

    @MainActor
    func test_chooseDarkThenCancelOrSwipeDown_keepsTheSavedTheme() {
        clearsTheStoredThemeInTheTearDown()
        let app = launchedRouteScenario("ThemeInUserDefaults")
        openProfileSheet(in: app)
        app.buttons["Dark"].tap()
        app.buttons["Cancel"].tap()
        XCTAssertTrue(profileSheet(in: app).waitForNonExistence(timeout: 10), "Cancel did not close the sheet")

        openProfileSheet(in: app)
        XCTAssertTrue(app.buttons["System"].isSelected, "Cancel changed the saved theme")
        app.buttons["Dark"].tap()
        profileSheet(in: app).swipeDown(velocity: .fast)
        XCTAssertTrue(profileSheet(in: app).waitForNonExistence(timeout: 10), "The swipe did not close the sheet")

        openProfileSheet(in: app)
        XCTAssertTrue(app.buttons["System"].isSelected, "The swipe down changed the saved theme")
    }

    @MainActor
    private func openProfileSheet(in app: XCUIApplication) {
        let profileButton = app.buttons["User Profile"]
        XCTAssertTrue(profileButton.waitForExistence(timeout: 10), "Route screen not shown")
        profileButton.tap()
        XCTAssertTrue(app.buttons["Dark"].waitForExistence(timeout: 10), "The profile sheet has no Appearance selector")
    }

    @MainActor
    private func profileSheet(in app: XCUIApplication) -> XCUIElement {
        app.navigationBars["User Profile"]
    }

    @MainActor
    private func clearsTheStoredThemeInTheTearDown() {
        addTeardownBlock { @MainActor in
            let app = XCUIApplication.launched(scenario: "ThemeInUserDefaults")
            XCTAssertTrue(app.buttons["User Profile"].waitForExistence(timeout: 10), "The clearing launch failed")
            app.terminate()
        }
    }
}
