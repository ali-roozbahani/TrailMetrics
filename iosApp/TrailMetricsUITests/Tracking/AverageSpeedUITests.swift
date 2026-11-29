//
//  AverageSpeedUITests.swift
//  TrailMetricsUITests
//

import XCTest

// Scenario RestoredPausedSession (docs/epics/ios-ui-tests.md): a Paused session of 400 m and 05:00 is offered at
// launch, and the scenario's fake location sends no fix. While Paused the metrics panel shows the session's average
// speed (400 m in 300 s: 4.8 km/h) under "Avg. Speed", not a current speed; after Resume it shows "Speed" again
// (domain's shownSpeed(), owner decision of 2026-11-28).
final class AverageSpeedUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func test_aPausedSessionShowsItsAverageSpeed_andResumeShowsTheCurrentSpeed() {
        let app = XCUIApplication.launched(scenario: "RestoredPausedSession")
        let resumeButton = app.buttons["Resume"]
        XCTAssertTrue(resumeButton.waitForExistence(timeout: 10), "The restored session was not offered: no Resume")

        // Positive signal first (Resume, then the average cell), then the absence of the current speed's label.
        let averageSpeed = metricCell(in: app, predicate: "label BEGINSWITH 'Avg. Speed' AND label CONTAINS '4.8 km/h'")
        XCTAssertTrue(averageSpeed.waitForExistence(timeout: 10), "The Paused session's average speed is not shown")
        // With its value: the speedometer icon's own accessibility label is "Speed" too.
        XCTAssertFalse(
            metricCell(in: app, predicate: "label BEGINSWITH 'Speed' AND label CONTAINS 'km/h'").exists,
            "A Paused session shows no current speed"
        )

        resumeButton.tap()

        let currentSpeed = metricCell(in: app, predicate: "label BEGINSWITH 'Speed' AND label CONTAINS 'km/h'")
        XCTAssertTrue(currentSpeed.waitForExistence(timeout: 10), "After Resume the current speed's label is not shown")
        XCTAssertFalse(averageSpeed.exists, "After Resume the average speed is still shown")
    }

    /// A metric cell is one accessibility element whose label combines its caption and its value.
    private func metricCell(in app: XCUIApplication, predicate: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: predicate)).firstMatch
    }
}
