//
//  ResumeTrackingIntent.swift
//  TrailMetrics
//

import AppIntents
import Tracking

/// The Live Activity's Resume button, as the system runs it: in the app's process, the running one or one it launches
/// for the intent, and without bringing the app to the front, also with the phone locked. How the two copies of an
/// intent work together and who sets the manager: `StopTrackingIntent`. Keep the name, `title`, `description` and
/// `supportedModes` the same as the widget's.
struct ResumeTrackingIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Resume Tracking"
    static var description = IntentDescription("Resumes the current TrailMetrics tracking session.")
    static var isDiscoverable = false
    static var supportedModes: IntentModes { .background }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await resumeFromLiveActivity(trackingSessionManager: StopTrackingIntent.trackingSessionManager)
        return .result()
    }
}
