//
//  SessionEndedNotificationUITests.swift
//  TrailMetricsUITests
//

import XCTest

/// The notification a session that ends by itself posts, and its tap. Scenario RouteEndReached: the location fake
/// walks the planned route to its end once Start is tapped, so the manager ends the session by itself; the app
/// uses the real notification client for it (every other scenario gets a fake), so the first Start of a fresh
/// simulator shows the system's permission alert, which `allowNotificationsIfAsked` answers.
///
/// Background case: the app goes to the background after the Finish card shows; the notification is tapped in the
/// Notification Center (through SpringBoard, as `LiveActivityStopUITests` does) and the Finish card is back.
///
/// Terminated case: the app is terminated and the notification is tapped; the app then shows the Route screen with
/// no session to offer (no scenario: the real composition root, nothing stored). The test cannot tell the launch
/// the tap caused from the `activate()` it makes to attach to the app (an XCUIApplication it did not launch reports
/// no state), so that the delegate is set in time for a tap that launches the app is the epic's human check.
final class SessionEndedNotificationUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func test_routeEnd_showsTheFinishCard_andTheNotificationTapInTheBackgroundOpensItAgain() throws {
        let app = try launchAndWalkToTheRouteEnd()

        XCUIDevice.shared.press(.home)
        let springboard = Springboard()
        springboard.tapSessionEndedNotification()

        XCTAssertTrue(
            app.buttons["Finish"].waitForExistence(timeout: 10),
            "The Finish card was not shown after the notification's tap"
        )
        app.terminate()
    }

    @MainActor
    func test_notificationTapWithTheAppTerminated_landsOnTheRouteScreen_withNoSessionToOffer() throws {
        let app = try launchAndWalkToTheRouteEnd()
        app.terminate()

        Springboard().tapSessionEndedNotification()

        let relaunched = XCUIApplication()
        // An XCUIApplication the test did not launch reports no state until it is attached.
        relaunched.activate()
        XCTAssertTrue(
            relaunched.buttons["route.generateButton"].waitForExistence(timeout: 15),
            "The Route screen was not shown after the tap launched the app"
        )
        XCTAssertFalse(relaunched.buttons["Finish"].exists, "A finish card was offered with no session stored")
        XCTAssertFalse(relaunched.buttons["Resume"].exists, "A session was offered with none stored")
        relaunched.terminate()
    }

    /// The route ends right after Start, before the permission alert is answered, so the notification of a run that
    /// was asked is not posted (the notifier posts only when allowed). A run that was asked is therefore repeated
    /// once the answer is stored: the repeat is not asked and its notification is posted.
    @MainActor
    private func launchAndWalkToTheRouteEnd() throws -> XCUIApplication {
        let (app, wasAsked) = try launchAndStart()
        guard wasAsked else { return app }
        app.terminate()
        return try launchAndStart().app
    }

    @MainActor
    private func launchAndStart() throws -> (app: XCUIApplication, wasAsked: Bool) {
        let app = XCUIApplication.launched(scenario: "RouteEndReached")
        try app.addRouteWaypoints(count: 3)
        app.buttons["route.generateButton"].tap()

        let startTracking = app.buttons["Start Tracking"]
        XCTAssertTrue(startTracking.waitForExistence(timeout: 10), "Start Tracking not shown after Generate")
        startTracking.tap()

        let startButton = app.buttons["Start"]
        XCTAssertTrue(startButton.waitForExistence(timeout: 10), "Start button not shown on the Tracking screen")
        startButton.tap()

        let wasAsked = Springboard().allowNotificationsIfAsked()
        XCTAssertTrue(
            app.buttons["Finish"].waitForExistence(timeout: 10),
            "Finish not shown: the route was not completed"
        )
        return (app, wasAsked)
    }
}

/// SpringBoard: the permission alert and the Notification Center, where the notification shows.
@MainActor
private struct Springboard {
    let app = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    /// Taps Allow when the system asks (the first run on a simulator); nothing when it was answered before.
    /// True when it asked.
    func allowNotificationsIfAsked() -> Bool {
        let allow = app.alerts.buttons["Allow"]
        guard allow.waitForExistence(timeout: 5) else { return false }
        allow.tap()
        return true
    }

    /// Opens the Notification Center and taps the session-ended notification.
    func tapSessionEndedNotification() {
        openNotificationCenter()
        let notification = app.staticTexts["Route completed"].firstMatch
        XCTAssertTrue(notification.waitForExistence(timeout: 15), "No session-ended notification in the list")
        notification.tap()
    }

    private func openNotificationCenter() {
        let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.005))
        let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.7))
        top.press(forDuration: 0.1, thenDragTo: bottom)
    }
}
