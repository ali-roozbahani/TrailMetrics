//
//  TrackingSessionNotSavedWithErrorUITests.swift
//  TrailMetricsUITests
//

import XCTest

// Scenario LocationIssueThenFailedSessionSave: while recording the location is reported unavailable and the session's
// save fails, so a location error and the unsaved-session warning reach the Tracking screen together. The screen must
// show both, and neither may hide the other (owner decision of 2026-11-26): the warning is the alert, the error is the
// message under Back (design/tracking/spec.md, "Layout"), which stays until its own OK. An error that comes while the
// stop sheet is open is an alert: `TrackingStopConfirmsUITests`; the order of two alerts: TrackingAlertQueueTests.
final class TrackingSessionNotSavedWithErrorUITests: XCTestCase {

    private let warningMessage = "Your recording may not be saved. Finish and save it before you close the app."
    private let errorMessage = "Unable to determine your current location."

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func test_errorAndWarningArrivingTogether_areBothShown_eachUntilItsOK() throws {
        let app = XCUIApplication.launched(scenario: "LocationIssueThenFailedSessionSave")
        try app.addRouteWaypoints(count: 3)
        app.buttons["route.generateButton"].tap()

        let startTracking = app.routeStartButton
        XCTAssertTrue(startTracking.waitForExistence(timeout: 10), "The route's Start not shown after Generate")
        startTracking.tap()

        // The session records (its first fix came); the release then lets the location fail and the saves with it.
        let pause = app.buttons["Pause"]
        XCTAssertTrue(pause.waitForExistence(timeout: 10), "The session does not record: no Pause")
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: pause)
        XCTAssertEqual(XCTWaiter().wait(for: [enabled], timeout: 10), .completed, "The first fix did not come")
        // Not `releasedCounters()`: the alert covers the probe right after the release.
        app.buttons["uitest.probe.release"].tap()

        let warning = app.alerts.staticTexts[warningMessage]
        XCTAssertTrue(warning.waitForExistence(timeout: 10), "The unsaved-session warning was lost")
        app.alerts.buttons["OK"].tap()
        expectToGo(warning, "OK did not close the warning")

        // The message is still there after the warning's OK, under Back, and goes with its own OK.
        let error = app.staticTexts[errorMessage]
        XCTAssertTrue(error.waitForExistence(timeout: 10), "The location error was lost")
        XCTAssertFalse(app.alerts.firstMatch.exists, "The location error is an alert")
        XCTAssertGreaterThan(error.frame.minY, app.buttons["Back"].frame.maxY, "The error is not under Back")
        app.buttons["OK"].tap()
        expectToGo(error, "OK did not close the error")

        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 10), "Pause not shown: the session is not running")
        let counters = try UITestProbe(app: app).refreshedCounters()
        XCTAssertEqual(counters.warning, 0, "The warning is still raised after its OK")
    }

    @MainActor
    private func expectToGo(_ element: XCUIElement, _ message: String) {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 10), .completed, message)
    }
}
