//
//  RouteNoConnectionRetryUITests.swift
//  TrailMetricsUITests
//

import XCTest

// Scenario NoConnectionThenRoute: the first directions request fails with no connection, every later one
// returns the route. Generate shows the panel's banner "No connection. Your points are kept." with Reset and
// Try again, no alert, and the points stay; Try again generates again and the route is shown (the Start
// Tracking panel), with exactly two directions requests (design/route/spec.md#route.error-offline).
final class RouteNoConnectionRetryUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func test_generateWithNoConnection_showsBannerAndTryAgainShowsRoute() throws {
        let app = launchedRouteScenario("NoConnectionThenRoute")
        try app.addRouteWaypoints(count: 3)

        app.buttons["route.generateButton"].tap()

        let banner = app.staticTexts["No connection. Your points are kept."]
        XCTAssertTrue(banner.waitForExistence(timeout: 10), "The no-connection banner is not shown")
        let tryAgainButton = app.buttons["route.tryAgainButton"]
        XCTAssertTrue(tryAgainButton.exists, "The banner has no Try again")
        XCTAssertTrue(app.buttons["route.resetButton"].exists, "The banner has no Reset")
        XCTAssertEqual(app.alerts.count, 0, "A directions error is shown in the panel, not in an alert")
        let failedCounters = try UITestProbe(app: app).refreshedCounters()
        XCTAssertEqual(failedCounters.waypoints, 3, "The failed request must keep the points")

        tryAgainButton.tap()

        // Positive signal first: the route arrived and the routed panel's Start is shown.
        let startTracking = app.routeStartButton
        XCTAssertTrue(startTracking.waitForExistence(timeout: 10), "The route's Start not shown after Try again")

        let counters = try UITestProbe(app: app).refreshedCounters()
        XCTAssertEqual(counters.directions, 2, "Try again must make exactly one more directions request")
        XCTAssertFalse(banner.exists, "The banner stayed after Try again")
    }
}
