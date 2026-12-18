//
//  EstimatedTimeFormatTests.swift
//  RouteTests
//
//  The text of the routed panel's estimated time (design/route/spec.md#route.routed, epic route-redesign D1).
//

import Foundation
@testable import Route
import XCTest

final class EstimatedTimeFormatTests: XCTestCase {

    private let locale = Locale(identifier: "en_US")

    func test_underAnHour_showsMinutes() {
        XCTAssertEqual(EstimatedTimeFormat.text(minutes: 25, locale: locale), "≈ 25 min")
        XCTAssertEqual(EstimatedTimeFormat.text(minutes: 1, locale: locale), "≈ 1 min")
        XCTAssertEqual(EstimatedTimeFormat.text(minutes: 59, locale: locale), "≈ 59 min")
    }

    func test_fromAnHour_showsHoursAndMinutes() {
        XCTAssertEqual(EstimatedTimeFormat.text(minutes: 70, locale: locale), "≈ 1 h 10 min")
        XCTAssertEqual(EstimatedTimeFormat.text(minutes: 61, locale: locale), "≈ 1 h 1 min")
        XCTAssertEqual(EstimatedTimeFormat.text(minutes: 179, locale: locale), "≈ 2 h 59 min")
    }

    func test_wholeHours_showHoursOnly() {
        XCTAssertEqual(EstimatedTimeFormat.text(minutes: 60, locale: locale), "≈ 1 h")
        XCTAssertEqual(EstimatedTimeFormat.text(minutes: 120, locale: locale), "≈ 2 h")
    }

    func test_belowTheRulesMinimum_showsOneMinute() {
        XCTAssertEqual(EstimatedTimeFormat.text(minutes: 0, locale: locale), "≈ 1 min")
        XCTAssertEqual(EstimatedTimeFormat.text(minutes: -5, locale: locale), "≈ 1 min")
    }
}
