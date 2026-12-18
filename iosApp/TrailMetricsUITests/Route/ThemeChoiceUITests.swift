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
    func test_chooseDarkWithoutSave_thenRelaunch_findsDarkSelected() {
        clearsTheStoredThemeInTheTearDown()
        let scenarioApp = launchedRouteScenario("ThemeInUserDefaults", persistsForLaterLaunches: true)
        openProfileSheet(in: scenarioApp)
        XCTAssertTrue(scenarioApp.buttons["System"].isSelected, "System is not the selected theme at first")
        // The selector shows the stored theme, so Dark selected means that the write is done.
        choose("Dark", in: scenarioApp)
        XCTAssertTrue(profileSheet(in: scenarioApp).exists, "Choosing a theme closed the sheet")
        scenarioApp.terminate()

        let app = XCUIApplication()
        app.launchArguments += XCUIApplication.localeArguments() + XCUIApplication.disclosureAcceptedArguments
        app.launch()
        openProfileSheet(in: app)
        XCTAssertTrue(app.buttons["Dark"].isSelected, "The chosen theme is not selected after the relaunch")
        XCTAssertFalse(app.buttons["System"].isSelected, "Two themes are selected after the relaunch")
        app.terminate()
    }

    @MainActor
    func test_chooseAThemeThenCancelOrSwipeDown_keepsTheChosenTheme() {
        clearsTheStoredThemeInTheTearDown()
        let app = launchedRouteScenario("ThemeInUserDefaults")
        openProfileSheet(in: app)
        choose("Dark", in: app)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(profileSheet(in: app).waitForNonExistence(timeout: 10), "Cancel did not close the sheet")

        openProfileSheet(in: app)
        XCTAssertTrue(app.buttons["Dark"].isSelected, "Cancel undid the chosen theme")
        choose("Light", in: app)
        profileSheet(in: app).swipeDown(velocity: .fast)
        XCTAssertTrue(profileSheet(in: app).waitForNonExistence(timeout: 10), "The swipe did not close the sheet")

        openProfileSheet(in: app)
        XCTAssertTrue(app.buttons["Light"].isSelected, "The swipe down undid the chosen theme")
    }

    @MainActor
    func test_typedWeight_staysWhenAThemeIsChosen_andCancelDiscardsIt() {
        clearsTheStoredThemeInTheTearDown()
        let app = launchedRouteScenario("ThemeInUserDefaults")
        openProfileSheet(in: app)
        let weightField = app.textFields.firstMatch
        let savedWeight = weightField.value as? String
        weightField.tap()
        weightField.typeText("5")
        let typedWeight = weightField.value as? String
        XCTAssertNotEqual(typedWeight, savedWeight, "Nothing was typed")

        choose("Dark", in: app)
        XCTAssertEqual(weightField.value as? String, typedWeight, "Choosing a theme changed the typed weight")
        XCTAssertTrue(app.buttons["Save"].isEnabled, "Save is disabled for a valid weight")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(profileSheet(in: app).waitForNonExistence(timeout: 10), "Cancel did not close the sheet")

        openProfileSheet(in: app)
        XCTAssertEqual(weightField.value as? String, savedWeight, "Cancel kept the typed weight")
        XCTAssertTrue(app.buttons["Dark"].isSelected, "Cancel undid the chosen theme")
    }

    // Scenario FailedThemeWrite: storing Dark throws, Light is kept for this launch.
    @MainActor
    func test_aThemeThatCannotBeStored_showsTheErrorInTheSheet_untilTheNextChoiceOrTheClose() {
        let app = launchedRouteScenario("FailedThemeWrite")
        let errorLine = app.staticTexts["Something went wrong. Please try again."]
        openProfileSheet(in: app)

        app.buttons["Dark"].tap()
        XCTAssertTrue(errorLine.waitForExistence(timeout: 10), "The failed write shows no error")
        XCTAssertTrue(errorLine.isHittable, "The error is not visible in the sheet")
        XCTAssertFalse(app.alerts.firstMatch.exists, "The error is an alert, which the sheet would cover")
        XCTAssertTrue(app.buttons["System"].isSelected, "The previous theme is not selected after the failed write")

        choose("Light", in: app)
        XCTAssertFalse(errorLine.exists, "The error is still there after a choice that was stored")

        app.buttons["Dark"].tap()
        XCTAssertTrue(errorLine.waitForExistence(timeout: 10), "The second failed write shows no error")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(profileSheet(in: app).waitForNonExistence(timeout: 10), "Cancel did not close the sheet")
        openProfileSheet(in: app)
        XCTAssertFalse(errorLine.exists, "The error is still there after the sheet was closed")
        XCTAssertTrue(app.buttons["Light"].isSelected, "The stored theme is not selected")
    }

    @MainActor
    private func choose(_ theme: String, in app: XCUIApplication) {
        let segment = app.buttons[theme]
        segment.tap()
        let isSelected = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "isSelected == true"),
            object: segment
        )
        XCTAssertEqual(
            XCTWaiter().wait(for: [isSelected], timeout: 10), .completed, "\(theme) is not selected after the tap"
        )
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
        app.navigationBars["Profile and settings"]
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
