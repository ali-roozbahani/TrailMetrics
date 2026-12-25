//
//  SessionEndedNotifier.swift
//  Tracking
//
//  The app-scope collector of the manager's "the session ended by itself" event: it posts one local notification
//  per event, and removes it when the state leaves Finished. Not per screen: the event goes to one collector, and the
//  screen may be gone (a locked app) when the route ends. The app starts it once, after Koin starts.
//

import DesignSystem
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

/// The identifiers of the background tasks still running: an identifier ends once, so the expiration handler and the
/// `defer` of the post cannot both end the same task.
@MainActor
final class ActiveBackgroundTasks {
    private var identifiers: Set<Int> = []

    func insert(_ identifier: Int) {
        identifiers.insert(identifier)
    }

    /// True when the identifier was active: only then does the caller end the task.
    func remove(_ identifier: Int) -> Bool {
        identifiers.remove(identifier) != nil
    }
}

@MainActor
private final class BackgroundTaskIdentifierBox {
    var identifier: Int?
}

@MainActor
struct UIApplicationBackgroundTaskClient: BackgroundTaskClient {
    private let active = ActiveBackgroundTasks()

    func begin() -> Int {
        let box = BackgroundTaskIdentifierBox()
        // The system expires the task after a while: an app that does not end it then is terminated.
        let name = "session-ended-notification"
        let identifier = UIApplication.shared.beginBackgroundTask(withName: name) { [self, box] in
            if let identifier = box.identifier {
                end(identifier)
            }
        }.rawValue
        box.identifier = identifier
        active.insert(identifier)
        return identifier
    }

    func end(_ identifier: Int) {
        guard active.remove(identifier) else { return }
        UIApplication.shared.endBackgroundTask(UIBackgroundTaskIdentifier(rawValue: identifier))
    }
}

public enum SessionEndedPostOutcome: Equatable, Sendable {
    case posted
    case notAuthorized
    case failed
}

@MainActor
public final class SessionEndedNotifier: ObservableObject {
    /// The outcome of the last post, nil before the first one. No screen shows it (owner decision of 2026-12-03,
    /// `tm-robustness` "Known deviations"); a `.failed` post is also logged at error level.
    @Published public private(set) var lastPostOutcome: SessionEndedPostOutcome?

    /// The notification's identifier: one per session end, replaced by the next, removed with `removeDelivered`.
    public static let notificationIdentifier = "session-ended-by-itself"

    private let trackingSessionManager: TrackingSessionManager
    private let notificationCenter: any NotificationCenterClient
    private let backgroundTasks: any BackgroundTaskClient
    /// The locale the body's metrics are formatted for, read at each post: a notifier has no view, so it takes the
    /// locale current at the time it posts (a change of region since the app started included). Tests fix it.
    private let locale: () -> Locale
    private var eventTask: Task<Void, Never>?
    private var stateTask: Task<Void, Never>?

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
        backgroundTasks: any BackgroundTaskClient,
        locale: @escaping () -> Locale = { .current }
    ) {
        self.trackingSessionManager = trackingSessionManager
        self.notificationCenter = notificationCenter
        self.backgroundTasks = backgroundTasks
        self.locale = locale
    }

    deinit {
        eventTask?.cancel()
        stateTask?.cancel()
    }

    /// Starts collecting; a second call does nothing, so there is one collection per instance.
    public func start() {
        guard eventTask == nil else { return }
        eventTask = Task { [weak self] in
            guard let flow = self?.trackingSessionManager.sessionsEndedByItself else { return }
            for await event in flow {
                guard let self else { return }
                await self.post(event)
            }
        }
        // At launch the state is Idle, and a notification kept from a process that died stays until it is tapped.
        watchState(wasFinished: false)
    }

    /// Removes the notification when the state leaves Finished; `wasFinished` says whether it counts as Finished
    /// before the first value. Replaces the watch that runs, so there is one at a time.
    private func watchState(wasFinished: Bool) {
        stateTask?.cancel()
        stateTask = Task { [weak self] in
            guard let flow = self?.trackingSessionManager.currentState else { return }
            var wasFinished = wasFinished
            for await state in flow {
                guard let self, !Task.isCancelled else { return }
                let isFinished = state is TrackingStateFinished
                if wasFinished && !isFinished {
                    self.notificationCenter.removeDelivered(identifiers: [Self.notificationIdentifier])
                }
                wasFinished = isFinished
            }
        }
    }

    private func post(_ event: SessionEndedByItself) async {
        let backgroundTask = backgroundTasks.begin()
        defer { backgroundTasks.end(backgroundTask) }
        let status = await notificationCenter.authorizationStatus()
        // Re-read after the await, on the main actor, as the Android notifier does under its lock: a session that
        // left Finished meanwhile (Finish saved it, a discard, another session's Finished) gets no post and no
        // outcome; its removal has already run, so a post now would stay.
        guard isStillFinished(as: event) else { return }
        guard status == .authorized else {
            lastPostOutcome = .notAuthorized
            return
        }
        let format = MetricsFormat(locale: locale())
        let distance = format.distance(meters: event.distanceMeters)
        let time = format.elapsedTime(milliseconds: event.elapsedMillis)
        do {
            try await notificationCenter.add(
                identifier: Self.notificationIdentifier,
                title: String(localized: "Route completed", bundle: .module),
                body: String(localized: "\(distance) in \(time). Tap to save it.", bundle: .module)
            )
            lastPostOutcome = .posted
            // The session can have left Finished during the `add`, and the running watch can have missed Finished
            // altogether: `currentState` keeps only its latest value. A new watch gets the current state first, so
            // it sees that the session has left, now or later.
            watchState(wasFinished: true)
        } catch {
            lastPostOutcome = .failed
            notifierLogger.error("The session-ended notification was not posted: \(logName(of: error))")
        }
    }

    /// Whether the manager still holds the Finished state the event's session ended in (Kotlin `equals`).
    private func isStillFinished(as event: SessionEndedByItself) -> Bool {
        event.finishedState.isEqual(trackingSessionManager.currentState.value)
    }
}
