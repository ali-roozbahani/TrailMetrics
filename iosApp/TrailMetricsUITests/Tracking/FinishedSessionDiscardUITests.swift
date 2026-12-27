//
//  FinishedSessionDiscardUITests.swift
//  TrailMetricsUITests
//

import XCTest

// Scenario FinishTwice (docs/epics/ios-ui-tests.md): the location updates walk the planned loop to its end once the
// Tracking screen has opened, so the finish card is shown. Its Discard asks first: Cancel keeps the finished session,
// and confirming deletes the recording and goes back to the Route screen, as Stop does (owner decision of
// 2026-11-28), with nothing saved.
final class FinishedSessionDiscardUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func test_discardOnTheFinishCard_asksFirstThenGoesBackToTheRouteScreenWithoutSaving() throws {
        let app = XCUIApplication.launched(scenario: "FinishTwice")
        try app.addRouteWaypoints(count: 3)
        app.buttons["route.generateButton"].tap()

        let startTracking = app.routeStartButton
        XCTAssertTrue(startTracking.waitForExistence(timeout: 10), "The route's Start not shown after Generate")
        startTracking.tap()

        let finishButton = app.buttons["Finish"]
        XCTAssertTrue(finishButton.waitForExistence(timeout: 10), "Finish not shown: the route was not completed")
        let discardButton = app.buttons["Discard"]
        XCTAssertTrue(discardButton.exists, "The finish card offers no Discard beside Finish")
        // design/tracking/spec.md, tracking.completed: the card at the bottom, the metrics card and Back at the top.
        let title = app.staticTexts["Route completed"]
        XCTAssertTrue(title.exists, "The finish card does not say that the route is completed")
        XCTAssertLessThan(title.frame.maxY, finishButton.frame.minY, "The title is not above the buttons")
        XCTAssertLessThan(discardButton.frame.maxX, finishButton.frame.minX, "Discard is not on the left of Finish")
        XCTAssertGreaterThan(title.frame.minY, app.frame.midY, "The finish card is not at the bottom")
        XCTAssertTrue(app.trackingMetricsCard.exists, "The metrics are not shown with the finish card")
        XCTAssertTrue(app.buttons["Back"].isHittable, "Back cannot be pressed")
        app.assertTrackingLogoIsAbove(title.frame, state: "completed")

        discardButton.tap()
        let confirmation = app.alerts["Discard this recording?"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 10), "Discard did not ask for a confirmation")
        XCTAssertTrue(
            confirmation.staticTexts["The recording will be deleted and cannot be recovered."].exists,
            "The confirmation does not say that the recording is deleted"
        )
        confirmation.buttons["Cancel"].tap()

        // Positive signal: the alert is gone; the finished session is still offered.
        XCTAssertTrue(finishButton.waitForExistence(timeout: 10), "Cancel did not keep the finished session")
        XCTAssertFalse(confirmation.exists, "The confirmation is still shown after Cancel")

        discardButton.tap()
        XCTAssertTrue(confirmation.waitForExistence(timeout: 10), "Discard did not ask for a confirmation again")
        confirmation.buttons["Discard"].tap()

        // Positive signal: the Route screen is back (its routed Start); then no tracking screen and nothing saved.
        XCTAssertTrue(startTracking.waitForExistence(timeout: 10), "The Route screen was not shown after the discard")
        XCTAssertFalse(finishButton.exists, "The finish card is still shown after the discard")
        XCTAssertFalse(app.buttons["Back"].exists, "The tracking screen stayed after the discard")
        XCTAssertEqual(try UITestProbe(app: app).refreshedCounters().saves, 0, "The discarded session was saved")
    }
}
