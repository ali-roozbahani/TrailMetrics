//
//  LiveActivityStopUITests.swift
//  TrailMetricsUITests
//

import XCTest

/// The Live Activity's Stop, tapped in the Notification Center through SpringBoard. The app target's copy of
/// `StopTrackingIntent` runs in the app's process: the running one, or one the system launches for it. Stop
/// discards the session, as the in-app Stop does (owner decision of 2026-11-28): the app is on the Route screen
/// and offers nothing, the store is empty, and no Live Activity is left.
///
/// Background case: scenario RestoredPausedSession (docs/epics/ios-ui-tests.md), whose in-memory store offers a
/// Paused session; Resume starts its Live Activity, and the scenario's location fake sends no fix, so the session
/// stays Tracking until Stop. The shown tracking screen leaves for the Route screen by itself.
///
/// Terminated case: the system launches the app for the intent with no launch arguments, so the scenario must
/// outlive the first launch and the session must outlive its process. The first launch therefore passes the
/// persist flag with scenario PausedSessionInRoomStore: its session store is the production Room store, seeded at
/// launch with the same Paused session; every launch without arguments after it (the intent's process, the
/// relaunch) runs RoomStoredSession, the same fakes on the Room store as that launch left it. So the relaunch
/// reads what the intent's process left in the store: it offers nothing, and a Tracking screen opened from the
/// Route screen records, which it does only once the launch's read of the store has ended with no session
/// (a restored one would offer Resume): the store is empty. The tear-down launches ClearedRoomSessionStore, which
/// clears the Room session store and removes the persisted choice, so no later launch or test sees either. The
/// lock-screen rendering and a real device's termination are the simulator's limits (`tm-testing`, "XCUITest").
final class LiveActivityStopUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func test_stopWithTheAppInTheBackground_discardsTheSession_leavesForTheRouteScreen_andEndsTheLiveActivity() {
        let app = XCUIApplication.launched(scenario: "RestoredPausedSession")
        resumeRestoredSession(in: app)

        XCUIDevice.shared.press(.home)
        let springboard = Springboard()
        springboard.tapLiveActivityStop()
        springboard.expectNoLiveActivity()

        app.activate()
        expectRouteScreenWithNoSession(in: app, after: "the Live Activity's Stop")
        app.terminate()
    }

    @MainActor
    func test_stopWithTheAppTerminated_discardsTheStoredSession_andTheRelaunchOffersNothing() throws {
        addTeardownBlock {
            await MainActor.run { XCUIApplication.clearPersistedScenarioAndRoomSessionStore() }
        }
        let scenarioApp = XCUIApplication.launched(scenario: "PausedSessionInRoomStore", persistsForLaterLaunches: true)
        resumeRestoredSession(in: scenarioApp)
        scenarioApp.terminate()

        let springboard = Springboard()
        springboard.tapLiveActivityStop()
        springboard.expectNoLiveActivity()

        // A launch without a scenario argument (the locale only), as the intent's process was: it reads the Room
        // store that process left.
        let app = XCUIApplication()
        app.launchArguments += XCUIApplication.localeArguments() + XCUIApplication.disclosureAcceptedArguments
        app.launch()
        expectRouteScreenWithNoSession(in: app, after: "the relaunch")

        // The store is empty: a Tracking screen records by itself only after the launch's read of the store has ended
        // with nothing restored.
        try app.addRouteWaypoints(count: 3)
        app.buttons["route.generateButton"].tap()
        let startTracking = app.routeStartButton
        XCTAssertTrue(startTracking.waitForExistence(timeout: 10), "The route's Start not shown after Generate")
        startTracking.tap()
        XCTAssertTrue(
            app.buttons["Pause"].waitForExistence(timeout: 10),
            "The Tracking screen does not record: the store still held a session, or its read did not end"
        )
        XCTAssertFalse(app.buttons["Resume"].exists, "The discarded session came back from the store")

        // This session has a Live Activity too, which would outlive the terminated app.
        app.buttons["Stop"].tap()
        XCTAssertTrue(app.buttons["Discard"].waitForExistence(timeout: 10), "The stop sheet is not shown")
        app.buttons["Discard"].tap()
        let question = app.alerts["Discard this recording?"]
        XCTAssertTrue(question.waitForExistence(timeout: 10), "Discard did not ask first")
        question.buttons["Discard"].tap()
        expectRouteScreenWithNoSession(in: app, after: "Discard")
        app.terminate()
    }

    /// The Route screen first (the positive signal: its panel's label, as Generate is not shown with no point, D10),
    /// then none of a session's controls.
    @MainActor
    private func expectRouteScreenWithNoSession(in app: XCUIApplication, after step: String) {
        XCTAssertTrue(
            app.staticTexts["Activity type"].waitForExistence(timeout: 10),
            "The Route screen was not shown after \(step)"
        )
        XCTAssertFalse(app.buttons["Resume"].exists, "A session was offered after \(step)")
        XCTAssertFalse(app.buttons["Finish"].exists, "A finish card was offered after \(step)")
        XCTAssertFalse(app.buttons["Pause"].exists, "A session is recording after \(step)")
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
