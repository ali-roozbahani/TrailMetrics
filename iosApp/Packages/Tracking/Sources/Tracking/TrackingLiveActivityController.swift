//
//  TrackingLiveActivityController.swift
//  Tracking
//
//  Owns the Live Activity's lifecycle (request/update/end). Kept out of
//  TrackingViewModel so that class stays focused on tracking state itself.
//  The Live Activity's Stop does not come through here: the app target's
//  StopTrackingIntent pauses the session, and the Activity shows it as after Pause.
//

import Foundation

@MainActor
final class TrackingLiveActivityController {
    // The id of the Activity this controller requested or took over. Every other Activity of the attributes type is an
    // orphan of a killed process: `start` and `end` end those too.
    private var ownActivityID: String?
    /// Until this controller has had an Activity or ended the session's: one that exists is then the ended process's,
    /// of the session that was restored from it.
    private var canTakeOver = true

    /// What the timer of the Activity does: it runs while recording, and is held while paused and, at 0:00, while the
    /// session waits for its first fix. A waiting session is live all the same: it has a stale date and a heartbeat.
    private enum Phase { case waitingForFirstFix, recording, paused }
    private let client: LiveActivityClient
    private let now: () -> Date
    private let uptime: () -> ContinuousClock.Instant

    // Monotonic time of the last `Activity.update()` call actually dispatched, used
    // by `update(...)`'s rate limit below (never the wall clock: a system time set back
    // would drop every update until the wall clock caught up). `nil` means "no update
    // sent yet this session" — reset in `start(activityType:)` so the very next
    // `update(...)` call (the first one of a new session) is never throttled.
    private var lastUpdateUptime: ContinuousClock.Instant?
    private var lastPhase = Phase.recording
    /// The state last sent to the Activity: the heartbeat sends it again, unchanged, so the timer's anchor
    /// does not move.
    private var lastSentState: TrackingActivityAttributes.ContentState?
    private var heartbeatTask: Task<Void, Never>?
    private let heartbeatSleep: @Sendable (Duration) async throws -> Void
    /// The locale whose texts `showsTheSame` compares: the one the widget draws in (the system's current locale) in
    /// the app, a fixed one in the tests, so they do not depend on the simulator's.
    private let locale: Locale

    init(
        client: LiveActivityClient = ActivityKitLiveActivityClient(),
        now: @escaping () -> Date = Date.init,
        uptime: @escaping () -> ContinuousClock.Instant = { ContinuousClock.now },
        heartbeatSleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        locale: Locale = .current
    ) {
        self.client = client
        self.now = now
        self.uptime = uptime
        self.heartbeatSleep = heartbeatSleep
        self.locale = locale
    }

    /// Starts the session's Live Activity and ends every other one the system holds for the app (the one of
    /// a killed process after a restore). The existing ids are read before the request, so the new Activity
    /// is never among those ended.
    func start(activityType: String, isWaitingForFirstFix: Bool = false) {
        if let ownActivityID, client.existingIDs.contains(ownActivityID) { return }
        canTakeOver = false
        guard client.areActivitiesEnabled else { return }

        let orphanIDs = client.existingIDs
        let phase: Phase = isWaitingForFirstFix ? .waitingForFirstFix : .recording
        let initialState = contentState(
            distanceMeters: 0, elapsedMillis: 0, currentSpeedMetersPerSecond: nil, phase: phase
        )
        ownActivityID = client.request(
            activityType: activityType,
            state: initialState,
            staleDate: staleDate(phase: phase)
        )
        lastUpdateUptime = nil
        lastPhase = phase
        lastSentState = initialState
        startHeartbeat()

        Task { [client] in
            for id in orphanIDs {
                await client.end(id: id, finalState: nil, dismissal: .immediate)
            }
        }
    }

