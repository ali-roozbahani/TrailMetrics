//
//  StopTrackingIntent.swift
//  TrackingWidgetExtension
//

import AppIntents
import Foundation

struct StopTrackingIntent: LiveActivityIntent {
    // `title` is a requirement of `AppIntent`: the system reads it, nothing in the code does (SwiftLint's analyzer
    // reports it as unused, 2026-11-19).
    static var title: LocalizedStringResource = "Stop Tracking"
    static var description = IntentDescription("Stops the current TrailMetrics tracking session.")

    // Exists only so the widget's `Button(intent:)` compiles (the extension does not link the app's
    // sources). The app target has a copy of this type with the same name, title and description
    // (`iosApp/TrailMetrics/StopTrackingIntent.swift`), so the system runs that copy, in the app's process,
    // also when the app was terminated (board record `ios-stop-intent-runs-in-the-app-process`); this
    // `perform()` is not the one that runs. The Darwin notification below, and the observer of it in
    // TrackingLiveActivityController, are left as they were.
    // swiftlint:disable:next async_without_await - `AppIntent.perform()` is `async throws`
    func perform() async throws -> some IntentResult {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName(TrackingLiveActivityConstants.stopNotificationName as CFString),
            nil,
            nil,
            true
        )
        return .result()
    }
}
