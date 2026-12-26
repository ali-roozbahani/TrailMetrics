//
//  StopTrackingIntent.swift
//  TrackingWidgetExtension
//

import AppIntents

struct StopTrackingIntent: LiveActivityIntent {
    // `title` is a requirement of `AppIntent`: the system reads it, nothing in the code does (SwiftLint's analyzer
    // reports it as unused, 2026-11-19).
    static var title: LocalizedStringResource = "Stop Tracking"
    static var description = IntentDescription("Stops the current TrailMetrics tracking session.")
    // As the app's copy: the app comes to the front for the stop sheet.
    static var supportedModes: IntentModes { .foreground(.immediate) }

    // Exists only so the widget's `Button(intent:)` compiles (the extension does not link the app's
    // sources). The app target has a copy of this type with the same name, title, description and modes
    // (`iosApp/TrailMetrics/StopTrackingIntent.swift`), so the system runs that copy, in the app's process,
    // also when the app was terminated (#416; the owner's device check of 2026-11-29). This `perform()` is
    // not the one that runs, so it does nothing.
    // swiftlint:disable:next async_without_await - `AppIntent.perform()` is `async throws`
    func perform() async throws -> some IntentResult {
        .result()
    }
}
