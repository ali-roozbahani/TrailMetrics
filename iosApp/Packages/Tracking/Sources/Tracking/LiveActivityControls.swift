//
//  LiveActivityControls.swift
//  Tracking
//
//  Pause and Resume of the Live Activity, as the app target's intents run them: in the app's process, without opening
//  the app. The session changes through the manager, and the Live Activity shows the change before the intent ends.
//

import SharedKit

/// Pauses a recording session; does nothing to any other. With no session in this process (the system launched it for
/// the button) the stored one is read, which comes back paused, so the Live Activity says so. Ends every Live Activity
/// when there is no session, and throws a failed read, as `stopFromLiveActivity(trackingSessionManager:)` does.
@MainActor
public func pauseFromLiveActivity(trackingSessionManager: TrackingSessionManager?) async throws {
    try await pauseFromLiveActivity(
        trackingSessionManager: trackingSessionManager,
        client: ActivityKitLiveActivityClient(),
        owner: .shared
    )
}

/// Resumes a paused session, the live one or the stored one restored first; does nothing to any other. Otherwise as
/// `pauseFromLiveActivity(trackingSessionManager:)`.
@MainActor
public func resumeFromLiveActivity(trackingSessionManager: TrackingSessionManager?) async throws {
    try await resumeFromLiveActivity(
        trackingSessionManager: trackingSessionManager,
        client: ActivityKitLiveActivityClient(),
        owner: .shared
    )
}

@MainActor
func pauseFromLiveActivity(
    trackingSessionManager: TrackingSessionManager?,
    client: LiveActivityClient,
    owner: LiveActivityOwner
) async throws {
    let manager = try await performFromLiveActivity(on: trackingSessionManager, client: client) { manager in
        if manager.currentState.value is TrackingStateIdle { _ = try await manager.restore() }
        manager.pauseFromNotification()
    }
    if let manager { await owner.showSession(of: manager, client: client) }
}

@MainActor
func resumeFromLiveActivity(
    trackingSessionManager: TrackingSessionManager?,
    client: LiveActivityClient,
    owner: LiveActivityOwner
) async throws {
    let manager = try await performFromLiveActivity(on: trackingSessionManager, client: client) { manager in
        try await manager.resumeLiveOrStoredFromNotification()
    }
    if let manager { await owner.showSession(of: manager, client: client) }
}
