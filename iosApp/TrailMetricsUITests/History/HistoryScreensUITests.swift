//
//  HistoryScreensUITests.swift
//  TrailMetricsUITests
//

import XCTest

// The states of History and Detail (design/history/spec.md): the month headers, the empty state's way to Route, and
// Detail with and without a planned route, its map's logo clear of the panel. HistoryOverTwoMonths has four activities,
// the first with a planned route; GenerateTwice has none.
final class HistoryScreensUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func test_list_hasAHeaderPerMonth() {
        let app = XCUIApplication.launched(scenario: "HistoryOverTwoMonths")
        app.openHistoryTab()

        XCTAssertTrue(app.staticTexts["December 2026"].waitForExistence(timeout: 10), "No header for December")
        let november = app.staticTexts["November 2026"]
        if !november.exists { app.swipeUp() }
        XCTAssertTrue(november.waitForExistence(timeout: 10), "No header for November")
    }

    @MainActor
    func test_emptyState_goToRoute_showsTheRouteTab() {
        let app = XCUIApplication.launched(scenario: "GenerateTwice")
        app.openHistoryTab()
        XCTAssertTrue(app.staticTexts["No activities yet"].waitForExistence(timeout: 10), "No empty state")

        app.buttons["Go to Route"].tap()

        XCTAssertTrue(app.buttons["User Profile"].waitForExistence(timeout: 10), "The Route screen is not shown")
        XCTAssertTrue(app.tabBars.buttons["Route"].isSelected, "The Route tab is not selected")
    }

    @MainActor
    func test_detail_withAPlannedRoute_hasTheLegendAndADisabledRepeatRoute() {
        let app = XCUIApplication.launched(scenario: "HistoryOverTwoMonths")
        app.openHistoryDetail(at: 0)

        XCTAssertTrue(app.staticTexts["Your path"].waitForExistence(timeout: 10), "No legend for the path")
        XCTAssertTrue(app.staticTexts["Planned route"].exists, "No legend for the plan")
        assertRepeatRouteIsDisabledAndTheLogoIsClear(app)
        XCTAssertFalse(app.tabBars.firstMatch.exists, "The tab bar is shown on Detail")

        app.buttons["Back"].tap()
        XCTAssertTrue(app.historyRows.firstMatch.waitForExistence(timeout: 10), "Back does not lead to History")
        XCTAssertTrue(app.tabBars.buttons["History"].waitForExistence(timeout: 10), "The tab bar did not come back")
    }

    @MainActor
    func test_detail_withoutAPlannedRoute_hasNoLegend() {
        let app = XCUIApplication.launched(scenario: "HistoryOverTwoMonths")
        app.openHistoryDetail(at: 1)

        assertRepeatRouteIsDisabledAndTheLogoIsClear(app)
        XCTAssertFalse(app.staticTexts["Your path"].exists, "A legend without a planned route")
        XCTAssertFalse(app.staticTexts["Planned route"].exists, "A legend without a planned route")
    }

    @MainActor
    private func assertRepeatRouteIsDisabledAndTheLogoIsClear(_ app: XCUIApplication) {
        let repeatRoute = app.buttons["Repeat route"]
        XCTAssertTrue(repeatRoute.waitForExistence(timeout: 10), "No Repeat route")
        XCTAssertFalse(repeatRoute.isEnabled, "Repeat route is enabled")
        let logo = app.buttons["Google Maps"]
        XCTAssertTrue(logo.waitForExistence(timeout: 10), "The map's Google logo not found")
        XCTAssertFalse(
            logo.frame.intersects(app.detailsPanel.frame),
            "The panel at \(app.detailsPanel.frame) covers the logo at \(logo.frame)"
        )
    }
}
