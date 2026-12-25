//
//  TrackingStopConfirmsUITests.swift
//  TrailMetricsUITests
//

import XCTest

// Scenario RestoredPausedSession (docs/epics/ios-ui-tests.md): a Paused session of 400 m and 05:00 is offered at
// launch, and the scenario's fake location sends no fix, so after Resume the session records (its Time cell ticks)
// until it is stopped. Stop and Back pause it and open the stop sheet (design/tracking/spec.md, tracking.stop-sheet)
// with Save, Resume and Discard; a swipe down returns to the state before Stop. FailedSavesAtStop is the same session
// with a failed session save at the Stop and a failed first save of the activity.
final class TrackingStopConfirmsUITests: XCTestCase {

    private static let largestTextArguments = [
        "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
    ]

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - Closing the sheet and Resume

    @MainActor
    func test_stopWhilePaused_opensTheSheet_andASwipeDownKeepsThePausedSession() {
        let app = launchedWithRestoredSession()

        app.buttons["Stop"].tap()
        expectStopSheet(in: app)
        XCTAssertTrue(app.staticTexts["400 m · 05:00"].exists, "The sheet does not show the distance and the time")
        XCTAssertTrue(app.buttons["Save"].exists, "No Save for a session of 400 m")
        XCTAssertTrue(app.buttons["Discard"].exists, "No Discard in the sheet")
        swipeStopSheetDown(in: app)

        XCTAssertTrue(app.buttons["Stop"].waitForExistence(timeout: 10), "The session can no longer be stopped")
        XCTAssertTrue(app.buttons["Resume"].exists, "Closing the sheet did not keep the session Paused")
        XCTAssertFalse(app.staticTexts["Activity type"].exists, "Closing the sheet left the Tracking screen")
    }

