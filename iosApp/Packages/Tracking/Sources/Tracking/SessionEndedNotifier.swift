//
//  SessionEndedNotifier.swift
//  Tracking
//
//  The app-scope collector of the manager's "the session ended by itself" event: it posts one local notification
//  per event, and removes it when the state leaves Finished. Not per screen: the event goes to one collector, and the
//  screen may be gone (a locked app) when the route ends. The app starts it once, after Koin starts.
//

import Foundation
import os
import SharedKit
import UIKit

private let notifierLogger = Logger(subsystem: "dev.roozbahani.trailmetrics.tracking", category: "SessionEndedNotifier")

/// A UIKit background task: keeps a locked app from being suspended before the post. Behind a protocol so a test
/// needs no UIApplication.
@MainActor
protocol BackgroundTaskClient {
    func begin() -> Int
    func end(_ identifier: Int)
}

@MainActor
struct UIApplicationBackgroundTaskClient: BackgroundTaskClient {
    func begin() -> Int {
        UIApplication.shared.beginBackgroundTask(withName: "session-ended-notification").rawValue
    }

    func end(_ identifier: Int) {
        UIApplication.shared.endBackgroundTask(UIBackgroundTaskIdentifier(rawValue: identifier))
    }
}

/// How the last post of the session-ended notification ended.
public enum SessionEndedPostOutcome: Equatable, Sendable {
    case posted
    case notAuthorized
    case failed
}

@MainActor
public final class SessionEndedNotifier: ObservableObject {
    /// The outcome of the last post, nil before the first one: the app can act on `.failed` and `.notAuthorized`.
    @Published public private(set) var lastPostOutcome: SessionEndedPostOutcome?

    /// The notification's identifier: one per session end, replaced by the next, removed with `removeDelivered`.
    public static let notificationIdentifier = "session-ended-by-itself"

    private let trackingSessionManager: TrackingSessionManager
    private let notificationCenter: any NotificationCenterClient
    private let backgroundTasks: any BackgroundTaskClient
    private var tasks: [Task<Void, Never>] = []

    public convenience init(
        trackingSessionManager: TrackingSessionManager = KoinHelper().trackingSessionManager(),
        notificationCenter: any NotificationCenterClient = UserNotificationCenterClient()
    ) {
        self.init(
            trackingSessionManager: trackingSessionManager,
            notificationCenter: notificationCenter,
            backgroundTasks: UIApplicationBackgroundTaskClient()
        )
    }

    init(
        trackingSessionManager: TrackingSessionManager,
        notificationCenter: any NotificationCenterClient,
        backgroundTasks: any BackgroundTaskClient
    ) {
        self.trackingSessionManager = trackingSessionManager
        self.notificationCenter = notificationCenter
        self.backgroundTasks = backgroundTasks
    }

    deinit {
        tasks.forEach { $0.cancel() }
    }

    /// Starts collecting; a second call does nothing, so there is one collection per instance.
    public func start() {
        guard tasks.isEmpty else { return }
        tasks.append(Task { [weak self] in
            guard let flow = self?.trackingSessionManager.sessionsEndedByItself else { return }
            for await event in flow {
                guard let self else { return }
                await self.post(distanceMeters: event.distanceMeters, elapsedMillis: event.elapsedMillis)
            }
        })
        tasks.append(Task { [weak self] in
            guard let flow = self?.trackingSessionManager.currentState else { return }
            var wasFinished = false
            for await state in flow {
                guard let self else { return }
                let isFinished = state is TrackingStateFinished
                // Only a Finished session that ends removes it: at launch the state is Idle, and a notification
                // kept from a process that died stays until it is tapped.
                if wasFinished && !isFinished {
                    self.notificationCenter.removeDelivered(identifiers: [Self.notificationIdentifier])
                }
                wasFinished = isFinished
            }
        })
    }

    private func post(distanceMeters: Double, elapsedMillis: Int64) async {
        let backgroundTask = backgroundTasks.begin()
        defer { backgroundTasks.end(backgroundTask) }
        guard await notificationCenter.authorizationStatus() == .authorized else {
            lastPostOutcome = .notAuthorized
            return
        }
        let distance = formatDistance(meters: distanceMeters)
        let time = formatElapsedTime(millis: elapsedMillis)
        do {
            try await notificationCenter.add(
                identifier: Self.notificationIdentifier,
                title: String(localized: "Route completed", bundle: .module),
                body: String(localized: "\(distance) in \(time). Tap to save it.", bundle: .module)
            )
            lastPostOutcome = .posted
        } catch {
            lastPostOutcome = .failed
            notifierLogger.error("The session-ended notification was not posted: \(error.localizedDescription)")
        }
    }
}
