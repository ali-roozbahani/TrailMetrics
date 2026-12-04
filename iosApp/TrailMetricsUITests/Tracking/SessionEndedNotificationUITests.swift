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
/// Notification Center (through SpringBoard, `Support/Springboard.swift`) and the Finish card is back. What it proves:
/// the notification is posted and its tap brings the app to the front. What it does not prove: that the app handled
/// the tap. The Finish card was already on screen when the app went to the background, so it is back even if
/// `ContentView` ignored the tap (its notification-tap handler selects the Route tab, and `ContentView` hides the tab
/// bar on the Tracking screen, so the test cannot leave that tab first to make the tap's effect visible).
///
/// Terminated case: the app is terminated and the notification is tapped; the app then shows the Route screen with
/// no session to offer. The tap's launch runs with no scenario, the real composition root: it has no launch argument,
/// and the test's own launch (`launched(scenario: "RouteEndReached")`, without the persist flag) removed any scenario
/// an earlier launch persisted (the persist-flag branch of `UITestScenarioArgument.scenario()`), so `scenario()`
/// finds no argument and no persisted choice and returns nil. Its session store is the production one, which this
/// test never wrote (RouteEndReached keeps its session in memory). The test cannot tell the launch the tap caused
/// from the `activate()` it makes to attach to the app (an XCUIApplication it did not launch reports no state), so
/// that the delegate is set in time for a tap that launches the app is the epic's human check.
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

    /// The location fake holds the walk until the probe's release, so the route ends only after the permission alert
    /// is answered (when the system asks): the notifier then knows it is allowed and posts the notification. One walk.
    @MainActor
    private func launchAndWalkToTheRouteEnd() throws -> XCUIApplication {
        let app = XCUIApplication.launched(scenario: "RouteEndReached")
        try app.addRouteWaypoints(count: 3)
        app.buttons["route.generateButton"].tap()

        let startTracking = app.buttons["Start Tracking"]
        XCTAssertTrue(startTracking.waitForExistence(timeout: 10), "Start Tracking not shown after Generate")
        startTracking.tap()

        let startButton = app.buttons["Start"]
        XCTAssertTrue(startButton.waitForExistence(timeout: 10), "Start button not shown on the Tracking screen")
        startButton.tap()

        Springboard().allowNotificationsIfAsked()
        let releaseButton = app.buttons["uitest.probe.release"]
        XCTAssertTrue(releaseButton.waitForExistence(timeout: 10), "Probe release button not found")
        releaseButton.tap()
        XCTAssertTrue(
            app.buttons["Finish"].waitForExistence(timeout: 10),
            "Finish not shown: the route was not completed"
        )
        return app
    }
}

/// SpringBoard (`Support/Springboard.swift`): the permission alert and the Notification Center, where the
/// notification shows.
private extension Springboard {
    /// Taps Allow when the system asks (the first run on a simulator); nothing when it was answered before.
    func allowNotificationsIfAsked() {
        let allow = app.alerts.buttons["Allow"]
        if allow.waitForExistence(timeout: 5) { allow.tap() }
    }

    /// Opens the Notification Center and taps the session-ended notification.
    func tapSessionEndedNotification() {
        openNotificationCenter()
        let notification = app.staticTexts["Route completed"].firstMatch
        XCTAssertTrue(notification.waitForExistence(timeout: 15), "No session-ended notification in the list")
        notification.tap()
    }
}
