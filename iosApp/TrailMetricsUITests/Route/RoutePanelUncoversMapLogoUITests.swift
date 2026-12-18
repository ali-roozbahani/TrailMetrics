//
//  RoutePanelUncoversMapLogoUITests.swift
//  TrailMetricsUITests
//

import XCTest

// The panel never covers the Google logo or the zoom buttons (design/route/spec.md, "Layout (both platforms)"; epic
// route-redesign D16). The Maps SDK's logo is a button that XCUITest sees ("Google Maps"), drawn inside the map's
// padded area; the panel is the element `route.panel`. Each state's panel has its own height, so each state is checked
// once its own content is shown: empty, placing, ready, generating, routed (scenario GenerateTwice, directions held
// until the probe's release) and the no-connection error (scenario NoConnectionThenRoute). Not covered here: the
// permission-off banner and the planning-off message, which need the real app's location answer.
final class RoutePanelUncoversMapLogoUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func test_panel_inEveryPlanningState_leavesTheLogoAndTheZoomButtonsUncovered() throws {
        let app = launchedRouteScenario("GenerateTwice")
        XCTAssertTrue(
            app.descendants(matching: .any)["route.map.loaded"].waitForExistence(timeout: 20),
            "The Route map did not render its tiles"
        )
        XCTAssertTrue(app.buttons["route.startWithoutRouteButton"].waitForExistence(timeout: 10), "No empty panel")
        assertPanelLeavesMapControlsUncovered(in: app, state: "empty")

        // The probe's waypoint button, not `addRouteWaypoints`, which waits for an enabled Generate (three points).
        app.chooseRouteActivityType()
        let addWaypoint = app.buttons["uitest.probe.addWaypoint"]
        addWaypoint.tap()
        XCTAssertTrue(app.staticTexts["1 of 3 points"].waitForExistence(timeout: 10), "No placing panel")
        assertPanelLeavesMapControlsUncovered(in: app, state: "placing")

        addWaypoint.tap()
        XCTAssertTrue(app.staticTexts["2 of 3 points"].waitForExistence(timeout: 10), "The second point not added")
        addWaypoint.tap()
        XCTAssertTrue(app.staticTexts["3 points placed"].waitForExistence(timeout: 10), "No ready panel")
        assertPanelLeavesMapControlsUncovered(in: app, state: "ready")

        app.buttons["route.generateButton"].tap()
        XCTAssertTrue(
            app.staticTexts["Generating your running route…"].waitForExistence(timeout: 10), "No generating panel"
        )
        assertPanelLeavesMapControlsUncovered(in: app, state: "generating")

        _ = try UITestProbe(app: app).releasedCounters()
        XCTAssertTrue(app.routeStartButton.waitForExistence(timeout: 10), "No routed panel after the release")
        assertPanelLeavesMapControlsUncovered(in: app, state: "routed")
    }

    @MainActor
    func test_panel_withTheNoConnectionBanner_leavesTheLogoAndTheZoomButtonsUncovered() throws {
        let app = launchedRouteScenario("NoConnectionThenRoute")
        try app.addRouteWaypoints(count: 3)
        app.buttons["route.generateButton"].tap()

        XCTAssertTrue(app.buttons["route.tryAgainButton"].waitForExistence(timeout: 10), "No error panel")
        assertPanelLeavesMapControlsUncovered(in: app, state: "error-offline")
    }

    /// The logo's and the zoom buttons' frames do not meet the panel's frame.
    @MainActor
    private func assertPanelLeavesMapControlsUncovered(in app: XCUIApplication, state: String) {
        let panel = app.otherElements["route.panel"]
        XCTAssertTrue(panel.waitForExistence(timeout: 10), "The Route panel not found (\(state))")
        let logo = app.buttons["Google Maps"]
        XCTAssertTrue(logo.waitForExistence(timeout: 10), "The map's Google logo not found (\(state))")
        let controls = [
            ("the Google logo", logo),
            ("Zoom in", app.buttons["Zoom in"]),
            ("Zoom out", app.buttons["Zoom out"])
        ]
        for (name, control) in controls {
            XCTAssertFalse(
                control.frame.intersects(panel.frame),
                "The panel covers \(name) (\(state)): \(name) at \(control.frame), the panel at \(panel.frame)"
            )
        }
    }
}
