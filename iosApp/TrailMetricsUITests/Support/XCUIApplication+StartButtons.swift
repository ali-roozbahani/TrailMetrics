//
//  XCUIApplication+StartButtons.swift
//  TrailMetricsUITests
//

import XCTest

extension XCUIApplication {
    /// The routed Route panel's Start, found by its identifier: the Tracking screen can have a "Start" too (D6 of the
    /// epic route-redesign).
    var routeStartButton: XCUIElement {
        buttons["route.startButton"]
    }

    /// The Tracking screen's Start, shown only when recording could not start by itself
    /// (design/tracking/spec.md, tracking.not-started). The Route screen stays below the pushed Tracking screen with
    /// its own Start buttons (`route.startButton`, `route.startWithoutRouteButton`), so a label alone would find those
    /// too.
    var trackingStartButton: XCUIElement {
        buttons.matching(
            NSPredicate(format: "label == %@ AND NOT (identifier BEGINSWITH %@)", "Start", "route.")
        ).firstMatch
    }
}
