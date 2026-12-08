//
//  LocationDisclosureUITests.swift
//  TrailMetricsUITests
//

import XCTest

// The location and directions disclosure (App Review 5.1.2(i), 5.1.5) on the Route screen, on scenario GenerateTwice
// (empty history, fake location and directions). The launch passes `-locationDisclosureAccepted NO`, so the sheet
// shows whatever an earlier test stored. "Not now" leaves planning off: a map tap adds no waypoint and nothing goes
// to the directions fake; "Turn on route planning" brings the sheet back, and "Continue" starts planning.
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
        XCTAssertFalse(app.buttons["route.generateButton"].exists, "Generate shown while planning is off")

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
        addTeardownBlock { @MainActor in app.resetAuthorizationStatus(for: .location) }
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
        let dontAllow = systemAlert.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Don'")).firstMatch
        XCTAssertTrue(dontAllow.exists, "The location alert has no Don’t Allow")
        dontAllow.tap()
    }
}
