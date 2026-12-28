//
//  TrackingStopConfirmsUITests+Layout.swift
//  TrailMetricsUITests
//

import XCTest

// The portrait layout of the Tracking screen (design/tracking/spec.md, "Layout" and "Edge cases", large text) on the
// restored Paused session of scenario RestoredPausedSession, at the default and at the largest text size.
extension TrackingStopConfirmsUITests {

    private static let sideMargin: CGFloat = 12
    private static let bottomMargin: CGFloat = 24
    private static let controlHeight: CGFloat = 56
    private static let roundButtonSize: CGFloat = 44

    @MainActor
    func test_layout_atTheDefaultTextSize_isTheCardInOneRow_theBackRowAndTwoEqualButtons() {
        let app = launchedWithRestoredSession()
        let screen = app.frame
        XCTAssertFalse(app.navigationBars.firstMatch.exists, "The Tracking screen has a navigation bar")

        let card = app.trackingMetricsCard.frame
        XCTAssertEqual(card.minX, Self.sideMargin, accuracy: 1, "The card's left margin")
        XCTAssertEqual(card.maxX, screen.maxX - Self.sideMargin, accuracy: 1, "The card's right margin")
        XCTAssertGreaterThan(card.minY, 40, "The card is under the status bar")
        let cells = metricCells(in: app)
        for cell in cells {
            XCTAssertEqual(cell.midY, cells[0].midY, accuracy: 1, "The card has more than one row: \(cells)")
        }
        XCTAssertEqual(cells.map(\.minX), cells.map(\.minX).sorted(), "The cells are not in the design's order")

        let back = app.buttons["Back"]
        XCTAssertTrue(back.isHittable, "Back cannot be pressed")
        XCTAssertEqual(back.frame.minX, Self.sideMargin, accuracy: 1, "Back's margin")
        XCTAssertEqual(back.frame.width, Self.roundButtonSize, accuracy: 1)
        XCTAssertEqual(back.frame.height, Self.roundButtonSize, accuracy: 1)
        XCTAssertGreaterThan(back.frame.minY, card.maxY, "Back is not under the card")
        assertPausedChipIsCentredClearOfBack(in: app)

        let (resume, stop) = (app.buttons["Resume"].frame, app.buttons["Stop"].frame)
        XCTAssertEqual(resume.minY, stop.minY, accuracy: 1, "The controls are not side by side")
        XCTAssertEqual(resume.width, stop.width, accuracy: 1, "The controls are not equal")
        XCTAssertEqual(resume.height, Self.controlHeight, accuracy: 1)
        XCTAssertEqual(resume.minX, Self.sideMargin, accuracy: 1, "The controls' left margin")
        XCTAssertEqual(stop.maxX, screen.maxX - Self.sideMargin, accuracy: 1, "The controls' right margin")
        XCTAssertEqual(stop.maxY, screen.maxY - Self.bottomMargin, accuracy: 1, "The controls' bottom margin")
        app.assertTrackingLogoIsAbove(resume, state: "paused")
    }

    /// Without a navigation bar there must still be no way out that skips the stop sheet.
    @MainActor
    func test_aSwipeFromTheLeftEdge_doesNotLeaveTheTrackingScreen() {
        let app = launchedWithRestoredSession()

        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: 0.5))
        edge.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))

        // Positive signal: the screen still answers its own Stop.
        app.buttons["Stop"].tap()
        XCTAssertTrue(app.staticTexts["Stop tracking?"].waitForExistence(timeout: 10), "The swipe left the screen")
    }

    @MainActor
    func test_layout_atTheLargestTextSize_hasTwoRowsOfTwoAndStackedButtons() {
        let app = launchedWithRestoredSession(additionalArguments: XCUIApplication.largestTextArguments)
        let screen = app.frame

        let cells = metricCells(in: app)
        // A text that is scaled down to its column makes its cell a little lower than its neighbour, around one middle.
        let accuracy = cells[0].height / 10
        XCTAssertEqual(cells[0].midY, cells[1].midY, accuracy: accuracy, "Distance and Time are not in one row")
        XCTAssertEqual(cells[2].midY, cells[3].midY, accuracy: accuracy, "Speed and Calories are not in one row")
        XCTAssertGreaterThanOrEqual(cells[2].minY, cells[0].maxY, "The second row is not under the first")
        for cell in cells {
            XCTAssertTrue(screen.contains(cell), "A cell leaves the screen: \(cell)")
        }

        let back = app.buttons["Back"]
        XCTAssertTrue(back.isHittable, "Back cannot be pressed")
        XCTAssertGreaterThan(back.frame.minY, app.trackingMetricsCard.frame.maxY, "The card covers Back")
        assertPausedChipIsCentredClearOfBack(in: app)

        let (resume, stop) = (app.buttons["Resume"].frame, app.buttons["Stop"].frame)
        XCTAssertGreaterThanOrEqual(stop.minY, resume.maxY, "The buttons are not stacked")
        XCTAssertEqual(resume.width, screen.width - 2 * Self.sideMargin, accuracy: 1)
        XCTAssertEqual(stop.width, resume.width, accuracy: 1)
        XCTAssertEqual(stop.maxY, screen.maxY - Self.bottomMargin, accuracy: 1, "The controls' bottom margin")
        XCTAssertGreaterThan(
            resume.minY, app.staticTexts["Paused"].frame.maxY, "The controls cover the chip"
        )
        app.assertTrackingLogoIsAbove(resume, state: "paused, largest text")
    }

    /// Distance, Time, Avg. Speed and Calories, each one element with its value.
    @MainActor
    private func metricCells(in app: XCUIApplication) -> [CGRect] {
        ["Distance", "Time", "Avg. Speed", "Calories"].map { name in
            let cell = app.trackingMetricsCard.descendants(matching: .any)
                .matching(NSPredicate(format: "label BEGINSWITH %@ AND label MATCHES '.*[0-9].*'", name)).firstMatch
            XCTAssertTrue(cell.exists, "No \(name) cell in the card")
            return cell.frame
        }
    }

    @MainActor
    private func assertPausedChipIsCentredClearOfBack(in app: XCUIApplication) {
        let chip = app.staticTexts["Paused"]
        XCTAssertTrue(chip.exists, "No chip on a paused session")
        XCTAssertEqual(chip.frame.midX, app.frame.midX, accuracy: 1, "The chip is not centred")
        XCTAssertGreaterThan(chip.frame.minY, app.trackingMetricsCard.frame.maxY, "The chip is not under the card")
        XCTAssertGreaterThan(chip.frame.minX, app.buttons["Back"].frame.maxX, "The chip covers Back")
    }
}
