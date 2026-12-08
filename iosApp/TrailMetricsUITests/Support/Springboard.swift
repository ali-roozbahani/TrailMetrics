//
//  Springboard.swift
//  TrailMetricsUITests
//
//  SpringBoard, where the system draws the Notification Center, the Live Activity and the permission alerts. One
//  definition for every test that reaches them; each test adds its own steps in a private extension in its file
//  (`LiveActivityStopUITests`, `SessionEndedNotificationUITests`).
//

import XCTest

@MainActor
struct Springboard {
    let app = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    /// Drags the Notification Center down from the top edge of the screen.
    func openNotificationCenter() {
        let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.005))
        let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.7))
        top.press(forDuration: 0.1, thenDragTo: bottom)
    }

    /// Waits for the system's location alert and answers "Don’t Allow". A test that runs the real app with the
    /// disclosure accepted calls it: the real app asks at launch, and an alert left unanswered stays up after the app
    /// is terminated and its location answer reset, so the next test would meet it (the Route tests fail on it,
    /// `launchedRouteScenario(_:)`).
    func answerLocationAlertWithDontAllow() {
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 10), "The real app did not ask for location")
        let dontAllow = alert.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Don'")).firstMatch
        XCTAssertTrue(dontAllow.exists, "The location alert has no Don’t Allow: '\(alert.label)'")
        dontAllow.tap()
    }
}
