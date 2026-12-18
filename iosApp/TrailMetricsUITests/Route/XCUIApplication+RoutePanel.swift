//
//  XCUIApplication+RoutePanel.swift
//  TrailMetricsUITests
//

import XCTest

extension XCUIApplication {
    /// The Route panel, `route.panel`: an element of type "other", or a scroll view once its content is taller than
    /// half of the screen and it scrolls (large text, D22). The first match: the identifier is on one element.
    var routePanel: XCUIElement {
        descendants(matching: .any).matching(identifier: "route.panel").firstMatch
    }

    /// The Route panel's frame does not meet the Google logo's or the zoom buttons' (design/route/spec.md, "Layout
    /// (both platforms)": the panel never covers them; epic route-redesign D16). The Maps SDK's logo is a button that
    /// XCUITest sees ("Google Maps"), drawn inside the map's padded area; the panel is the element `route.panel`.
    @MainActor
    func assertRoutePanelLeavesMapControlsUncovered(state: String) {
        let panel = routePanel
        XCTAssertTrue(panel.waitForExistence(timeout: 10), "The Route panel not found (\(state))")
        let logo = buttons["Google Maps"]
        XCTAssertTrue(logo.waitForExistence(timeout: 10), "The map's Google logo not found (\(state))")
        let controls = [
            ("the Google logo", logo),
            ("Zoom in", buttons["Zoom in"]),
            ("Zoom out", buttons["Zoom out"])
        ]
        for (name, control) in controls {
            XCTAssertFalse(
                control.frame.intersects(panel.frame),
                "The panel covers \(name) (\(state)): \(name) at \(control.frame), the panel at \(panel.frame)"
            )
        }
    }
}
