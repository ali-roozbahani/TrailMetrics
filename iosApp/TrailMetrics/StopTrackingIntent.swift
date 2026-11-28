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

    /// The composition root's manager, set by `TrailMetricsApp.init` (main actor) before any intent is performed.
    @MainActor static var trackingSessionManager: TrackingSessionManager?

    /// Discards the session as the in-app Stop does (owner decision of 2026-11-28: Stop means "I give this
    /// tracking up"; nothing is saved and there is no Finish card): the live one, or the stored one restored
    /// first, through `TrackingSessionManager.discardLiveOrStored()`. A tracking screen that shows the session
    /// leaves for the Route screen (`TrackingViewModel.leaveAfterDiscardElsewhere`). Then it ends every Live
    /// Activity of the app, also when the discard failed: a failed discard must not leave a timer ticking on
    /// the lock screen. That failure is then thrown to the system; the session stays in the store as it was,
    /// and the next launch offers it.
    @MainActor
    func perform() async throws -> some IntentResult {
        let stopFailure: Error?
        do {
            guard let trackingSessionManager = Self.trackingSessionManager else {
                throw StopTrackingIntentError.notStarted
            }
            try await trackingSessionManager.discardLiveOrStored()
            stopFailure = nil
        } catch {
            stopFailure = error
        }
        await endAllLiveActivities()
        if let stopFailure { throw stopFailure }
        return .result()
    }
}

/// The app's composition root had not set the manager when the intent was performed; `TrailMetricsApp.init` always
/// runs first, so this is not expected. The Live Activity is still ended.
enum StopTrackingIntentError: Error {
    case notStarted
}
