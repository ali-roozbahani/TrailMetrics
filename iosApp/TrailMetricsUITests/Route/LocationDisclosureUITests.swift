//
//  LocationDisclosureUITests.swift
//  TrailMetricsUITests
//

import XCTest

// The location and directions disclosure (App Review 5.1.2(i), 5.1.5) on the Route screen, on scenario GenerateTwice
// (empty history, fake location and directions). The launch passes `-locationDisclosureAccepted NO`, so the sheet
// shows whatever an earlier test stored. "Not now" leaves planning off: a map tap adds no waypoint and nothing goes
// to the directions fake; "Turn on route planning" brings the sheet back, and "Continue" starts planning. The system
// was never asked after "Not now", so its way back is the disclosure, not the permission banner's Settings. A refused
// system request shows that banner, whose Settings opens the app's page in the Settings app.
final class LocationDisclosureUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func test_notNow_leavesPlanningOff_andContinue_turnsItOn() throws {
        let app = launchedRouteScenario("GenerateTwice", disclosureAccepted: false)

        XCTAssertTrue(app.staticTexts["Location use"].waitForExistence(timeout: 10), "No disclosure on launch")
        let googleSentence = NSPredicate(format: "label CONTAINS %@", "sent to Google's directions service")
        XCTAssertTrue(app.staticTexts.matching(googleSentence).firstMatch.exists, "The disclosure names no third party")

        app.buttons["Not now"].tap()

        let turnOn = app.buttons["Turn on route planning"]
        XCTAssertTrue(turnOn.waitForExistence(timeout: 10), "No way back to route planning after Not now")
        let probe = UITestProbe(app: app)
        let addWaypoint = app.buttons["uitest.probe.addWaypoint"]
        XCTAssertTrue(addWaypoint.waitForExistence(timeout: 10), "Probe add-waypoint button not found")
        addWaypoint.tap()
        let counters = try probe.refreshedCounters()
        XCTAssertEqual(counters.waypoints, 0, "A map tap planned a route while planning is off")
        XCTAssertEqual(counters.directions, 0, "Route points went to the directions service before the disclosure")
        // The panel says why nothing is planned in place of its planning content, whose Start would track without the
        // disclosure.
        let planningOff = NSPredicate(format: "label BEGINSWITH %@", "Route planning is off.")
        XCTAssertTrue(app.staticTexts.matching(planningOff).firstMatch.exists, "No planning-off message after Not now")
        XCTAssertFalse(app.buttons["route.startWithoutRouteButton"].exists, "Planning content while planning is off")
        XCTAssertFalse(
            app.staticTexts["Location permission is off."].exists,
            "The permission banner after Not now: the system was never asked"
        )

        turnOn.tap()
        let continueButton = app.buttons["Continue"]
        XCTAssertTrue(continueButton.waitForExistence(timeout: 10), "The disclosure did not come back")
        continueButton.tap()

        try app.addRouteWaypoints(count: 3)
        XCTAssertFalse(turnOn.exists, "Planning still off after Continue")
    }

    /// The real app (no fakes): the system's location alert comes after "Continue", never before the disclosure. The
    /// test answers the alert, and the location answer is reset before and after, so no other test sees either.
    @MainActor
    func test_realApp_asksTheSystemForLocation_onlyAfterContinue() {
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .location)
        // The app ends before the reset: a running app with the permission off asks again when it becomes active
        // (RouteViewModel.onAppBecameActive), and that alert outlives it into the next test.
        addTeardownBlock { @MainActor in
            app.terminate()
            app.resetAuthorizationStatus(for: .location)
        }
        app.launchArguments += XCUIApplication.localeArguments() + XCUIApplication.noScenarioArguments
        app.launchArguments += XCUIApplication.disclosureNotAcceptedArguments
        app.launch()

        let continueButton = app.buttons["Continue"]
        XCTAssertTrue(continueButton.waitForExistence(timeout: 10), "No disclosure on the first launch")
        let systemAlert = Springboard().app.alerts.firstMatch
        XCTAssertFalse(systemAlert.exists, "The system asked for location before the disclosure")

        continueButton.tap()

        XCTAssertTrue(systemAlert.waitForExistence(timeout: 10), "No location alert after Continue")
        // Answered here, so the alert is not left up for the next test.
        Springboard().answerLocationAlertWithDontAllow()
    }

    /// The real app, location refused after "Continue": the panel's banner with Settings, no alert, Start without a
    /// route disabled with its explanation; Settings opens the Settings app. The location answer is reset before and
    /// after, and the Settings app is closed after, so no other test sees either.
    @MainActor
    func test_realApp_locationRefused_showsTheBanner_andSettingsOpensTheSettingsApp() {
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .location)
        // The app ends before the reset: a running app with the permission off asks again when it becomes active
        // (RouteViewModel.onAppBecameActive), and that alert outlives it into the next test.
        addTeardownBlock { @MainActor in
            app.terminate()
            app.resetAuthorizationStatus(for: .location)
        }
        let settingsApp = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        addTeardownBlock { @MainActor in settingsApp.terminate() }
        app.launchArguments += XCUIApplication.localeArguments() + XCUIApplication.noScenarioArguments
        app.launchArguments += XCUIApplication.disclosureNotAcceptedArguments
        app.launch()

        let continueButton = app.buttons["Continue"]
        XCTAssertTrue(continueButton.waitForExistence(timeout: 10), "No disclosure on the first launch")
        continueButton.tap()
        Springboard().answerLocationAlertWithDontAllow()

        XCTAssertTrue(
            app.staticTexts["Location permission is off."].waitForExistence(timeout: 10),
            "No permission banner after the location was refused"
        )
        XCTAssertFalse(app.alerts.firstMatch.exists, "The refusal is also shown as an alert")
        let start = app.buttons["route.startWithoutRouteButton"]
        XCTAssertTrue(start.exists, "Start without a route not shown")
        XCTAssertFalse(start.isEnabled, "Start without a route enabled with the permission off")
        XCTAssertTrue(app.staticTexts["Start needs your location."].exists, "No explanation under the disabled Start")

        app.buttons["Settings"].tap()

        XCTAssertTrue(settingsApp.wait(for: .runningForeground, timeout: 10), "Settings did not open the Settings app")
    }
}
