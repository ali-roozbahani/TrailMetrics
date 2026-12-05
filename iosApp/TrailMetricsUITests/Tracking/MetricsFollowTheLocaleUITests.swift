//
//  MetricsFollowTheLocaleUITests.swift
//  TrailMetricsUITests
//

import XCTest

// Scenario RestoredPausedSession (docs/epics/ios-ui-tests.md): a Paused session of 400 m and 05:00 is offered at
// launch, and the scenario's fake location sends no fix. Launched in en_US instead of the helpers' en_IE, the Tracking
// screen's metrics follow that locale (epic locale-formatted-metrics, D1 and D3): 400 m is "0.25 mi", and the
// Paused session's average speed (400 m in 300 s, 1.33 m/s) is "3.0 mph", where en_IE shows "400 m" and "4.8 km/h"
// (ElapsedTimeTicksUITests, AverageSpeedUITests).
final class MetricsFollowTheLocaleUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func test_inTheUnitedStates_theTrackingMetricsShowMilesAndMilesPerHour() {
        let app = XCUIApplication.launched(scenario: "RestoredPausedSession", locale: "en_US")
        let resumeButton = app.buttons["Resume"]
        XCTAssertTrue(resumeButton.waitForExistence(timeout: 10), "The restored session was not offered: no Resume")

        let distance = metricCell(in: app, predicate: "label BEGINSWITH 'Distance' AND label CONTAINS '0.25 mi'")
        XCTAssertTrue(distance.waitForExistence(timeout: 10), "The Distance cell does not show the session in miles")
        let averageSpeed = metricCell(in: app, predicate: "label BEGINSWITH 'Avg. Speed' AND label CONTAINS '3.0 mph'")
        XCTAssertTrue(averageSpeed.waitForExistence(timeout: 10), "The Speed cell does not show the session in mph")
        // Positive signals first (both cells above), then the absence of a metric unit anywhere on the panel.
        XCTAssertFalse(
            metricCell(in: app, predicate: "label CONTAINS ' km' OR label CONTAINS '400 m'").exists,
            "A metric unit is still shown in en_US"
        )
    }

    /// A metric cell is one accessibility element whose label combines its caption and its value.
    private func metricCell(in app: XCUIApplication, predicate: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: predicate)).firstMatch
    }
}
