//
//  RoutePanelUncoversMapLogoUITests.swift
//  TrailMetricsUITests
//

import XCTest

// The panel never covers the Google logo or the zoom buttons (design/route/spec.md, "Layout (both platforms)"; epic
// route-redesign D16; the check is `assertRoutePanelLeavesMapControlsUncovered`). Each state's panel has its own
// height, so each state is checked once its own content is shown: empty, placing, ready, generating, routed (scenario
// GenerateTwice, directions held until the probe's release) and the no-connection error (scenario
// NoConnectionThenRoute). Not covered here: the permission-off banner and the planning-off message, which need the real
// app's location answer. The same at the largest text size: `RouteLargeTextUITests`.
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
        app.assertRoutePanelLeavesMapControlsUncovered(state: "empty")

        // The probe's waypoint button, not `addRouteWaypoints`, which waits for an enabled Generate (three points).
        app.chooseRouteActivityType()
        let addWaypoint = app.buttons["uitest.probe.addWaypoint"]
        addWaypoint.tap()
        XCTAssertTrue(app.staticTexts["1 of 3 points"].waitForExistence(timeout: 10), "No placing panel")
        app.assertRoutePanelLeavesMapControlsUncovered(state: "placing")

        addWaypoint.tap()
        XCTAssertTrue(app.staticTexts["2 of 3 points"].waitForExistence(timeout: 10), "The second point not added")
        addWaypoint.tap()
        XCTAssertTrue(app.staticTexts["3 points placed"].waitForExistence(timeout: 10), "No ready panel")
        app.assertRoutePanelLeavesMapControlsUncovered(state: "ready")

        app.buttons["route.generateButton"].tap()
        XCTAssertTrue(
            app.staticTexts["Generating your running route…"].waitForExistence(timeout: 10), "No generating panel"
        )
        app.assertRoutePanelLeavesMapControlsUncovered(state: "generating")

        _ = try UITestProbe(app: app).releasedCounters()
        XCTAssertTrue(app.routeStartButton.waitForExistence(timeout: 10), "No routed panel after the release")
        app.assertRoutePanelLeavesMapControlsUncovered(state: "routed")
    }

    @MainActor
    func test_panel_withTheNoConnectionBanner_leavesTheLogoAndTheZoomButtonsUncovered() throws {
        let app = launchedRouteScenario("NoConnectionThenRoute")
        try app.addRouteWaypoints(count: 3)
        app.buttons["route.generateButton"].tap()

        XCTAssertTrue(app.buttons["route.tryAgainButton"].waitForExistence(timeout: 10), "No error panel")
        app.assertRoutePanelLeavesMapControlsUncovered(state: "error-offline")
    }
}
