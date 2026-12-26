//
//  LiveActivityStopUITests.swift
//  TrailMetricsUITests
//

import XCTest

/// The Live Activity's Stop, tapped in the Notification Center through SpringBoard. The app target's copy of
/// `StopTrackingIntent` runs in the app's process: the running one, or one the system launches for it, and the system
/// brings the app to the front. The session is paused and the Tracking screen asks with the stop sheet; nothing is
/// discarded.
final class LiveActivityStopUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func test_stopWithTheAppInTheBackground_opensTheAppWithTheStopSheet() {
        let app = XCUIApplication.launched(scenario: "RestoredPausedSession")
        resumeRestoredSession(in: app)

        XCUIDevice.shared.press(.home)
        Springboard().tapLiveActivityStop()

        expectStopSheetInFront(of: app)
    }

    @MainActor
    func test_stopWithTheAppTerminated_opensTheAppWithTheStopSheet() {
        addTeardownBlock {
            await MainActor.run { XCUIApplication.clearPersistedScenarioAndRoomSessionStore() }
        }
        acceptTheDisclosureForLaterLaunches()
        let app = XCUIApplication.launched(scenario: "PausedSessionInRoomStore", persistsForLaterLaunches: true)
        resumeRestoredSession(in: app)
        app.terminate()

        Springboard().tapLiveActivityStop()

        expectStopSheetInFront(of: app)
    }

    /// The system launches the app for the intent with no launch arguments, so the Route screen reads the stored
    /// answer to its location disclosure, which has to be there as it is for every user who has recorded.
    @MainActor
    private func acceptTheDisclosureForLaterLaunches() {
        let app = XCUIApplication.launched(scenario: "GenerateTwice", disclosureAccepted: false)
        let continueButton = app.buttons["Continue"]
        XCTAssertTrue(continueButton.waitForExistence(timeout: 10), "No location disclosure")
        continueButton.tap()
        XCTAssertTrue(app.staticTexts["Activity type"].waitForExistence(timeout: 10), "The Route screen is not shown")
        app.terminate()
    }

    @MainActor
    private func expectStopSheetInFront(of app: XCUIApplication) {
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10), "Stop did not bring the app to the front")
        XCTAssertTrue(app.staticTexts["Stop tracking?"].waitForExistence(timeout: 10), "The stop sheet is not shown")
    }

    @MainActor
    private func resumeRestoredSession(in app: XCUIApplication) {
        let resumeButton = app.buttons["Resume"]
        XCTAssertTrue(resumeButton.waitForExistence(timeout: 10), "The restored session was not offered: no Resume")
        resumeButton.tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 10), "The session did not resume")
    }
}

/// SpringBoard's Notification Center (`Support/Springboard.swift`), where the app's Live Activity shows with its Stop
/// button.
private extension Springboard {
    private var liveActivityStop: XCUIElement { app.buttons["Stop"] }

    func tapLiveActivityStop() {
        openNotificationCenter()
        XCTAssertTrue(liveActivityStop.waitForExistence(timeout: 10), "No Live Activity with a Stop button")
        liveActivityStop.tap()
    }

    /// Waits until no Stop button of a Live Activity is left in the Notification Center. First the positive signal
    /// that the Notification Center is open (its date view, shown only there), then the absence (D5).
    func expectNoLiveActivity() {
        openNotificationCenter()
        XCTAssertTrue(
            app.otherElements["lockscreen-date-view"].waitForExistence(timeout: 10),
            "The Notification Center did not open"
        )
        let gone = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"),
            object: liveActivityStop
        )
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 10), .completed, "The Live Activity was not ended")
        XCUIDevice.shared.press(.home)
    }
}
