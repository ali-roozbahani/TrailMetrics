//
//  XCUIApplication+History.swift
//  TrailMetricsUITests
//

import XCTest

extension XCUIApplication {
    /// The cards of the History list that are on the screen, from the top.
    var historyRows: XCUIElementQuery { buttons.matching(identifier: "history.activityRow") }

    /// The panel of Detail, `details.panel`: an element of type "other", or a scroll view once it scrolls.
    var detailsPanel: XCUIElement {
        descendants(matching: .any).matching(identifier: "details.panel").firstMatch
    }

    var deleteConfirmation: XCUIElement { alerts["Delete this activity?"] }

    @MainActor
    func openHistoryTab() {
        let historyTab = tabBars.buttons["History"]
        XCTAssertTrue(historyTab.waitForExistence(timeout: 10), "History tab button not found")
        historyTab.tap()
    }

    /// Opens History and the card at `index` from the top, and waits for its Detail.
    @MainActor
    func openHistoryDetail(at index: Int) {
        openHistoryTab()
        let row = historyRows.element(boundBy: index)
        XCTAssertTrue(row.waitForExistence(timeout: 10), "No History card at \(index)")
        row.tap()
        XCTAssertTrue(buttons["details.deleteButton"].waitForExistence(timeout: 10), "Detail not shown")
    }

    /// "Repeat route" in the Detail of the card at `index`, and waits for the Route screen with its line.
    @MainActor
    func repeatRouteOfHistoryCard(at index: Int) {
        openHistoryDetail(at: index)
        let repeatRoute = buttons["Repeat route"]
        XCTAssertTrue(repeatRoute.waitForExistence(timeout: 10), "No Repeat route")
        repeatRoute.tap()
        XCTAssertTrue(routeStartButton.waitForExistence(timeout: 10), "Route does not show the repeated route")
    }

    @MainActor
    func expectEnabledRouteStart() {
        let isEnabled = NSPredicate(format: "isEnabled == true")
        let enabled = XCTNSPredicateExpectation(predicate: isEnabled, object: routeStartButton)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 10), .completed, "Start is disabled near the route")
    }

    /// Waits for a state of design/repeat-route/spec.md on the Route screen.
    @MainActor
    func expectRepeatState(_ state: String) {
        switch state {
        case "repeat.near":
            expectEnabledRouteStart()
        case "repeat.too-far":
            let warning = staticTexts["You're too far from this route. Move closer to start."]
            XCTAssertTrue(warning.waitForExistence(timeout: 10), "No warning")
        case "repeat.locating":
            XCTAssertTrue(staticTexts["Finding your location…"].waitForExistence(timeout: 10), "Not locating")
        default:
            XCTFail("Unknown state \(state)")
        }
    }

    /// Drags the first card to the left just far enough to show its Delete action, and returns the action.
    @MainActor
    func swipeFirstHistoryCardOpen() -> XCUIElement {
        dragFirstHistoryCard(toOffset: 0.55)
        let delete = buttons["Delete"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 10), "The swipe shows no Delete action")
        return delete
    }

    /// Drags the first card from its trailing edge to `offset` of its width (0 is the leading edge).
    @MainActor
    func dragFirstHistoryCard(toOffset offset: CGFloat) {
        let row = historyRows.firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "No History card")
        let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))
        let end = row.coordinate(withNormalizedOffset: CGVector(dx: offset, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
    }
}
