//
//  XCUIApplication+StartButtons.swift
//  TrailMetricsUITests
//

import XCTest

extension XCUIApplication {
    /// The routed Route panel's Start, found by its identifier: the Tracking screen has a "Start" too (D6 of the epic
    /// route-redesign).
    var routeStartButton: XCUIElement {
        buttons["route.startButton"]
    }

    /// The Tracking screen's Start. The Route screen stays below the pushed Tracking screen with its own Start buttons
    /// (`route.startButton`, `route.startWithoutRouteButton`), so a label alone would find those too.
    var trackingStartButton: XCUIElement {
        buttons.matching(
            NSPredicate(format: "label == %@ AND NOT (identifier BEGINSWITH %@)", "Start", "route.")
        ).firstMatch
    }
}
