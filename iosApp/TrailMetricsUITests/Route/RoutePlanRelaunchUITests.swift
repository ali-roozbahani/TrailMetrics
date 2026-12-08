//
//  RoutePlanRelaunchUITests.swift
//  TrailMetricsUITests
//

import XCTest

// The route plan outlives Start Tracking and the process (the plan merged in #417, #422).
// Scenario PlannedRouteInRoomStore, launched with the persist flag: its route-draft store is the production Room
// one, cleared at launch, and every launch without arguments after it runs RoomStoredRoutePlan, the same fakes on
// the Room store as the first launch left it. This is the second exception of D5 (`xcuitest-rules.md`): the test
// terminates the app after Start Tracking and launches it again without arguments, and its tear-down launches
// ClearedRoomSessionStore, which clears the route-draft table too and removes the persisted choice. The session
// store stays the in-memory fake, so the relaunch offers no stored session: the Route screen is the one shown.
final class RoutePlanRelaunchUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func test_startTrackingThenTerminateAndRelaunch_showsTheGeneratedRouteAndItsPinsOnTheRouteScreen() throws {
        addTeardownBlock {
            await MainActor.run { XCUIApplication.clearPersistedScenarioAndRoomSessionStore() }
        }
        let scenarioApp = XCUIApplication.launched(scenario: "PlannedRouteInRoomStore", persistsForLaterLaunches: true)
        try scenarioApp.addRouteWaypoints(count: 3)
        scenarioApp.buttons["route.generateButton"].tap()
        let startTracking = scenarioApp.buttons["Start Tracking"]
        XCTAssertTrue(startTracking.waitForExistence(timeout: 10), "Start Tracking not shown after Generate")
        startTracking.tap()
        XCTAssertTrue(scenarioApp.buttons["Start"].waitForExistence(timeout: 10), "The Tracking screen was not shown")
        scenarioApp.terminate()

        // A launch without a scenario argument (the locale only), as the system's relaunch: it reads the Room store
        // the first launch left.
        let app = XCUIApplication()
        app.launchArguments += XCUIApplication.localeArguments() + XCUIApplication.disclosureAcceptedArguments
        app.launch()
        XCTAssertTrue(
            app.buttons["Start Tracking"].waitForExistence(timeout: 10),
            "The Route screen did not show the stored route after the relaunch: no Start Tracking"
        )
        let waypoints = try waypointCountAfterRelaunch(in: app, atLeast: 3)
        XCTAssertEqual(waypoints, 3, "The stored waypoints were not shown as pins after the relaunch")
        let counters = try UITestProbe(app: app).refreshedCounters()
        XCTAssertEqual(counters.directions, 0, "The route was generated again instead of read from the store")
        app.terminate()
    }

    /// The probe's waypoint count, polled (bounded, 10 s, no sleep: each read waits for a fresh probe text) until
    /// it reaches `expected`; the last count read otherwise.
    @MainActor
    private func waypointCountAfterRelaunch(in app: XCUIApplication, atLeast expected: Int) throws -> Int {
        let probe = UITestProbe(app: app)
        let deadline = Date().addingTimeInterval(10)
        var reported = try probe.refreshedCounters().waypoints
        while reported < expected, Date() < deadline {
            reported = try probe.refreshedCounters().waypoints
        }
        return reported
    }
}
