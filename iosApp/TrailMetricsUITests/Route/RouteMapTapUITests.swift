//
//  RouteMapTapUITests.swift
//  TrailMetricsUITests
//

import XCTest

// Scenario GenerateTwice (docs/epics/ios-ui-tests.md), used only for its launch state: empty
// history and no held calls until Generate. These are the tests that add a Route waypoint with a
// real tap on the map (O1); the other Route tests add theirs through the probe's seam. A tap the
// Maps SDK does not register fails with the tap helper's message (no retry, D6).
final class RouteMapTapUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func test_tap_addsAWaypoint() throws {
        let app = launchedRouteScenario("GenerateTwice")
        try app.tapRouteMapWaypoints(count: 1)

        let counters = try UITestProbe(app: app).refreshedCounters()
        XCTAssertEqual(counters.waypoints, 1, "One tap must add one waypoint")
        // route.placing: Generate is not offered before the third point (hidden, or disabled where still shown).
        let generate = app.buttons["route.generateButton"]
        XCTAssertFalse(
            generate.exists && generate.isEnabled,
            "Generate must not be available with fewer than three waypoints"
        )
    }

    @MainActor
    func test_tapOnAPin_removesItsWaypoint() throws {
        let app = launchedRouteScenario("GenerateTwice")
        try app.tapRouteMapWaypoints(count: 2)

        app.tapRouteMapWaypointPin(1)

        let probe = UITestProbe(app: app)
        let deadline = Date().addingTimeInterval(10)
        var reported = try probe.refreshedCounters().waypoints
        while reported != 1, Date() < deadline {
            reported = try probe.refreshedCounters().waypoints
        }
        XCTAssertEqual(reported, 1, "A tap on a pin must remove its waypoint and add none")
    }

    @MainActor
    func test_longPress_addsNoWaypoint() throws {
        let app = launchedRouteScenario("GenerateTwice")
        app.chooseRouteActivityType()

        app.longPressRouteMap()

        // The probe's fresh read is the positive signal that the app handled the press.
        let counters = try UITestProbe(app: app).refreshedCounters()
        XCTAssertEqual(counters.waypoints, 0, "A long press must add no waypoint")
    }
}
