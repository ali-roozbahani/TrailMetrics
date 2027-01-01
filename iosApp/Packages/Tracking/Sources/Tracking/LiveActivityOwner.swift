//
//  LiveActivityOwner.swift
//  Tracking
//
//  Who keeps the Live Activity up to date. The Tracking screen does while it is open. A process the system launched for
//  a button of the Live Activity has no screen, so there `LiveActivityWithoutScreen` does until one opens.
//

import SharedKit

/// A Tracking screen's model, which updates the Live Activity of the session it shows.
@MainActor
protocol LiveActivityScreen: AnyObject {
    /// Takes over the session's state as it is now and returns once the Live Activity shows it.
    func showSessionInLiveActivity() async
}

/// Exactly one of the two updates the Live Activity: two would overwrite each other's states.
@MainActor
final class LiveActivityOwner {
    static let shared = LiveActivityOwner()

    private weak var screen: (any LiveActivityScreen)?
    private(set) var withoutScreen: LiveActivityWithoutScreen?

    nonisolated init() {}

    /// Returns whether a session without a screen had a Live Activity until now, which `screen` takes over.
    func screenOpened(_ screen: any LiveActivityScreen) -> Bool {
        defer { withoutScreen = nil }
        self.screen = screen
        return withoutScreen != nil
    }

    /// Returns once the Live Activity shows the session of `manager` as it is now.
    func showSession(of manager: TrackingSessionManager, client: LiveActivityClient) async {
        if let screen {
            await screen.showSessionInLiveActivity()
            return
        }
        let updater = withoutScreen ?? LiveActivityWithoutScreen(trackingSessionManager: manager, client: client)
        withoutScreen = updater
        await updater.showSession()
    }
}

/// Updates the Live Activity from the manager's state, for a session with no Tracking screen in this process.
@MainActor
final class LiveActivityWithoutScreen {
    private let trackingSessionManager: TrackingSessionManager
    private let controller: TrackingLiveActivityController
    private var observation: Task<Void, Never>?
    private var hasEnded = false

    init(trackingSessionManager: TrackingSessionManager, client: LiveActivityClient) {
        self.trackingSessionManager = trackingSessionManager
        controller = TrackingLiveActivityController(client: client)
        controller.takeOverExistingActivity()
        observation = Task { [weak self] in
            for await _ in trackingSessionManager.currentState {
                // `for await` can resume off the main actor (`tm-ios`, "SKIE interop from Swift").
                await MainActor.run { [weak self] in self?.showCurrentState() }
            }
        }
    }

    deinit {
        observation?.cancel()
    }

    func showSession() async {
        showCurrentState()
        await controller.sendsAreDone()
    }

    /// The state of now and not the one the observation was sent: that can be older than what a button has shown.
    private func showCurrentState() {
        let state = trackingSessionManager.currentState.value
        if state.isLive {
            hasEnded = false
            controller.show(state)
        } else if !hasEnded {
            hasEnded = true
            controller.end(with: state)
        }
    }
}

extension TrackingLiveActivityController {
    /// Shows a live session's numbers by `domain`'s rules, the ones the Tracking screen shows; does nothing for any
    /// other state.
    func show(_ state: TrackingState) {
        guard state.isLive, let metrics = state.sessionMetrics() else { return }
        let isWaiting = state.isWaitingForFirstFix()
        update(
            distanceMeters: metrics.distanceMeters,
            elapsedMillis: metrics.elapsedMillis,
            // Every number is a zero before the first fix (design/notification/spec.md, notification.waiting).
            speedMetersPerSecond: isWaiting ? 0 : state.shownSpeedMetersPerSecond,
            isPaused: state is TrackingStatePaused,
            isWaitingForFirstFix: isWaiting
        )
    }

    /// Ends the Live Activity with the totals of `state`.
    func end(with state: TrackingState) {
        let metrics = state.sessionMetrics()
        end(
            distanceMeters: metrics?.distanceMeters ?? 0,
            elapsedMillis: metrics?.elapsedMillis ?? 0,
            speedMetersPerSecond: state.shownSpeedMetersPerSecond
        )
    }
}

private extension TrackingState {
    var shownSpeedMetersPerSecond: Double? {
        shownSpeed()?.metersPerSecond.map { Double(truncating: $0) }
    }
}
