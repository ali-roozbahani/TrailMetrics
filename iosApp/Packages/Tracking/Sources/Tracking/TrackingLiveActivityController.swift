//
//  TrackingLiveActivityController.swift
//  Tracking
//
//  Owns the Live Activity's lifecycle (request/update/end) and the Darwin
//  notification observer of the widget's old Stop path (a leftover until the
//  queued removal). Kept out of TrackingViewModel so that class stays focused
//  on tracking state itself.
//

import Foundation

@MainActor
final class TrackingLiveActivityController {
    // The id of the Activity this controller requested. Every other Activity of the attributes type is an
    // orphan of a killed process: `start` and `end` end those too.
    private var ownActivityID: String?
    private let client: LiveActivityClient
    private let onStopRequested: () -> Void
    private let now: () -> Date
    private let uptime: () -> ContinuousClock.Instant

    // Monotonic time of the last `Activity.update()` call actually dispatched, used
    // by `update(...)`'s rate limit below (never the wall clock: a system time set back
    // would drop every update until the wall clock caught up). `nil` means "no update
    // sent yet this session" — reset in `start(activityType:)` so the very next
    // `update(...)` call (the first one of a new session) is never throttled.
    private var lastUpdateUptime: ContinuousClock.Instant?
    private var lastUpdateWasPaused = false
    /// The state last sent to the Activity: the heartbeat sends it again, unchanged, so the timer's anchor
    /// does not move.
    private var lastSentState: TrackingActivityAttributes.ContentState?
    private var heartbeatTask: Task<Void, Never>?
    private let heartbeatSleep: @Sendable (Duration) async throws -> Void

    init(
        client: LiveActivityClient = ActivityKitLiveActivityClient(),
        now: @escaping () -> Date = Date.init,
        uptime: @escaping () -> ContinuousClock.Instant = { ContinuousClock.now },
        heartbeatSleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        onStopRequested: @escaping () -> Void
    ) {
        self.client = client
        self.now = now
        self.uptime = uptime
        self.heartbeatSleep = heartbeatSleep
        self.onStopRequested = onStopRequested
        registerStopNotificationObserver()
    }

    deinit {
        unregisterStopNotificationObserver()
    }

    /// Starts the session's Live Activity and ends every other one the system holds for the app (the one of
    /// a killed process after a restore). The existing ids are read before the request, so the new Activity
    /// is never among those ended.
    func start(activityType: String) {
        if let ownActivityID, client.existingIDs.contains(ownActivityID) { return }
        guard client.areActivitiesEnabled else { return }

        let orphanIDs = client.existingIDs
        let initialState = contentState(
            distanceMeters: 0, elapsedMillis: 0, currentSpeedMetersPerSecond: nil, isPaused: false
        )
        ownActivityID = client.request(
            activityType: activityType,
            state: initialState,
            staleDate: staleDate(isPaused: false)
        )
        lastUpdateUptime = nil
        lastUpdateWasPaused = false
        lastSentState = initialState
        startHeartbeat()

        Task { [client] in
            for id in orphanIDs {
                await client.end(id: id, finalState: nil, dismissal: .immediate)
            }
        }
    }

    // ActivityKit documents a Live Activity update budget of roughly once per
    // second; TrackingViewModel calls this on every location-driven state
    // emission (which can arrive several times a second), and bursting past
    // that budget has been observed to get the whole process SIGKILLed
    // ("Updating content for activity <id>" logged many times in rapid
    // succession, immediately followed by "Debug session ended with code 9:
    // killed"). Rather than have TrackingViewModel throttle its own calls,
    // this silently drops any `update(...)` that arrives sooner than
    // `minimumUpdateInterval` after the last one actually sent — the caller
    // can keep calling on every emission with no awareness of this limit.
    // `lastUpdateUptime` starts `nil` each session (reset in `start(activityType:)`),
    // so the first update after a Start is always sent regardless of timing;
    // `end(...)` doesn't go through this method at all, so it's never throttled.
    private static let minimumUpdateInterval: Duration = .seconds(1)

    /// How long a sent state counts as current while Tracking. The system marks the Activity stale after it, and
    /// the widget then hides the time and the metrics and says that tracking stopped, until the next update. A
    /// live app sends one at least every `heartbeatInterval` (the heartbeat, below), so only a process that is
    /// gone (killed, or suspended) lets it pass: the shortest window that never marks a live app as stale is
    /// the heartbeat plus the delays of a process in the background (owner decision of 2026-11-28: seconds,
    /// not minutes; the floor is measured on a device, the PR of this change says how).
    static let staleInterval: TimeInterval = 5

    /// While Tracking, the last state is sent again this often with a fresh stale date, also with no new fix
    /// (standing still, no signal). It runs in the process that background location already keeps running, so
    /// it adds no wake-up. Above `minimumUpdateInterval`, so it never meets the throttle's budget.
    static let heartbeatInterval: Duration = .seconds(2)

    func update(distanceMeters: Double, elapsedMillis: Int64, currentSpeedMetersPerSecond: Double?, isPaused: Bool) {
        guard let ownActivityID else { return }

        let sentAt = uptime()
        // A change between Running and Paused is sent at once: the timer would otherwise keep running (or
        // stay held) on the lock screen until the next update, and a paused session sends none.
        let isTransition = isPaused != lastUpdateWasPaused
        if !isTransition, let lastUpdateUptime, sentAt - lastUpdateUptime < Self.minimumUpdateInterval {
            return
        }
        lastUpdateUptime = sentAt
        lastUpdateWasPaused = isPaused

        let state = contentState(
            distanceMeters: distanceMeters,
            elapsedMillis: elapsedMillis,
            currentSpeedMetersPerSecond: currentSpeedMetersPerSecond,
            isPaused: isPaused
        )
        lastSentState = state
        if isPaused { stopHeartbeat() } else { startHeartbeat() }
        // Read at the send, not when the Task runs: a Pause clears the date (nil), a fix renews it from now.
        let staleDate = staleDate(isPaused: isPaused)

        Task { [client] in
            await client.update(id: ownActivityID, state: state, staleDate: staleDate)
        }
    }

