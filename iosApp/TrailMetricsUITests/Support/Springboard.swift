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
}
