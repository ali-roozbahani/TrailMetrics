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
    /// `launchedRouteScenario(_:)`). When no alert comes, a screenshot of the whole screen is kept in the test's result
    /// first, named after `caller` (the test, by default) and the time: the message alone does not say what was up
    /// instead (an alert already answered, another app, a sheet).
    func answerLocationAlertWithDontAllow(caller: String = #function) {
        let alert = app.alerts.firstMatch
        let appeared = alert.waitForExistence(timeout: 10)
        if !appeared {
            attachScreen(named: "No location alert in \(caller) at \(Date.now.ISO8601Format())")
        }
        XCTAssertTrue(appeared, "The real app did not ask for location")
        let dontAllow = alert.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Don'")).firstMatch
        XCTAssertTrue(dontAllow.exists, "The location alert has no Don’t Allow: '\(alert.label)'")
        dontAllow.tap()
    }

    private func attachScreen(named name: String) {
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        XCTContext.runActivity(named: name) { $0.add(screenshot) }
    }
}
