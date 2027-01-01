//
//  LiveActivityStopUITests.swift
//  TrailMetricsUITests
//

import XCTest

/// The Live Activity's Stop, tapped in the Notification Center through SpringBoard. The app target's copy of
/// `StopTrackingIntent` runs in the app's process: the running one, or one the system launches for it, and the system
/// brings the app to the front. The session is paused and the Tracking screen asks with the stop sheet
/// (design/tracking/spec.md, tracking.stop-sheet). Nothing is discarded: the session stays stored, and its Live
/// Activity stays until the sheet's Save or Discard.
///
/// Background case: scenario RestoredPausedSession (docs/epics/ios-ui-tests.md), whose in-memory store offers a
/// Paused session; Resume starts its Live Activity, and the scenario's location fake sends no fix, so the session
/// stays Tracking until Stop.
///
/// Terminated case: the system launches the app for the intent with no launch arguments, so the scenario must
/// outlive the first launch and the session must outlive its process. The first launch therefore passes the
/// persist flag with scenario PausedSessionInRoomStore: its session store is the production Room store, seeded at
/// launch with the same Paused session; every launch without arguments after it (the intent's process, the
/// relaunch) runs RoomStoredSession, the same fakes on the Room store as that launch left it. The tear-down launches
/// ClearedRoomSessionStore, which clears the Room session store and removes the persisted choice, so no later launch or
/// test sees either; with nothing to restore, that launch also ends the Live Activity. The lock-screen rendering, a
/// locked device and a real device's termination are the simulator's limits (`tm-testing`, "XCUITest").
///
/// Pause and Resume of the Live Activity are here too, with the same two cases: their intents run in the same way, but
/// do not bring the app to the front (design/notification/spec.md). Location updates that start again in the
/// background are a limit of the simulator as well.
final class LiveActivityStopUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func test_stopWithTheAppInTheBackground_opensTheSheet_closingItRecordsOn_andDiscardEndsTheLiveActivity() {
        let app = XCUIApplication.launched(scenario: "RestoredPausedSession")
        resumeRestoredSession(in: app)
        let springboard = Springboard()

