//
//  LiveActivityStopUITests.swift
//  TrailMetricsUITests
//

import XCTest

/// The Live Activity's Stop, tapped in the Notification Center through SpringBoard. The app target's copy of
/// `StopTrackingIntent` runs in the app's process: the running one, or one the system launches for it.
///
/// Both tests start from scenario RestoredPausedSession (docs/epics/ios-ui-tests.md): the app offers a stored
/// Paused session, and Resume starts its Live Activity; the scenario's location fake sends no fix, so the
/// session stays Tracking until Stop.
///
/// What is not automated, and why: in the terminated case the system launches the app for the intent with no
/// launch arguments, so that process runs the production bindings (the Room store, the iOS location
/// repository), not the scenario's in-memory fakes, and the session recorded by the first launch lives only in
/// those fakes, which die with it. Recording a session into the Room store needs a production launch, whose
/// only way to a session is a route from the real Directions API (network, a key): not deterministic (D5).
/// So the terminated case shows that Stop ends the Live Activity and leaves the Room store clean (the relaunch
/// offers nothing), not that the stored session is saved as Finished; that part is covered by
/// `TrackingSessionManagerStopAndSaveTest` (domain) and by the device check of the PR. The lock-screen
/// rendering and a real device's termination are the simulator's limits (`tm-testing`, "XCUITest").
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
    func test_stopWithTheAppTerminated_endsTheLiveActivity_andLeavesTheStoreClean() {
        let scenarioApp = XCUIApplication.launched(scenario: "RestoredPausedSession")
        resumeRestoredSession(in: scenarioApp)
        scenarioApp.terminate()

        let springboard = Springboard()
        springboard.tapLiveActivityStop()
        springboard.expectNoLiveActivity()

        // A production launch, as the intent's process was: it reads the Room store.
        let app = XCUIApplication()
        app.launch()
        let routeTab = app.tabBars.buttons["Route"]
        XCTAssertTrue(routeTab.waitForExistence(timeout: 10), "Route tab not shown after the relaunch")
        // Positive signal first (the Route tab), then the absences: no session is offered.
        XCTAssertFalse(app.buttons["Finish"].exists, "Nothing was stored, so nothing may be offered")
        XCTAssertFalse(app.buttons["Resume"].exists, "Nothing was stored, so nothing may be offered")
        springboard.expectNoLiveActivity()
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

    /// Waits until no Stop button of a Live Activity is left in the Notification Center.
    func expectNoLiveActivity() {
        openNotificationCenter()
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
