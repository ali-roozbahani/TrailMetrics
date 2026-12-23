//
//  HistoryScreensUITests.swift
//  TrailMetricsUITests
//

import XCTest

// The states of History and Detail (design/history/spec.md): the month headers, the empty state's way to Route, and
// Detail with and without a planned route, its map's logo clear of the panel. HistoryOverTwoMonths has four activities,
// the first with a planned route; GenerateTwice has none. "Repeat route" from Detail to Tracking and to the warning
// (design/repeat-route/spec.md) in RepeatRouteNear and RepeatRouteTooFar, the same history with one location fix.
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

    /// Owner decision of 2026-12-22: no empty bar row above the title.
    @MainActor
    func test_title_isInTheTopLeadingCorner() {
        for scenario in ["HistoryOverTwoMonths", "GenerateTwice"] {
            let app = XCUIApplication.launched(scenario: scenario)
            app.openHistoryTab()

            let bar = app.navigationBars.firstMatch
            let title = bar.staticTexts["History"]
            XCTAssertTrue(title.waitForExistence(timeout: 10), "\(scenario): no title in the navigation bar")
            // A bar row is 44 pt high (54 pt since iOS 26); the large title used to start under it.
            let place = "\(scenario): title \(title.frame), bar \(bar.frame)"
            XCTAssertLessThan(title.frame.midY, bar.frame.minY + 44, place)
            XCTAssertLessThan(title.frame.minX, 32, place)
        }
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
    func test_detail_withAPlannedRoute_hasTheLegendAndRepeatRoute() {
        let app = XCUIApplication.launched(scenario: "HistoryOverTwoMonths")
        app.openHistoryDetail(at: 0)

        XCTAssertTrue(app.staticTexts["Your path"].waitForExistence(timeout: 10), "No legend for the path")
        XCTAssertTrue(app.staticTexts["Planned route"].exists, "No legend for the plan")
        assertRepeatRouteIsEnabledAndTheLogoIsClear(app)
        XCTAssertFalse(app.tabBars.firstMatch.exists, "The tab bar is shown on Detail")

        app.buttons["Back"].tap()
        XCTAssertTrue(app.historyRows.firstMatch.waitForExistence(timeout: 10), "Back does not lead to History")
        XCTAssertTrue(app.tabBars.buttons["History"].waitForExistence(timeout: 10), "The tab bar did not come back")
    }

    @MainActor
    func test_detail_withoutAPlannedRoute_hasNoLegend() {
        let app = XCUIApplication.launched(scenario: "HistoryOverTwoMonths")
        app.openHistoryDetail(at: 1)

        assertRepeatRouteIsEnabledAndTheLogoIsClear(app)
        XCTAssertFalse(app.staticTexts["Your path"].exists, "A legend without a planned route")
        XCTAssertFalse(app.staticTexts["Planned route"].exists, "A legend without a planned route")
    }

    /// The fix is on the planned loop's first point: tracking starts, and the loop is not completed right at the start.
    @MainActor
    func test_repeatRoute_nearTheRoute_opensRoute_andStartsTracking() {
        let app = XCUIApplication.launched(scenario: "RepeatRouteNear")
        app.repeatRouteOfHistoryCard(at: 0)

        XCTAssertTrue(app.tabBars.buttons["Route"].isSelected, "The Route tab is not selected")
        XCTAssertTrue(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "Distance")
        ).firstMatch.exists, "No distance of the line")
        app.expectEnabledRouteStart()
        app.routeStartButton.tap()

        XCTAssertTrue(app.trackingStartButton.waitForExistence(timeout: 10), "Tracking did not open")
        app.trackingStartButton.tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 10), "The session does not run")
        XCTAssertFalse(app.buttons["Save"].exists, "The loop was completed right at the start")
    }

    @MainActor
    func test_repeatRoute_tooFar_warnsAndDisablesStart_andHistoryKeepsItsPlace() {
        let app = XCUIApplication.launched(scenario: "RepeatRouteTooFar")
        app.repeatRouteOfHistoryCard(at: 1)

        XCTAssertTrue(
            app.staticTexts["You're too far from this route. Move closer to start."].waitForExistence(timeout: 10),
            "No warning"
        )
        XCTAssertFalse(app.routeStartButton.isEnabled, "Start is enabled too far from the route")

        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.buttons["Repeat route"].waitForExistence(timeout: 10), "History left the open Detail")
    }

    @MainActor
    private func assertRepeatRouteIsEnabledAndTheLogoIsClear(_ app: XCUIApplication) {
        let repeatRoute = app.buttons["Repeat route"]
        XCTAssertTrue(repeatRoute.waitForExistence(timeout: 10), "No Repeat route")
        XCTAssertTrue(repeatRoute.isEnabled, "Repeat route is disabled")
        let logo = app.buttons["Google Maps"]
        XCTAssertTrue(logo.waitForExistence(timeout: 10), "The map's Google logo not found")
        XCTAssertFalse(
            logo.frame.intersects(app.detailsPanel.frame),
            "The panel at \(app.detailsPanel.frame) covers the logo at \(logo.frame)"
        )
    }
}