    // Apple documents an update budget for ActivityKit push updates only ("a certain budget of ActivityKit push
    // notifications per hour", developer.apple.com/documentation/activitykit/starting-and-updating-live-activities-
    // with-activitykit-push-notifications), and no number for updates the app sends itself, as this controller does.
    // The Human Interface Guidelines say "Update a Live Activity only when new content is available"
    // (developer.apple.com/design/human-interface-guidelines/live-activities); an Apple engineer wrote that local
    // update frequencies are throttled too, with no number (developer.apple.com/forums/thread/748569, 2024). Read on
    // 2026-12-04. So an update is sent only when what the Activity shows changes (`showsTheSame`), and this 1 s
    // minimum between two updates is this app's own bound: bursting updates has been observed to get the whole
    // process SIGKILLed ("Updating content for activity <id>" logged many times in rapid succession, immediately
    // followed by "Debug session ended with code 9: killed"). TrackingViewModel calls `update(...)` on every
    // location-driven state emission; this silently drops one that arrives sooner than `minimumUpdateInterval`
    // after the last one actually sent, so the caller needs no awareness of the limit. `lastUpdateUptime` starts
    // `nil` each session (reset in `start(activityType:)`), so the first update after a Start is always sent
    // regardless of timing; `end(...)` doesn't go through this method at all, so it's never throttled.
    private static let minimumUpdateInterval: Duration = .seconds(1)

    /// How long a sent state counts as current while Tracking. The system marks the Activity stale after it, and
    /// the widget then hides the time and the metrics and says that tracking stopped, until the next update. A
    /// live app sends one at least every `heartbeatInterval` (the heartbeat, below), so only a process that is
    /// gone (killed, or suspended) lets it pass; the window is twice the heartbeat, so a late heartbeat alone does
    /// not mark a live app stale.
    ///
    /// The fallback only: a session swiped away from the app switcher has its Live Activity ended at termination
    /// (`LiveActivityTermination`, gone at once in the owner's device measurement of 2026-11-29). The stale content
    /// covers a killed Tracking session that gets no callback (a crash, a system kill), and iOS decides when it
    /// shows: 2 to 3 minutes after the kill on the owner's iPhone, with a 5 s window and with 120 s alike, not
    /// seconds. So the window is 120 s (owner decision of 2026-12-04): a shorter one shows nothing sooner and needs a
    /// heartbeat that often.
    static let staleInterval: TimeInterval = 120

    /// While Tracking, the last state is sent again this often with a fresh stale date, also with no new fix
    /// (standing still, no signal): the one update sent with nothing new to show, because the stale date is what it
    /// renews. It runs in the process that background location already keeps running, so it adds no wake-up. 60 s
    /// (owner decision of 2026-12-04, with the 120 s `staleInterval`): one update a minute when standing still, not 30.
    static let heartbeatInterval: Duration = .seconds(60)

    /// Two timer anchors this close draw the same elapsed time to a person: the anchor is recomputed as now minus the
    /// accounted elapsed time at each update, so two updates of an unchanged timer differ by the few milliseconds
    /// between the fix and the call. A larger difference (time that was not accounted) moves the timer and is sent.
    nonisolated static let timerAnchorTolerance: TimeInterval = 0.1

    /// A Paused session restored from an ended process takes over the Activity that process left, which then shows it
    /// paused; without one it gets none before Resume.
    func update(
        distanceMeters: Double,
        elapsedMillis: Int64,
        currentSpeedMetersPerSecond: Double?,
        isPaused: Bool,
        isWaitingForFirstFix: Bool = false
    ) {
        if isPaused, canTakeOver { takeOverExistingActivity() }
        guard let ownActivityID else { return }

        let phase: Phase = isPaused ? .paused : isWaitingForFirstFix ? .waitingForFirstFix : .recording
        // Still 0 m at 0:00. The timer's anchor has moved with the clock, which `showsTheSame` would take for news.
        if phase == .waitingForFirstFix, lastPhase == .waitingForFirstFix { return }
        let sentAt = uptime()
        // A change between waiting, recording and paused is sent at once: the timer would otherwise keep running (or
        // stay held) on the lock screen until the next update, and a paused session sends none.
        let isTransition = phase != lastPhase
        if !isTransition, let lastUpdateUptime, sentAt - lastUpdateUptime < Self.minimumUpdateInterval {
            return
        }
        let state = contentState(
            distanceMeters: distanceMeters,
            elapsedMillis: elapsedMillis,
            currentSpeedMetersPerSecond: currentSpeedMetersPerSecond,
            phase: phase
        )
        // Nothing new to show: not sent. The stale date is renewed by the heartbeat.
        if !isTransition, let lastSentState, Self.showsTheSame(state, lastSentState, locale: locale) {
            return
        }
        lastUpdateUptime = sentAt
        lastPhase = phase
        lastSentState = state
        if phase == .paused { stopHeartbeat() } else { startHeartbeat() }
        // Read at the send, not when the Task runs: a Pause clears the date (nil), a fix renews it from now.
        let staleDate = staleDate(phase: phase)

        Task { [client] in
            await client.update(id: ownActivityID, state: state, staleDate: staleDate)
        }
    }

