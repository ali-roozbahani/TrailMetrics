//
//  ActivityMonthSectionTests.swift
//  HistoryTests
//
//  The month headers of the History list. The cases are Android's too.
//

@testable import History
import SharedKit
import XCTest

final class ActivityMonthSectionTests: XCTestCase {

    func test_twoActivitiesOfOneMonth_shareASection() throws {
        let activities = [try summary(id: 2, "2026-12-20T09:14:00Z"), try summary(id: 1, "2026-12-12T14:02:00Z")]

        let sections = activityMonthSections(of: activities, calendar: try calendar("UTC"))

        XCTAssertEqual(sections.map(\.activities), [activities])
        XCTAssertEqual(sections.map(\.monthStart), [try date("2026-12-01T00:00:00Z")])
    }

    func test_theSameMonthOfTwoYears_isTwoSections() throws {
        let activities = [try summary(id: 2, "2026-12-20T09:14:00Z"), try summary(id: 1, "2025-12-20T09:14:00Z")]

        let sections = activityMonthSections(of: activities, calendar: try calendar("UTC"))

        XCTAssertEqual(sections.map { $0.activities.map(\.id) }, [[2], [1]])
        XCTAssertEqual(Set(sections.map(\.id)).count, 2)
    }

    func test_lateOnTheLastDayOfAMonthInUTC_isTheNextMonthInAZoneAheadOfIt() throws {
        let activities = [try summary(id: 1, "2026-11-30T23:30:00Z")]

        let inUTC = activityMonthSections(of: activities, calendar: try calendar("UTC"))
        let inBerlin = activityMonthSections(of: activities, calendar: try calendar("Europe/Berlin"))

        XCTAssertEqual(inUTC.map(\.monthStart), [try date("2026-11-01T00:00:00Z")])
        XCTAssertEqual(inBerlin.map(\.monthStart), [try date("2026-11-30T23:00:00Z")])
    }

    func test_noActivity_isNoSection() throws {
        XCTAssertEqual(activityMonthSections(of: [], calendar: try calendar("UTC")), [])
    }

    func test_theOrderOfTheListIsKept() throws {
        let activities = [
            try summary(id: 4, "2026-12-20T09:14:00Z"), try summary(id: 3, "2026-12-12T14:02:00Z"),
            try summary(id: 2, "2026-11-27T18:40:00Z"), try summary(id: 1, "2026-11-15T08:55:00Z")
        ]

        let sections = activityMonthSections(of: activities, calendar: try calendar("UTC"))

        XCTAssertEqual(sections.map { $0.activities.map(\.id) }, [[4, 3], [2, 1]])
    }

    private func summary(id: Int64, _ startedAt: String) throws -> ActivitySummary {
        let startedAtEpochMillis = Int64(try date(startedAt).timeIntervalSince1970 * 1_000)
        return ActivityRecord.fixture(id: id, startedAtEpochMillis: startedAtEpochMillis).toSummary()
    }

    private func date(_ text: String) throws -> Date {
        try Date(text, strategy: .iso8601)
    }

    private func calendar(_ timeZone: String) throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: timeZone))
        return calendar
    }
}