    /// One heartbeat: while Tracking, the last state again with a fresh stale date. Skipped while Paused, with
    /// no Activity, or right after an update of a fix (which carried a fresh stale date itself).
    func sendHeartbeat() {
        guard let ownActivityID, let lastSentState, !lastUpdateWasPaused else { return }
        let sentAt = uptime()
        if let lastUpdateUptime, sentAt - lastUpdateUptime < Self.minimumUpdateInterval { return }
        lastUpdateUptime = sentAt
        let staleDate = staleDate(isPaused: false)
        Task { [client] in
            await client.update(id: ownActivityID, state: lastSentState, staleDate: staleDate)
        }
    }

    private func startHeartbeat() {
        guard heartbeatTask == nil else { return }
        heartbeatTask = Task { [weak self, heartbeatSleep] in
            while !Task.isCancelled {
                do {
                    try await heartbeatSleep(Self.heartbeatInterval)
                } catch {
                    return  // Cancelled: Paused or ended.
                }
                guard let self else { return }
                self.sendHeartbeat()
            }
        }
    }

    private func stopHeartbeat() {
        heartbeatTask?.cancel()
        heartbeatTask = nil
    }

    /// The timer is anchored to a date, so the system draws the elapsed time on its own: the start is now
    /// minus the elapsed time, and while paused the timer is held at now.
    private func contentState(
        distanceMeters: Double,
        elapsedMillis: Int64,
        currentSpeedMetersPerSecond: Double?,
        isPaused: Bool
    ) -> TrackingActivityAttributes.ContentState {
        let reference = now()
        return TrackingActivityAttributes.ContentState(
            distanceMeters: distanceMeters,
            currentSpeedMetersPerSecond: currentSpeedMetersPerSecond,
            timerStart: reference.addingTimeInterval(-Double(elapsedMillis) / 1000),
            pausedAt: isPaused ? reference : nil
        )
    }

    /// While running, the heartbeat sends an update at least every `heartbeatInterval`, so one that stops for
    /// `staleInterval` means the process is gone. A paused session has none: a backgrounded app that records
    /// nothing is suspended by the system (no location updates keep it running), so a stale date would mark a
    /// live paused session stale; and a paused Activity shows the same, process alive or not (a held timer, and
    /// the app offers Resume when opened).
    private func staleDate(isPaused: Bool) -> Date? {
        isPaused ? nil : now().addingTimeInterval(Self.staleInterval)
    }

    // Called once, from onStopClicked() — after `trackingState` has already
    // advanced to `.finished` — with that state's final metrics, so the Live
    // Activity's last-shown content reflects the session's actual totals.
    func end(distanceMeters: Double, elapsedMillis: Int64, currentSpeedMetersPerSecond: Double?) {
        stopHeartbeat()
        let ownID = ownActivityID
        ownActivityID = nil
        let ids = client.existingIDs

        let finalState = contentState(
            distanceMeters: distanceMeters,
            elapsedMillis: elapsedMillis,
            currentSpeedMetersPerSecond: currentSpeedMetersPerSecond,
            isPaused: true
        )

        // This controller's Activity keeps the final totals for a few seconds; any other one (an orphan of
        // a killed process) goes at once.
        Task { [client] in
            for id in ids {
                if id == ownID {
                    await client.end(
                        id: id,
                        finalState: finalState,
                        dismissal: .afterDelay(Self.dismissalDelaySeconds)
                    )
                } else {
                    await client.end(id: id, finalState: nil, dismissal: .immediate)
                }
            }
        }
    }

    private static let dismissalDelaySeconds: TimeInterval = 5

    // MARK: - Stop notification (from the Live Activity's Stop button)

    // A leftover of the old Stop path: the widget extension's copy of StopTrackingIntent posted a Darwin
    // notification that this observer turned into a stop while this process was alive. The system now runs
    // the app target's StopTrackingIntent in the app's process, which discards through
    // `TrackingSessionManager.discardLiveOrStored()`; this observer stays until the queue entry
    // ios-stop-darwin-notification-removal (registered in init, unregistered in deinit).
    private func registerStopNotificationObserver() {
        let observer = Unmanaged.passUnretained(self).toOpaque()
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            observer,
            { _, observer, _, _, _ in
                guard let observer else { return }
                let controller = Unmanaged<TrackingLiveActivityController>.fromOpaque(observer).takeUnretainedValue()
                Task { @MainActor in
                    controller.onStopRequested()
                }
            },
            TrackingLiveActivityConstants.stopNotificationName as CFString,
            nil,
            .deliverImmediately
        )
    }

    // `nonisolated` so it can run synchronously from `deinit` (deinit on a
    // @MainActor class runs nonisolated) — it only touches a raw pointer to
    // `self` and a system notification center, not any actor-isolated state.
    nonisolated private func unregisterStopNotificationObserver() {
        CFNotificationCenterRemoveObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            Unmanaged.passUnretained(self).toOpaque(),
            CFNotificationName(TrackingLiveActivityConstants.stopNotificationName as CFString),
            nil
        )
    }
}