    private func takeOverExistingActivity() {
        let ids = client.existingIDs
        guard let takenID = ids.first else { return }
        canTakeOver = false
        ownActivityID = takenID
        Task { [client] in
            for id in ids where id != takenID {
                await client.end(id: id, finalState: nil, dismissal: .immediate)
            }
        }
    }

    /// One heartbeat: while Tracking, waiting for the first fix included, the last state again with a fresh stale date.
    /// Skipped while Paused, with no Activity, or right after an update of a fix (which carried a fresh stale date
    /// itself).
    func sendHeartbeat() {
        guard let ownActivityID, let lastSentState, lastPhase != .paused else { return }
        let sentAt = uptime()
        if let lastUpdateUptime, sentAt - lastUpdateUptime < Self.minimumUpdateInterval { return }
        lastUpdateUptime = sentAt
        let staleDate = staleDate(phase: lastPhase)
        Task { [client] in
            await client.update(id: ownActivityID, state: lastSentState, staleDate: staleDate)
        }
    }

    /// Whether the Live Activity draws `state` as it draws `sent`: the same distance and speed text in `locale`, and
    /// a timer anchored (and held) at the same moment within `timerAnchorTolerance`.
    nonisolated static func showsTheSame(
        _ state: TrackingActivityAttributes.ContentState,
        _ sent: TrackingActivityAttributes.ContentState,
        locale: Locale
    ) -> Bool {
        guard state.shownDistance(locale: locale) == sent.shownDistance(locale: locale),
              state.shownSpeed(locale: locale) == sent.shownSpeed(locale: locale) else { return false }
        guard abs(state.timerStart.timeIntervalSince(sent.timerStart)) < timerAnchorTolerance else { return false }
        switch (state.pausedAt, sent.pausedAt) {
        case (nil, nil):
            return true
        case let (.some(paused), .some(sentPaused)):
            return abs(paused.timeIntervalSince(sentPaused)) < timerAnchorTolerance
        default:
            return false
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
    /// minus the elapsed time, and while it does not run (paused, or no fix yet) the timer is held at now.
    private func contentState(
        distanceMeters: Double,
        elapsedMillis: Int64,
        currentSpeedMetersPerSecond: Double?,
        phase: Phase
    ) -> TrackingActivityAttributes.ContentState {
        let reference = now()
        return TrackingActivityAttributes.ContentState(
            distanceMeters: distanceMeters,
            currentSpeedMetersPerSecond: currentSpeedMetersPerSecond,
            timerStart: reference.addingTimeInterval(-Double(elapsedMillis) / 1000),
            pausedAt: phase == .recording ? nil : reference
        )
    }

    /// While running, the heartbeat sends an update at least every `heartbeatInterval`, so one that stops for
    /// `staleInterval` means the process is gone. A paused session has none: a backgrounded app that records
    /// nothing is suspended by the system (no location updates keep it running), so a stale date would mark a
    /// live paused session stale; and a paused Activity shows the same, process alive or not (a held timer, and
    /// the app offers Resume when opened).
    private func staleDate(phase: Phase) -> Date? {
        phase == .paused ? nil : now().addingTimeInterval(Self.staleInterval)
    }

    // Called once per session (TrackingViewModel.endLiveActivity()): when it is saved or discarded from the stop
    // sheet, or finished at the route's end, with its totals, which the Live Activity shows last.
    func end(distanceMeters: Double, elapsedMillis: Int64, currentSpeedMetersPerSecond: Double?) {
        stopHeartbeat()
        canTakeOver = false
        let ownID = ownActivityID
        ownActivityID = nil
        let ids = client.existingIDs

        let finalState = contentState(
            distanceMeters: distanceMeters,
            elapsedMillis: elapsedMillis,
            currentSpeedMetersPerSecond: currentSpeedMetersPerSecond,
            phase: .paused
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
}
