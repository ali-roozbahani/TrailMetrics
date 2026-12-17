//
//  TrackingStopConfirmsUITests.swift
//  TrailMetricsUITests
//

import XCTest

// Scenario RestoredPausedSession (docs/epics/ios-ui-tests.md): a Paused session of 400 m and 05:00 is offered at
// launch, and the scenario's fake location sends no fix, so after Resume the session records (its Time cell ticks)
// until it is stopped. The in-app Stop asks first with the alert that Back shows: Cancel keeps the session and the
// screen, and a Tracking session goes on recording; Stop & Exit discards the session and goes back to the Route
// screen (owner decision of 2026-11-28: Stop discards, nothing is saved).
final class TrackingStopConfirmsUITests: XCTestCase {

    private let alertTitle = "Stop tracking?"
    private let alertMessage = "This session will be discarded. Nothing is saved, and this cannot be undone."

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func test_stopWhilePaused_asksFirst_andCancelKeepsThePausedSession() {
        let app = XCUIApplication.launched(scenario: "RestoredPausedSession")
        let resumeButton = app.buttons["Resume"]
        XCTAssertTrue(resumeButton.waitForExistence(timeout: 10), "The restored session was not offered: no Resume")

        app.buttons["Stop"].tap()
        let confirmation = expectStopConfirmation(in: app)
        confirmation.buttons["Cancel"].tap()

        // Positive signal: the alert is gone; the Paused session and its screen are still there.
        XCTAssertTrue(resumeButton.waitForExistence(timeout: 10), "Cancel did not keep the Paused session")
        XCTAssertFalse(confirmation.exists, "The confirmation is still shown after Cancel")
        XCTAssertTrue(app.buttons["Stop"].exists, "The Paused session can no longer be stopped after Cancel")
        XCTAssertFalse(app.staticTexts["Activity type"].exists, "Cancel left the Tracking screen")
    }

    @MainActor
    func test_stopWhileTracking_asksFirst_andCancelKeepsTheSessionRecording() {
        let app = XCUIApplication.launched(scenario: "RestoredPausedSession")
        resumeRestoredSession(in: app)

        app.buttons["Stop"].tap()
        let confirmation = expectStopConfirmation(in: app)
        confirmation.buttons["Cancel"].tap()

        let pauseButton = app.buttons["Pause"]
        XCTAssertTrue(pauseButton.waitForExistence(timeout: 10), "Cancel did not keep the session Tracking")
        XCTAssertFalse(confirmation.exists, "The confirmation is still shown after Cancel")

        // Still recording: the Time cell moves on from the value it shows right after Cancel.
        let timeCell = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'Time' AND label MATCHES '.*[0-9][0-9]:[0-9][0-9].*'"))
            .firstMatch
        XCTAssertTrue(timeCell.waitForExistence(timeout: 10), "No Time cell after Cancel")
        let moved = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label != %@", timeCell.label),
            object: timeCell
        )
        XCTAssertEqual(XCTWaiter().wait(for: [moved], timeout: 10), .completed, "The session stopped recording")
    }

    @MainActor
    func test_stopWhileTracking_confirmed_discardsTheSessionAndGoesBackToTheRouteScreen() {
        let app = XCUIApplication.launched(scenario: "RestoredPausedSession")
        resumeRestoredSession(in: app)

        app.buttons["Stop"].tap()
        expectStopConfirmation(in: app).buttons["Stop & Exit"].tap()

        // Positive signal: the Route screen is back (its panel's label; Generate is not shown with no point, D10);
        // then none of a session's controls.
        XCTAssertTrue(
            app.staticTexts["Activity type"].waitForExistence(timeout: 10),
            "The Route screen was not shown after Stop & Exit"
        )
        XCTAssertFalse(app.buttons["Resume"].exists, "A session was offered after Stop & Exit")
        XCTAssertFalse(app.buttons["Pause"].exists, "A session is recording after Stop & Exit")
        XCTAssertFalse(app.buttons["Finish"].exists, "A finish card was offered after Stop & Exit")
    }

    /// The alert that Back shows, with the text that says the session is discarded.
    @MainActor
    @discardableResult
    private func expectStopConfirmation(in app: XCUIApplication) -> XCUIElement {
        let confirmation = app.alerts[alertTitle]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 10), "Stop did not ask for a confirmation")
        XCTAssertTrue(
            confirmation.staticTexts[alertMessage].exists,
            "The confirmation does not say that the session is discarded and nothing is saved"
        )
        return confirmation
    }

    @MainActor
    private func resumeRestoredSession(in app: XCUIApplication) {
        let resumeButton = app.buttons["Resume"]
        XCTAssertTrue(resumeButton.waitForExistence(timeout: 10), "The restored session was not offered: no Resume")
        resumeButton.tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 10), "The session did not resume")
    }
}
