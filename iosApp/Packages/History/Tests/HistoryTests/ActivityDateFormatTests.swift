//
//  ActivityDateFormatTests.swift
//  HistoryTests
//

@testable import History
import SharedKit
import XCTest

final class ActivityDateFormatTests: XCTestCase {

    func test_irishDates_haveTheDayBeforeTheMonth() throws {
        let format = try format(locale: "en_IE")

        XCTAssertEqual(try normalized(format.cardText(morning())), "Sun, 20 Dec · 9:14")
        XCTAssertEqual(try normalized(format.detailText(morning())), "Sun 20 Dec 2026 · 9:14")
        XCTAssertEqual(try format.monthText(morning()), "December 2026")
    }

    func test_americanDates_haveTheMonthBeforeTheDay() throws {
        let format = try format(locale: "en_US")

        XCTAssertEqual(try normalized(format.cardText(morning())), "Sun, Dec 20 · 9:14 AM")
        XCTAssertEqual(try normalized(format.detailText(morning())), "Sun, Dec 20, 2026 · 9:14 AM")
    }

    func test_theCalendarsTimeZone_decidesTheDay() throws {
        let format = try format(locale: "en_IE", timeZone: "Pacific/Auckland")

        XCTAssertEqual(try normalized(format.cardText(date("2026-12-31T23:30:00Z"))), "Fri, 1 Jan · 12:30")
        XCTAssertEqual(try format.monthText(date("2026-12-31T23:30:00Z")), "January 2027")
    }

    func test_activityTypes_haveTheirOwnNameAndIcon() {
        let types = [ActivityType.running, .cycling, .walking]

        XCTAssertEqual(types.map(\.displayName), ["Running", "Cycling", "Walking"])
        XCTAssertEqual(types.map(\.iconName), ["figure.run", "bicycle", "figure.walk"])
    }

    func test_recordAndSummary_startAtTheSameInstant() {
        let record = ActivityRecord.fixture(id: 1, startedAtEpochMillis: 1_500)

        XCTAssertEqual(record.startedAtDate, Date(timeIntervalSince1970: 1.5))
        XCTAssertEqual(record.toSummary().startedAtDate, record.startedAtDate)
    }

    private func morning() throws -> Date { try date("2026-12-20T09:14:00Z") }

    private func date(_ text: String) throws -> Date {
        try Date(text, strategy: .iso8601)
    }

    private func format(locale: String, timeZone: String = "UTC") throws -> ActivityDateFormat {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: timeZone))
        return ActivityDateFormat(locale: Locale(identifier: locale), calendar: calendar)
    }

    /// The system puts a narrow no-break space before AM and PM.
    private func normalized(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{202F}", with: " ")
    }
}
