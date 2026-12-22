//
//  HistorySwipeDeleteUITests.swift
//  TrailMetricsUITests
//

import XCTest

// Deleting from History (design/history/spec.md#history.swipe, #history.delete-confirm) on scenario
// HistoryOverTwoMonths: the swipe's Delete and a full swipe only ask, Cancel closes the swipe and keeps the card, and
// only the confirmation's Delete deletes. The first card is the only one with "5.23 km".
final class HistorySwipeDeleteUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func test_swipeDeleteThenCancel_keepsTheCardAndClosesTheSwipe() throws {
        let app = launchedHistory()

        app.swipeFirstHistoryCardOpen().tap()
        try cancelAndCheckNothingIsDeleted(app)
    }

    @MainActor
    func test_fullSwipeThenCancel_keepsTheCard() throws {
        let app = launchedHistory()

        app.dragFirstHistoryCard(toOffset: 0.02)
        try cancelAndCheckNothingIsDeleted(app)
    }

    @MainActor
    func test_swipeDeleteThenConfirm_removesTheCard() throws {
        let app = launchedHistory()

        app.swipeFirstHistoryCardOpen().tap()
        XCTAssertTrue(app.deleteConfirmation.waitForExistence(timeout: 10), "No confirmation")
        app.deleteConfirmation.buttons["Delete"].tap()

        XCTAssertTrue(firstCard(in: app).waitForNonExistence(timeout: 10), "The deleted card is still shown")
        XCTAssertEqual(try UITestProbe(app: app).refreshedCounters().deletes, 1)
        XCTAssertTrue(app.staticTexts["December 2026"].exists, "The month of the card that is left lost its header")
    }

    @MainActor
    private func launchedHistory() -> XCUIApplication {
        let app = XCUIApplication.launched(scenario: "HistoryOverTwoMonths")
        app.openHistoryTab()
        XCTAssertTrue(firstCard(in: app).waitForExistence(timeout: 10), "The first card is not the newest activity")
        return app
    }

    @MainActor
    private func firstCard(in app: XCUIApplication) -> XCUIElement {
        app.historyRows.matching(NSPredicate(format: "label CONTAINS %@", "5.23 km")).firstMatch
    }

    @MainActor
    private func cancelAndCheckNothingIsDeleted(_ app: XCUIApplication) throws {
        XCTAssertTrue(app.deleteConfirmation.waitForExistence(timeout: 10), "No confirmation")
        XCTAssertTrue(firstCard(in: app).exists, "The card left the list before the confirmation")
        app.deleteConfirmation.buttons["Cancel"].tap()

        XCTAssertTrue(app.deleteConfirmation.waitForNonExistence(timeout: 10), "The confirmation is still shown")
        XCTAssertEqual(try UITestProbe(app: app).refreshedCounters().deletes, 0)
        XCTAssertTrue(firstCard(in: app).isHittable, "The card is gone after Cancel")
        XCTAssertFalse(app.buttons["Delete"].exists, "The swipe is still open after Cancel")
    }
}
