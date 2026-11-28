//
//  LiveActivityStopUITests.swift
//  TrailMetricsUITests
//

import XCTest

/// The Live Activity's Stop, tapped in the Notification Center through SpringBoard. The app target's copy of
/// `StopTrackingIntent` runs in the app's process: the running one, or one the system launches for it.
///
/// Background case: scenario RestoredPausedSession (docs/epics/ios-ui-tests.md), whose in-memory store offers a
/// Paused session; Resume starts its Live Activity, and the scenario's location fake sends no fix, so the session
/// stays Tracking until Stop.
///
/// Terminated case: the system launches the app for the intent with no launch arguments, so the scenario must
/// outlive the first launch and the session must outlive its process. The first launch therefore passes the
/// persist flag with scenario PausedSessionInRoomStore: its session store is the production Room store, seeded at
/// launch with the same Paused session (400 m); every launch without arguments after it (the intent's process,
/// the relaunch) runs RoomStoredSession, the same fakes on the Room store as that launch left it. So the relaunch
/// shows what the intent's process stored: the Finish card with the session's 400 m. The tear-down launches
/// ClearedRoomSessionStore, which clears the Room session store and removes the persisted choice, so no later
/// launch or test sees either. The lock-screen rendering and a real device's termination are the simulator's
/// limits (`tm-testing`, "XCUITest").
final class LiveActivityStopUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func test_stopWithTheAppInTheBackground_savesTheSessionAsFinished_andEndsTheLiveActivity() {
        let app = XCUIApplication.launched(scenario: "RestoredPausedSession")
        resumeRestoredSession(in: app)

        XCUIDevice.shared.press(.home)
        let springboard = Springboard()
        springboard.tapLiveActivityStop()
        springboard.expectNoLiveActivity()

        app.activate()
        XCTAssertTrue(
            app.buttons["Finish"].waitForExistence(timeout: 10),
            "The finish card was not offered after the Live Activity's Stop"
        )
        XCTAssertFalse(app.buttons["Pause"].exists, "The session must not be recording after Stop")
        app.terminate()
    }

    @MainActor
    func test_stopWithTheAppTerminated_savesTheSessionAsFinished_andEndsTheLiveActivity() {
        addTeardownBlock {
            try await MainActor.run { try XCUIApplication.clearPersistedScenarioAndRoomSessionStore() }
        }
        let scenarioApp = XCUIApplication.launched(scenario: "PausedSessionInRoomStore", persistsForLaterLaunches: true)
        resumeRestoredSession(in: scenarioApp)
        scenarioApp.terminate()

        let springboard = Springboard()
        springboard.tapLiveActivityStop()
        springboard.expectNoLiveActivity()

        // A launch without arguments, as the intent's process was: it reads the Room store that process wrote.
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(
            app.buttons["Finish"].waitForExistence(timeout: 10),
            "The session the intent's process stopped was not offered as Finished after the relaunch"
        )
        let recordedDistance = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "400 m"))
            .firstMatch
        XCTAssertTrue(recordedDistance.exists, "The finished session does not show its recorded 400 m")
        XCTAssertFalse(app.buttons["Pause"].exists, "The session must not be recording after Stop")
        XCTAssertFalse(app.buttons["Resume"].exists, "A Finished session must not be resumed")
        app.terminate()
    }

    @MainActor
    private func resumeRestoredSession(in app: XCUIApplication) {
        let resumeButton = app.buttons["Resume"]
        XCTAssertTrue(resumeButton.waitForExistence(timeout: 10), "The restored session was not offered: no Resume")
        resumeButton.tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 10), "The session did not resume")
    }
}

/// SpringBoard's Notification Center, where the app's Live Activity shows with its Stop button.
@MainActor
private struct Springboard {
    let app = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    private var liveActivityStop: XCUIElement { app.buttons["Stop"] }

    /// Opens the Notification Center and taps the Live Activity's Stop.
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

    private func openNotificationCenter() {
        let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.005))
        let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.7))
        top.press(forDuration: 0.1, thenDragTo: bottom)
    }
}
