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
/// the intent when the app was terminated (board record `ios-stop-intent-runs-in-the-app-process`). Keep the
/// name, `title` and `description` the same as the widget's.
///
/// Koin: a process the system launches for the intent still starts through `TrailMetricsApp`, whose `init`
/// starts Koin before any intent is performed, so `KoinHelper` resolves here in both cases and Koin is never
/// started a second time. Such a launch has no launch arguments, so in a `Debug-UITest` build it runs the
/// production bindings, not a UI-test scenario's fakes.
struct StopTrackingIntent: LiveActivityIntent {
    // `title` is a requirement of `AppIntent`: the system reads it, nothing in the code does.
    static var title: LocalizedStringResource = "Stop Tracking"
    static var description = IntentDescription("Stops the current TrailMetrics tracking session.")

    /// Stops and saves the session (the live one, or the stored one restored first), then ends every Live
    /// Activity of the app, also when the save failed: a failed save must not leave a timer ticking on the
    /// lock screen. That failure is then thrown to the system; the session stays in the store as it was,
    /// and the next launch offers it.
    @MainActor
    func perform() async throws -> some IntentResult {
        let stopFailure: Error?
        do {
            _ = try await KoinHelper().trackingSessionManager().stopAndSave()
            stopFailure = nil
        } catch {
            stopFailure = error
        }
        await endOrphanedLiveActivities()
        if let stopFailure { throw stopFailure }
        return .result()
    }
}
