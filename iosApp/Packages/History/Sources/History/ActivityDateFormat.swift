//
//  ActivityDateFormat.swift
//  History
//

import Foundation

/// The dates of History and Detail for one locale and one calendar (its time zone included). The order of the parts is
/// the locale's own: "Sun, 20 Dec · 9:14" in Ireland, "Sun, Dec 20 · 9:14 AM" in the US.
struct ActivityDateFormat {
    let locale: Locale
    let calendar: Calendar

    /// The card's date: no year, the month header above it has it.
    func cardText(_ date: Date) -> String {
        joined(date, day: style.weekday(.abbreviated).day().month(.abbreviated))
    }

    /// Detail's date, with the year.
    func detailText(_ date: Date) -> String {
        joined(date, day: style.weekday(.abbreviated).day().month(.abbreviated).year())
    }

    /// The header of a month: "December 2026".
    func monthText(_ date: Date) -> String {
        date.formatted(style.month(.wide).year())
    }

    private var style: Date.FormatStyle {
        Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
    }

    private func joined(_ date: Date, day: Date.FormatStyle) -> String {
        let time = Date.FormatStyle(
            date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone
        )
        return String(
            localized: "activity_date_time \(date.formatted(day)) \(date.formatted(time))", bundle: .module
        )
    }
}
