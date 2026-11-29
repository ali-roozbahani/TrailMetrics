//
//  LiveActivityStop.swift
//  Tracking
//
//  What the Live Activity's Stop does, as the app target's StopTrackingIntent runs it: discard the session, then
//  end the Live Activities. Here, behind the `LiveActivityClient` seam, so its failure paths are tested without
//  ActivityKit; the intent only calls `stopFromLiveActivity(trackingSessionManager:)`.
//

import SharedKit

/// The Live Activity's Stop could not run: the app's composition root had not set the manager when the intent
/// was performed. `TrailMetricsApp.init` always runs first, so this is not expected.
public enum StopTrackingIntentError: Error {
    case notStarted
}

/// Discards the session as the in-app Stop does (owner decision of 2026-11-28: nothing is saved, no Finish card),
/// the live one or the stored one restored first (`TrackingSessionManager.discardLiveOrStored()`), then ends every
/// Live Activity of the app. A failed discard is thrown to the system, with the session left as it was in memory
/// and in the store (the next launch offers it). After a failure the Live Activities are ended unless this process
/// still records the session (owner decision of 2026-11-29): one that was Tracking or Paused here before the Stop
/// and still is keeps its Live Activity, since nothing would start a new one while the user goes on recording.
/// Otherwise (a process the system launched for the intent, which held nothing before it, or no manager) they are
/// ended: a failed discard must not leave a timer ticking on the lock screen.
@MainActor
public func stopFromLiveActivity(trackingSessionManager: TrackingSessionManager?) async throws {
    try await stopFromLiveActivity(
        trackingSessionManager: trackingSessionManager,
        client: ActivityKitLiveActivityClient()
    )
}

/// As `stopFromLiveActivity(trackingSessionManager:)`, through `client`.
@MainActor
func stopFromLiveActivity(trackingSessionManager: TrackingSessionManager?, client: LiveActivityClient) async throws {
    guard let trackingSessionManager else {
        await endAllLiveActivities(client: client)
        throw StopTrackingIntentError.notStarted
    }
    let wasLive = isLive(trackingSessionManager.currentState.value)
    do {
        try await trackingSessionManager.discardLiveOrStored()
    } catch {
        if !(wasLive && isLive(trackingSessionManager.currentState.value)) {
            await endAllLiveActivities(client: client)
        }
        throw error
    }
    await endAllLiveActivities(client: client)
}

/// Tracking or Paused: a session this process records, or can resume.
private func isLive(_ state: TrackingState) -> Bool {
    switch onEnum(of: state) {
    case .tracking, .paused: return true
    case .idle, .finished: return false
    }
}
