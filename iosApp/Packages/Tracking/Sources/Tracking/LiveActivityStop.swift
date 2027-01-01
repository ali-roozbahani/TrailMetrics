//
//  LiveActivityStop.swift
//  Tracking
//
//  What the Live Activity's Stop does, as the app target's StopTrackingIntent runs it: pause the session and ask with
//  the stop sheet, through the manager's stop request. Here, behind the `LiveActivityClient` seam, so its failure paths
//  are tested without ActivityKit; the intent only calls `stopFromLiveActivity(trackingSessionManager:)`.
//

import SharedKit

/// A button of the Live Activity could not run: the app's composition root had not set the manager when the intent
/// was performed. `TrailMetricsApp.init` always runs first, so this is not expected.
public enum LiveActivityButtonError: Error {
    case notStarted
}

/// Pauses the session, the live one or the stored one restored first, and opens the manager's stop request
/// (`requestStopLiveOrStored()`), which the Tracking screen shows as the stop sheet. Nothing is discarded, and the Live
/// Activity stays with the session: only the sheet's Save and Discard end it. With no session that can still be
/// answered for, every Live Activity of the app is left over from an ended process and is ended, so no timer goes on
/// ticking on the lock screen. A failed read of the stored session is thrown to the system; the session stays stored.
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
    _ = try await performFromLiveActivity(on: trackingSessionManager, client: client) { manager in
        try await manager.requestStopLiveOrStored()
    }
}

/// Runs `action` of a Live Activity button and returns the manager when a live session is held after it. Otherwise, and
/// when a failed read leaves none, the app's Live Activities are ended.
@MainActor
func performFromLiveActivity(
    on trackingSessionManager: TrackingSessionManager?,
    client: LiveActivityClient,
    action: (TrackingSessionManager) async throws -> Void
) async throws -> TrackingSessionManager? {
    guard let trackingSessionManager else {
        await endAllLiveActivities(client: client)
        throw LiveActivityButtonError.notStarted
    }
    do {
        try await action(trackingSessionManager)
    } catch {
        // The launch's own read may have restored the session all the same.
        if !trackingSessionManager.currentState.value.isLive { await endAllLiveActivities(client: client) }
        throw error
    }
    if trackingSessionManager.currentState.value.isLive { return trackingSessionManager }
    await endAllLiveActivities(client: client)
    return nil
}

extension TrackingState {
    /// Tracking or Paused: recording, or able to resume (a Finished session is over).
    var isLive: Bool {
        switch onEnum(of: self) {
        case .tracking, .paused: return true
        case .idle, .finished: return false
        }
    }
}
