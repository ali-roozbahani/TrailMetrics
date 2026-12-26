//
//  StopTrackingIntent.swift
//  TrailMetrics
//

import AppIntents
import SharedKit
import Tracking

/// The Live Activity's Stop button, as the system runs it. The widget extension has a type of the same name
/// (`iosApp/TrackingWidget/StopTrackingIntent.swift`) so its `Button(intent:)` compiles; with this copy in the
/// app target the system performs the intent in the app's process: the running one, or one it launches for
/// the intent when the app was terminated (#416). Keep the
/// name, `title`, `description` and `supportedModes` the same as the widget's.
///
/// The manager: a process the system launches for the intent still starts through `TrailMetricsApp`, whose `init`
/// starts Koin and sets [trackingSessionManager] before any intent is performed (`LiveActivityStopUITests`'
/// terminated case depends on it: the intent's process runs the scenario that `init` chooses). So the intent uses
/// the composition root's instance and never starts Koin. Not discoverable:
/// Shortcuts, Siri and Spotlight do not offer it; it is the Live Activity's button only.
struct StopTrackingIntent: LiveActivityIntent {
    // `title` is a requirement of `AppIntent`: the system reads it, nothing in the code does.
    static var title: LocalizedStringResource = "Stop Tracking"
    static var description = IntentDescription("Stops the current TrailMetrics tracking session.")
    static var isDiscoverable = false
    /// The system brings the app to the front, launching it when it was terminated, and performs the intent there:
    /// the stop sheet needs the user's answer (`LiveActivityStopUITests` shows both cases).
    static var supportedModes: IntentModes { .foreground(.immediate) }

    /// The composition root's manager, set by `TrailMetricsApp.init` (main actor) before any intent is performed.
    @MainActor static var trackingSessionManager: TrackingSessionManager?

    /// The Live Activity's Stop: pauses the session (the live one, or the stored one restored first) and opens the
    /// manager's stop request, which the Tracking screen shows as the stop sheet
    /// (`stopFromLiveActivity(trackingSessionManager:)` in the Tracking package). A failure is thrown to the system.
    @MainActor
    func perform() async throws -> some IntentResult {
        try await stopFromLiveActivity(trackingSessionManager: Self.trackingSessionManager)
        return .result()
    }
}
