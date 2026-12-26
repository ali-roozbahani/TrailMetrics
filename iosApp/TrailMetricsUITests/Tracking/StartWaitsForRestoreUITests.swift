//
//  StartWaitsForRestoreUITests.swift
//  TrailMetricsUITests
//

import XCTest

// How recording starts by itself on the opened Tracking screen, and what the screen offers when it cannot
// (design/tracking/spec.md, tracking.waiting and tracking.not-started).
//
// Scenario HeldSessionRead (docs/epics/ios-ui-tests.md): nothing is stored, and the session store's read is held until
// the probe's release, as a slow read at launch. While the app is still reading the stored session the Tracking screen
// must not record (a session started now could be overwritten by the one that the read is about to return); once the
// read ends, it records without a tap. No location fix comes in this scenario, so the session waits for its first one.
//
// Scenario NoLocationAtFirst: the first session waits for its first fix until the probe's release, and then the
// location is reported unavailable; the next session gets a fix.
final class StartWaitsForRestoreUITests: XCTestCase {

    private static let waitingChip = "Finding your location…"
    private static let unavailableMessage = "Unable to determine your current location."

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func test_nothingRecordsWhileTheStoredSessionIsRead_andRecordingStartsByItselfAfter() throws {
        let app = XCUIApplication.launched(scenario: "HeldSessionRead")
        openTrackingWithoutRoute(in: app)
        XCTAssertTrue(app.buttons["Back"].waitForExistence(timeout: 10), "The Tracking screen was not shown")

        // The read is still held: one probe read is a round trip to the app, so the screen has settled.
        _ = try UITestProbe(app: app).refreshedCounters()
        XCTAssertFalse(app.buttons["Pause"].exists, "A session records while the stored session is read")
        XCTAssertFalse(app.buttons["Stop"].exists, "A session is held while the stored session is read")
        XCTAssertFalse(app.staticTexts[Self.waitingChip].exists, "A session waits while the stored session is read")
        XCTAssertFalse(app.trackingStartButton.exists, "Start is offered while the stored session is read")

        _ = try UITestProbe(app: app).releasedCounters()

        expectWaitingForTheFirstFix(in: app)
    }

    @MainActor
    func test_withoutALocation_theScreenSaysSoAndOffersStart_whichTriesAgain() {
        let app = launchedWithoutALocation()

        app.trackingStartButton.tap()

        let pause = app.buttons["Pause"]
        XCTAssertTrue(pause.waitForExistence(timeout: 10), "Start did not try again")
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: pause)
        XCTAssertEqual(XCTWaiter().wait(for: [enabled], timeout: 10), .completed, "Pause stays disabled after a fix")
        XCTAssertFalse(app.staticTexts[Self.waitingChip].exists, "The chip stays after the first fix")
        XCTAssertFalse(app.staticTexts[Self.unavailableMessage].exists, "The message stays after Start")
        XCTAssertFalse(app.trackingStartButton.exists, "Start stays while recording")
    }

    @MainActor
    func test_withoutALocation_backLeavesWithoutASheet() {
        let app = launchedWithoutALocation()

        app.buttons["Back"].tap()

        XCTAssertTrue(app.staticTexts["Activity type"].waitForExistence(timeout: 10), "Back did not leave")
        XCTAssertFalse(app.staticTexts["Stop tracking?"].exists, "Back opened the stop sheet")
        XCTAssertFalse(app.buttons["Back"].exists, "The Tracking screen is still shown")
    }

    /// The Tracking screen that waited for its first fix and got none.
    @MainActor
    private func launchedWithoutALocation() -> XCUIApplication {
        let app = XCUIApplication.launched(scenario: "NoLocationAtFirst")
        openTrackingWithoutRoute(in: app)
        expectWaitingForTheFirstFix(in: app)

        app.buttons["uitest.probe.release"].tap()

        XCTAssertTrue(
            app.staticTexts[Self.unavailableMessage].waitForExistence(timeout: 10), "The screen does not say why"
        )
        let start = app.trackingStartButton
        XCTAssertTrue(start.waitForExistence(timeout: 10), "Start is not offered")
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: start)
        XCTAssertEqual(XCTWaiter().wait(for: [enabled], timeout: 10), .completed, "Start cannot be used")
        XCTAssertFalse(app.buttons["Pause"].exists, "Pause without a session")
        XCTAssertFalse(app.buttons["Stop"].exists, "Stop without a session")
        XCTAssertFalse(app.staticTexts[Self.waitingChip].exists, "The chip stays without a session")
        XCTAssertFalse(app.alerts.firstMatch.exists, "An alert beside the message")
        // The message is under Back, Start at the bottom, and there is no card (tracking.not-started).
        let message = app.staticTexts[Self.unavailableMessage]
        XCTAssertGreaterThan(message.frame.minY, app.buttons["Back"].frame.maxY, "The message is not under Back")
        XCTAssertEqual(start.frame.maxY, app.frame.maxY - 24, accuracy: 1, "Start is not at the bottom")
        XCTAssertFalse(app.trackingMetricsCard.exists, "The card is shown without a session")
        return app
    }

    @MainActor
    private func openTrackingWithoutRoute(in app: XCUIApplication) {
        app.chooseRouteActivityType("Running")
        let routeStart = app.buttons["route.startWithoutRouteButton"]
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: routeStart)
        XCTAssertEqual(XCTWaiter().wait(for: [enabled], timeout: 10), .completed, "Start not enabled on Route")
        routeStart.tap()
    }

    @MainActor
    private func expectWaitingForTheFirstFix(in app: XCUIApplication) {
        XCTAssertTrue(app.staticTexts[Self.waitingChip].waitForExistence(timeout: 10), "Recording did not start")
        XCTAssertTrue(app.buttons["Pause"].exists, "No Pause while waiting")
        XCTAssertFalse(app.buttons["Pause"].isEnabled, "Pause can be used before the first fix")
        XCTAssertTrue(app.buttons["Stop"].isEnabled, "Stop cannot be used before the first fix")
        for zero in ["0 m", "00:00", "0.0 km/h", "0 kcal"] {
            let showsZero = NSPredicate(format: "label ENDSWITH %@", zero)
            let cell = app.descendants(matching: .any).matching(showsZero).firstMatch
            XCTAssertTrue(cell.exists, "The card does not show \(zero)")
        }
    }
}
