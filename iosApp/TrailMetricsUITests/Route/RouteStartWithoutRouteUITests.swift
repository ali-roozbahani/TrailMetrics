//
//  RouteStartWithoutRouteUITests.swift
//  TrailMetricsUITests
//

import XCTest

// Scenario GenerateTwice (docs/epics/ios-ui-tests.md): empty history, a saved profile, every directions request held.
// No directions request is expected here, so the held call is never reached. With a type and no point the Route panel
// offers Start (design/route/spec.md#route.empty-type), which opens Tracking with no planned route (D4); the first
// point takes it away. Start is found by its identifier: the Tracking screen has a "Start" too (D6).
final class RouteStartWithoutRouteUITests: XCTestCase {

    private static let startWithoutRouteIdentifier = "route.startWithoutRouteButton"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func test_startWithATypeAndNoPoint_opensTrackingWithoutRequestingARoute() throws {
        let app = launchedRouteScenario("GenerateTwice")
        let map = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "route.map")).firstMatch
        XCTAssertTrue(map.waitForExistence(timeout: 10), "Route map not found")
        let start = app.buttons[Self.startWithoutRouteIdentifier]
        let generate = app.buttons["route.generateButton"]
        // route.empty-no-type: Start is shown disabled, and Generate is not shown at all (D10).
        XCTAssertTrue(start.waitForExistence(timeout: 10), "Start not shown with no type and no point")
        XCTAssertFalse(generate.exists, "Generate is shown with no type and no point (D10)")
        app.chooseRouteActivityType("Running")

        XCTAssertTrue(
            app.staticTexts["Tap the map to plan a route, or start right away."].waitForExistence(timeout: 10),
            "The hint of the state with a type and no point is not shown"
        )
        XCTAssertTrue(start.exists, "Start not offered with a type and no point")
        XCTAssertFalse(generate.exists, "Generate is shown with a type and no point (D10)")

        // The first point takes Start away; Reset (it keeps the type) brings it back.
        let addButton = app.buttons["uitest.probe.addWaypoint"]
        XCTAssertTrue(addButton.waitForExistence(timeout: 10), "Probe add-waypoint button not found")
        addButton.tap()
        XCTAssertEqual(
            waitFor("exists == false", on: start),
            .completed,
            "Start is still offered after the first point"
        )
        app.buttons["route.resetButton"].tap()
        XCTAssertTrue(start.waitForExistence(timeout: 10), "Start not offered again after the Reset")

        XCTAssertEqual(
            waitFor("isEnabled == true", on: start),
            .completed,
            "Start not enabled once the current location is known"
        )
        start.tap()

        // Tracking's own Start, not the Route one: the Route screen stays below the pushed Tracking screen.
        let isTrackingStart = NSPredicate(
            format: "label == %@ AND identifier != %@", "Start", Self.startWithoutRouteIdentifier
        )
        let trackingStart = app.buttons.matching(isTrackingStart).firstMatch
        XCTAssertTrue(trackingStart.waitForExistence(timeout: 10), "The Tracking screen was not shown")
        XCTAssertTrue(app.buttons["Back"].exists, "The Tracking screen's Back is not shown")
        trackingStart.tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 10), "Tracking did not start")

        XCTAssertEqual(try UITestProbe(app: app).refreshedCounters().directions, 0, "A route was requested")
    }

    /// Waits up to 10 s until `element` matches the predicate `format`.
    private func waitFor(_ format: String, on element: XCUIElement) -> XCTWaiter.Result {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        return XCTWaiter().wait(for: [expectation], timeout: 10)
    }
}
