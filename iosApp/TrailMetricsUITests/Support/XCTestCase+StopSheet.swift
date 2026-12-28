//
//  XCTestCase+StopSheet.swift
//  TrailMetricsUITests
//

import XCTest

extension XCTestCase {
    @MainActor
    func expectToGo(_ element: XCUIElement, _ message: String) {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 10), .completed, message)
    }

    /// Closes the stop sheet without an answer.
    @MainActor
    func swipeStopSheetDown(in app: XCUIApplication) {
        let title = app.staticTexts["Stop tracking?"]
        title.swipeDown(velocity: .fast)
        expectToGo(title, "The stop sheet is still shown")
    }
}