        XCUIDevice.shared.press(.home)
        springboard.tapLiveActivityStop()
        expectStopSheetInFront(of: app)
        swipeStopSheetDown(in: app)
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 10), "Closing the sheet did not record on")

        XCUIDevice.shared.press(.home)
        // The same Live Activity: it stayed.
        springboard.tapLiveActivityStop()
        expectStopSheetInFront(of: app)
        app.buttons["Discard"].tap()
        let question = app.alerts["Discard this recording?"]
        XCTAssertTrue(question.waitForExistence(timeout: 10), "Discard did not ask first")
        question.buttons["Discard"].tap()

        // One Tracking screen was open: the Route screen is right under it.
        XCTAssertTrue(
            app.staticTexts["Activity type"].waitForExistence(timeout: 10),
            "The Route screen was not shown after Discard"
        )
        XCTAssertFalse(app.buttons["Resume"].exists, "A session was offered after Discard")
        XCUIDevice.shared.press(.home)
        springboard.expectNoLiveActivity()
        app.terminate()
    }

    @MainActor
    func test_stopWithTheAppTerminated_opensTheSheet_closingItStaysPaused_andTheSessionStaysStored() {
        addTeardownBlock {
            await MainActor.run { XCUIApplication.clearPersistedScenarioAndRoomSessionStore() }
        }
        acceptTheDisclosureForLaterLaunches()
        let app = XCUIApplication.launched(scenario: "PausedSessionInRoomStore", persistsForLaterLaunches: true)
        resumeRestoredSession(in: app)
        app.terminate()
        let springboard = Springboard()

        springboard.tapLiveActivityStop()
        expectStopSheetInFront(of: app)
        swipeStopSheetDown(in: app)
        XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 10), "The restored session is not Paused")
        XCTAssertFalse(app.buttons["Pause"].exists, "Closing the sheet recorded a session that came from the store")

        // The Live Activity stayed, and its Stop asks again.
        XCUIDevice.shared.press(.home)
        springboard.tapLiveActivityStop()
        expectStopSheetInFront(of: app)

        // Ended with the sheet unanswered: the session is still stored, and comes back Paused with no sheet.
        app.terminate()
        let relaunched = XCUIApplication()
        relaunched.launchArguments += XCUIApplication.localeArguments() + XCUIApplication.disclosureAcceptedArguments
        relaunched.launch()
        XCTAssertTrue(relaunched.buttons["Resume"].waitForExistence(timeout: 10), "The session is no longer stored")
        XCTAssertFalse(relaunched.staticTexts["Stop tracking?"].exists, "The Stop outlived its process")

        relaunched.terminate()
    }

    /// Scenario FailedSessionSave: the unsaved-session warning is up on the Tracking screen when the Stop comes. The
    /// sheet opens all the same, and the warning is shown over it.
    @MainActor
    func test_stopWhileAnAlertIsUp_opensTheSheet_andShowsTheAlertOverIt() {
        let app = XCUIApplication.launched(scenario: "FailedSessionSave")
        app.chooseRouteActivityType("Running")
        let start = app.buttons["route.startWithoutRouteButton"]
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: start)
        XCTAssertEqual(XCTWaiter().wait(for: [enabled], timeout: 10), .completed, "Start not enabled on Route")
        start.tap()
        let warning = app.alerts.staticTexts[
            "Your recording may not be saved. Finish and save it before you close the app."
        ]
        XCTAssertTrue(warning.waitForExistence(timeout: 10), "No alert after the failed save")

        XCUIDevice.shared.press(.home)
        Springboard().tapLiveActivityStop()

        expectStopSheetInFront(of: app)
        XCTAssertTrue(warning.waitForExistence(timeout: 10), "The warning was lost when the sheet opened")
        app.alerts.buttons["OK"].tap()
        expectToGo(warning, "OK did not close the warning")
        XCTAssertTrue(app.staticTexts["Stop tracking?"].exists, "The sheet went with the warning")
        app.buttons["tracking.stopSheetResumeButton"].tap()
        expectToGo(app.staticTexts["Stop tracking?"], "The stop sheet is still shown after Resume")
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 10), "Resume in the sheet did not record")
        app.terminate()
    }

    @MainActor
    func test_pauseAndResumeWithTheAppInTheBackground_changeTheSession_andDoNotOpenTheApp() {
        let app = XCUIApplication.launched(scenario: "RestoredPausedSession")
        resumeRestoredSession(in: app)
        let springboard = Springboard()
        XCUIDevice.shared.press(.home)
        springboard.openNotificationCenter()

        springboard.tapLiveActivityButton("Pause", thenShows: "Resume")
        XCTAssertNotEqual(app.state, .runningForeground, "Pause opened the app")
        springboard.tapLiveActivityButton("Resume", thenShows: "Pause")
        XCTAssertNotEqual(app.state, .runningForeground, "Resume opened the app")
        springboard.tapLiveActivityButton("Pause", thenShows: "Resume")

        app.activate()
        XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 10), "The Tracking screen does not show Paused")
        XCTAssertFalse(app.buttons["Pause"].exists)
        app.terminate()
    }

    /// The island gives its regions a width of their own: a value shrunk until it fits is there, but cannot be read.
    @MainActor
    func test_expandedDynamicIsland_showsReadableValuesAndBothButtons() throws {
        let app = XCUIApplication.launched(scenario: "RestoredPausedSession")
        resumeRestoredSession(in: app)
        XCUIDevice.shared.press(.home)

        let island = try Springboard().snapshotWithExpandedIsland()

        XCTAssertNotNil(island.first(.button, "Pause"))
        for value in ["400 m", "-- km/h"] {
            let text = try XCTUnwrap(island.first(.staticText, value), "The island does not show \(value)")
            XCTAssertGreaterThan(text.frame.width, 35, "\(value) is too small to read")
        }
        app.terminate()
    }

    /// The process that recorded is gone. Pause shows what is left, the stored session, paused; Resume records on; and
    /// the app, opened after that, shows the recording session.
    @MainActor
    func test_pauseAndResumeWithTheAppTerminated_recordOn_andTheAppOpensOnTheSession() {
        addTeardownBlock {
            await MainActor.run { XCUIApplication.clearPersistedScenarioAndRoomSessionStore() }
        }
        acceptTheDisclosureForLaterLaunches()
        let app = XCUIApplication.launched(scenario: "PausedSessionInRoomStore", persistsForLaterLaunches: true)
        resumeRestoredSession(in: app)
        app.terminate()
        let springboard = Springboard()
        springboard.openNotificationCenter()

        springboard.tapLiveActivityButton("Pause", thenShows: "Resume")
        springboard.tapLiveActivityButton("Resume", thenShows: "Pause")
        XCTAssertNotEqual(app.state, .runningForeground, "A button opened the app")

        app.activate()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 10), "The app did not open on the session")
        app.terminate()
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

    /// Holds the compact island on the home screen until it expands, and reads it in one snapshot: it folds up again
    /// by itself after about 3 seconds. Springboard has no element for the compact one, so the press goes to its
    /// place, and is repeated because the island is there only some time after the app has left the screen.
    func snapshotWithExpandedIsland() throws -> XCUIElementSnapshot {
        let island = app.coordinate(withNormalizedOffset: CGVector(dx: 0.36, dy: 0.037))
        for _ in 1...4 {
            island.press(forDuration: 2)
            let snapshot = try app.snapshot()
            if snapshot.first(.button, "Stop") != nil { return snapshot }
        }
        throw IslandDidNotExpand()
    }

    /// Taps a button of the app's Live Activity in the open Notification Center and waits for the one that replaces it.
    func tapLiveActivityButton(_ label: String, thenShows next: String) {
        let button = app.buttons[label]
        XCTAssertTrue(button.waitForExistence(timeout: 10), "No Live Activity with a \(label) button")
        button.tap()
        XCTAssertTrue(app.buttons[next].waitForExistence(timeout: 10), "\(label) was not followed by \(next)")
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

private struct IslandDidNotExpand: Error {}

private extension XCUIElementSnapshot {
    func first(_ type: XCUIElement.ElementType, _ label: String) -> XCUIElementSnapshot? {
        if elementType == type, self.label == label { return self }
        for child in children {
            if let match = child.first(type, label) { return match }
        }
        return nil
    }
}
