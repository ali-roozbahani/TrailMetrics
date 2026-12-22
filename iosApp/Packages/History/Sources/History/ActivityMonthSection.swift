//
//  ActivityMonthSection.swift
//  History
//
//  The months of the History list (design/history/spec.md#history.list), decided without a view so a package test can
//  check them. The same rule as Android's History list, on each platform's own calendar.
//

import Foundation
import SharedKit

/// The activities that started in one month of a calendar, in the order of the list they came from.
struct ActivityMonthSection: Identifiable, Equatable {
    /// The first instant of the month, in the time zone of the calendar that made the section.
    let monthStart: Date
    let activities: [ActivitySummary]

    var id: Date { monthStart }
}

/// One section per month that has an activity, in the order in which the months first appear in `activities`, so a
/// list that is newest first gives sections that are newest first. The month is the one of `calendar`,
/// its time zone included.
func activityMonthSections(of activities: [ActivitySummary], calendar: Calendar) -> [ActivityMonthSection] {
    var months: [Date] = []
    var activitiesByMonth: [Date: [ActivitySummary]] = [:]
    for activity in activities {
        let month = calendar.dateInterval(of: .month, for: activity.startedAtDate)?.start ?? activity.startedAtDate
        if activitiesByMonth[month] == nil { months.append(month) }
        activitiesByMonth[month, default: []].append(activity)
    }
    return months.map { ActivityMonthSection(monthStart: $0, activities: activitiesByMonth[$0] ?? []) }
}

extension ActivitySummary {
    var startedAtDate: Date { Date(epochMillis: startedAtEpochMillis) }
}

extension ActivityRecord {
    var startedAtDate: Date { Date(epochMillis: startedAtEpochMillis) }
}

private extension Date {
    init(epochMillis: Int64) {
        self.init(timeIntervalSince1970: Double(epochMillis) / 1_000)
    }
}