    @MainActor
    func test_backWhileRecording_opensTheSheet_andASwipeDownRecordsOn() {
        let app = launchedWithRestoredSession()
        resumeRestoredSession(in: app)

        app.buttons["Back"].tap()
        expectStopSheet(in: app)
        swipeStopSheetDown(in: app)

        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 10), "Closing the sheet did not record on")
        expectTimeToMove(in: app)
    }

    @MainActor
    func test_resumeInTheSheet_records() {
        let app = launchedWithRestoredSession()
        app.buttons["Stop"].tap()
        expectStopSheet(in: app)

        // By its identifier: the paused screen under the sheet has a "Resume" too.
        app.buttons["tracking.stopSheetResumeButton"].tap()

        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 10), "Resume in the sheet did not record")
        expectStopSheetToGo(in: app)
        expectTimeToMove(in: app)
    }

    // MARK: - Save

    @MainActor
    func test_saveInTheSheet_savesOneActivityAndGoesBackToTheRouteScreen() throws {
        let app = launchedWithRestoredSession()
        resumeRestoredSession(in: app)
        app.buttons["Stop"].tap()
        expectStopSheet(in: app)

        app.buttons["Save"].doubleTap()

        expectRouteScreenWithNoSession(in: app, after: "Save")
        XCTAssertEqual(try UITestProbe(app: app).refreshedCounters().saves, 1, "Two taps on Save must save once")
        app.openHistoryTab()
        XCTAssertTrue(app.historyRows.firstMatch.waitForExistence(timeout: 10), "The activity is not in the History")
        XCTAssertEqual(app.historyRows.count, 1)
    }

    /// The warning comes while the sheet opens and the error while it is open: each is shown over the sheet, one after
    /// the other, and the sheet is still there after its OK.
    @MainActor
    func test_failuresWhileTheSheetIsOpen_areShownOverIt_andSaveCanBeTriedAgain() throws {
        let app = launchedWithRestoredSession(scenario: "FailedSavesAtStop")
        resumeRestoredSession(in: app)
        app.buttons["Stop"].tap()

        confirmAlert(
            "Your recording may not be saved. Finish and save it before you close the app.", in: app
        )
        expectStopSheet(in: app)
        app.buttons["Save"].tap()
        confirmAlert("Something went wrong. Please try again.", in: app)
        expectStopSheet(in: app)
        app.buttons["Save"].tap()

        expectRouteScreenWithNoSession(in: app, after: "the second Save")
        XCTAssertEqual(try UITestProbe(app: app).refreshedCounters().saves, 1)
    }

    // Scenario GenerateTwice: no location fix comes, so the session started without a route stays at 0 m.
    @MainActor
    func test_stopUnder200Metres_offersNoSaveAndSaysWhy() {
        let app = XCUIApplication.launched(scenario: "GenerateTwice")
        app.chooseRouteActivityType("Running")
        let routeStart = app.buttons["route.startWithoutRouteButton"]
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: routeStart)
        XCTAssertEqual(XCTWaiter().wait(for: [enabled], timeout: 10), .completed, "Start not enabled on Route")
        routeStart.tap()
        XCTAssertTrue(app.trackingStartButton.waitForExistence(timeout: 10), "No Start on the Tracking screen")
        app.trackingStartButton.tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 10), "The session did not start")

        app.buttons["Stop"].tap()

        expectStopSheet(in: app)
        XCTAssertTrue(app.staticTexts["Record at least 200 m to save."].exists, "The sheet does not say why")
        XCTAssertFalse(app.buttons["Save"].exists, "Save is offered under 200 m")
        XCTAssertTrue(app.buttons["Discard"].exists, "No Discard in the sheet")
    }

    // MARK: - Discard

    @MainActor
    func test_discardInTheSheet_asksFirst_thenDeletesTheSessionAndGoesBackToTheRouteScreen() throws {
        let app = launchedWithRestoredSession()
        resumeRestoredSession(in: app)
        app.buttons["Stop"].tap()
        expectStopSheet(in: app)

        app.buttons["Discard"].tap()
        let question = expectDiscardQuestion(in: app)
        question.buttons["Cancel"].tap()
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: question)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 10), .completed, "Cancel did not close the question")
        expectStopSheet(in: app)

        app.buttons["Discard"].tap()
        expectDiscardQuestion(in: app).buttons["Discard"].tap()

        expectRouteScreenWithNoSession(in: app, after: "Discard")
        XCTAssertEqual(try UITestProbe(app: app).refreshedCounters().saves, 0, "A discarded session was saved")
    }

    // MARK: - The largest text size

    @MainActor
    func test_atTheLargestTextSize_everyAnswerOfTheSheetCanBeReached() {
        let app = launchedWithRestoredSession(additionalArguments: Self.largestTextArguments)
        app.buttons["Stop"].tap()
        expectStopSheet(in: app)

        XCTAssertTrue(app.buttons["Save"].isHittable, "Save cannot be reached")
        let discard = app.buttons["Discard"]
        if !discard.isHittable { app.buttons["Save"].swipeUp() }
        XCTAssertTrue(discard.isHittable, "Discard cannot be reached by scrolling")
        discard.tap()
        expectDiscardQuestion(in: app)
    }

    // MARK: - Helpers

    @MainActor
    private func launchedWithRestoredSession(
        scenario: String = "RestoredPausedSession",
        additionalArguments: [String] = []
    ) -> XCUIApplication {
        let app = XCUIApplication.launched(scenario: scenario, additionalArguments: additionalArguments)
        XCTAssertTrue(
            app.buttons["Resume"].waitForExistence(timeout: 10), "The restored session was not offered: no Resume"
        )
        return app
    }

    @MainActor
    private func resumeRestoredSession(in app: XCUIApplication) {
        app.buttons["Resume"].tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 10), "The session did not resume")
    }

    @MainActor
    private func expectStopSheet(in app: XCUIApplication) {
        XCTAssertTrue(app.staticTexts["Stop tracking?"].waitForExistence(timeout: 10), "The stop sheet is not shown")
    }

    @MainActor
    private func expectStopSheetToGo(in app: XCUIApplication) {
        let gone = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"),
            object: app.staticTexts["Stop tracking?"]
        )
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 10), .completed, "The stop sheet is still shown")
    }

    @MainActor
    private func swipeStopSheetDown(in app: XCUIApplication) {
        app.staticTexts["Stop tracking?"].swipeDown(velocity: .fast)
        expectStopSheetToGo(in: app)
    }

    @MainActor
    @discardableResult
    private func expectDiscardQuestion(in app: XCUIApplication) -> XCUIElement {
        let question = app.alerts["Discard this recording?"]
        XCTAssertTrue(question.waitForExistence(timeout: 10), "Discard did not ask first")
        XCTAssertTrue(
            question.staticTexts["The recording will be deleted and cannot be recovered."].exists,
            "The question does not say that the recording is deleted"
        )
        return question
    }

    @MainActor
    private func confirmAlert(_ message: String, in app: XCUIApplication) {
        let shown = app.alerts.staticTexts[message]
        XCTAssertTrue(shown.waitForExistence(timeout: 10), "Not shown: \(message)")
        app.alerts.buttons["OK"].tap()
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: shown)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 10), .completed, "OK did not close: \(message)")
    }

    /// The Time cell moves on from the value it shows now: the session records.
    @MainActor
    private func expectTimeToMove(in app: XCUIApplication) {
        let timeCell = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'Time' AND label MATCHES '.*[0-9][0-9]:[0-9][0-9].*'"))
            .firstMatch
        XCTAssertTrue(timeCell.waitForExistence(timeout: 10), "No Time cell")
        let moved = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label != %@", timeCell.label),
            object: timeCell
        )
        XCTAssertEqual(XCTWaiter().wait(for: [moved], timeout: 10), .completed, "The session does not record")
    }

    /// The Route screen first (the positive signal: its panel's label), then none of a session's controls.
    @MainActor
    private func expectRouteScreenWithNoSession(in app: XCUIApplication, after step: String) {
        XCTAssertTrue(
            app.staticTexts["Activity type"].waitForExistence(timeout: 10),
            "The Route screen was not shown after \(step)"
        )
        expectStopSheetToGo(in: app)
        XCTAssertFalse(app.buttons["Resume"].exists, "A session was offered after \(step)")
        XCTAssertFalse(app.buttons["Pause"].exists, "A session is recording after \(step)")
        XCTAssertFalse(app.buttons["Finish"].exists, "A finish card was offered after \(step)")
    }
}
