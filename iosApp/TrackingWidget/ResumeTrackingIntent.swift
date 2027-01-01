//
//  ResumeTrackingIntent.swift
//  TrackingWidgetExtension
//

import AppIntents

/// Only for the widget's `Button(intent:)`: the system runs the app target's copy, as for `StopTrackingIntent`.
struct ResumeTrackingIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Resume Tracking"
    static var description = IntentDescription("Resumes the current TrailMetrics tracking session.")
    static var supportedModes: IntentModes { .background }

    // swiftlint:disable:next async_without_await - `AppIntent.perform()` is `async throws`
    func perform() async throws -> some IntentResult {
        .result()
    }
}
