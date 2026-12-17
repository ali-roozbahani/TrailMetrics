//
//  RouteGenerateThenResetUITests.swift
//  TrailMetricsUITests
//

import XCTest

// Scenario GenerateThenReset (docs/epics/ios-ui-tests.md): empty history, every directions request
// is held until the probe's release. While the request is in flight the panel shows the generating
// state (design/route/spec.md#route.generating): the spinner and its text, the type selector locked,
// no Reset and no Generate. A fourth point (a map tap) leaves that state, which brings Reset back;
// Reset is tapped while the old request is still held, and the screen must be clean (no route; the
// panel of a type and no point, with Start and no Generate, D10), also after the release.
// `directionsDone` is deliberately not asserted: the cancelled call is cancelled in Kotlin through
// SKIE and never counts as completed, which is a cancellation detail, not what the user sees.
final class RouteGenerateThenResetUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func test_resetWhileGenerating_leavesACleanScreen() throws {
        let app = launchedRouteScenario("GenerateThenReset")
        try app.addRouteWaypoints(count: 3)

        let generateButton = app.buttons["route.generateButton"]
        generateButton.tap()

        // Positive signal 1: the request reached the fake, so it is still held while the steps below run.
        // Bounded poll of probe refreshes (10 s overall, no sleep; each read waits for the probe).
        let probe = UITestProbe(app: app)
        var counters = try probe.refreshedCounters()
        let deadline = Date().addingTimeInterval(10)
        while counters.directions < 1, Date() < deadline {
            counters = try probe.refreshedCounters()
        }
        XCTAssertEqual(counters.directions, 1, "The directions request never reached the fake")

        // Positive signal 2: the generating state's text; then what it hides and locks.
        XCTAssertTrue(
            app.staticTexts["Generating your running route…"].waitForExistence(timeout: 10),
            "The generating state's text is not shown while the request runs"
        )
        let resetButton = app.buttons["route.resetButton"]
        XCTAssertFalse(resetButton.exists, "Reset is shown while the route is generated")
        XCTAssertFalse(generateButton.exists && generateButton.isEnabled, "Generate can be tapped while generating")
        XCTAssertFalse(app.buttons["Cycling"].isEnabled, "The type selector can be changed while generating")

        // A fourth point leaves the generating state (the held request is now stale) and brings Reset back.
        let addButton = app.buttons["uitest.probe.addWaypoint"]
        XCTAssertTrue(addButton.waitForExistence(timeout: 10), "Probe add-waypoint button not found")
        addButton.tap()
        XCTAssertTrue(resetButton.waitForExistence(timeout: 10), "The panel's Reset not found after a fourth point")
        resetButton.tap()

        // Positive signal 3: the Reset was processed; it kept the type, so the panel offers Start with no point.
        let startWithoutRoute = app.buttons["route.startWithoutRouteButton"]
        XCTAssertTrue(
            startWithoutRoute.waitForExistence(timeout: 10),
            "The panel did not return to the state with a type and no point after the Reset"
        )
        XCTAssertFalse(generateButton.exists, "Generate is shown with no point (D10)")

        _ = try probe.releasedCounters()
        counters = try probe.refreshedCounters()
        XCTAssertEqual(counters.directions, 1, "Neither the Reset nor the release may request directions again")
        XCTAssertEqual(counters.waypoints, 0, "The Reset left waypoints on the map")

        // Absence only after the positive signals above.
        XCTAssertFalse(app.buttons["Start Tracking"].exists, "A route from before the Reset was shown")
        XCTAssertFalse(generateButton.exists, "Generate came back with no point: the Reset cleared the waypoints")
        XCTAssertTrue(startWithoutRoute.exists, "The release brought back a state other than no point")
    }
}
