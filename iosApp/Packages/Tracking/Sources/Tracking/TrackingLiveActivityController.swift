//
//  TrackingLiveActivityController.swift
//  Tracking
//
//  Owns the Live Activity's lifecycle (request/update/end). Kept out of
//  TrackingViewModel so that class stays focused on tracking state itself.
//  The Live Activity's buttons do not come through here: the app target's intents
//  change the session, and the Activity shows its new state (`LiveActivityControls.swift`).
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
    typealias Phase = TrackingActivityAttributes.Status

    /// The numbers of one `update(...)`, with the moment they were right: the timer has run on since then when they
    /// are sent later.
    private struct Reading {
        let distanceMeters: Double
        let elapsedMillis: Int64
        let speedMetersPerSecond: Double?
        let takenAt: ContinuousClock.Instant
    }

    private let client: LiveActivityClient
    private let now: () -> Date
    private let uptime: () -> ContinuousClock.Instant

    // Monotonic time of the last `Activity.update()` call actually dispatched, used
    // by `update(...)`'s rate limit below (never the wall clock: a system time set back
    // would hold every update until the wall clock caught up). `nil` means "no update
    // sent yet this session" — reset in `start(activityType:)` so the very next
    // `update(...)` call (the first one of a new session) is never throttled.
    private var lastUpdateUptime: ContinuousClock.Instant?
    private var lastPhase = Phase.recording
    /// The state last sent to the Activity: the heartbeat sends it again, unchanged, so the timer's anchor
    /// does not move.
    private var lastSentState: TrackingActivityAttributes.ContentState?
    /// The newest reading that came too soon after the last update; `keptSendTask` sends it when it is due.
    private var keptReading: Reading?
    private var keptSendTask: Task<Void, Never>?
    /// The last call made on the Activity. Each one waits for the one before it: `Activity.update()` suspends, so two
    /// calls in flight could arrive in either order, and an older state could cover a Pause or follow the end.
    private var lastCall: Task<Void, Never>?
    private var heartbeatTask: Task<Void, Never>?
    private let sleep: @Sendable (Duration) async throws -> Void
    /// The locale whose texts `showsTheSame` compares: the one the widget draws in (the system's current locale) in
    /// the app, a fixed one in the tests, so they do not depend on the simulator's.
    private let locale: Locale

    init(
        client: LiveActivityClient = ActivityKitLiveActivityClient(),
        now: @escaping () -> Date = Date.init,
        uptime: @escaping () -> ContinuousClock.Instant = { ContinuousClock.now },
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        locale: Locale = .current
    ) {
        self.client = client
        self.now = now
        self.uptime = uptime
        self.sleep = sleep
        self.locale = locale
    }

    /// Starts the session's Live Activity and ends every other one the system holds for the app (the one of
    /// a killed process after a restore). The existing ids are read before the request, so the new Activity
    /// is never among those ended.
    func start(activityType: String, isWaitingForFirstFix: Bool = false) {
        if let ownActivityID, client.existingIDs.contains(ownActivityID) { return }
        canTakeOver = false
        dropKeptReading()
        guard client.areActivitiesEnabled else { return }

        let orphanIDs = client.existingIDs
        let phase: Phase = isWaitingForFirstFix ? .waitingForFirstFix : .recording
        let initialState = contentState(
            of: Reading(
                distanceMeters: 0,
                elapsedMillis: 0,
                speedMetersPerSecond: isWaitingForFirstFix ? 0 : nil,
                takenAt: uptime()
            ),
            phase: phase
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
    // 2026-12-04. So an update is sent only when what the Activity shows changes (`showsTheSame`), and the minimum
    // between two updates of a running session is this app's own bound, for two reasons:
    // - A tap on the Activity's Stop can be lost when the system redrew the Activity up to about 0.1 s before the touch
    //   (simulator, 224 taps: 7 of 15 lost there, 0 of 209 outside it): the touch arrives, the intent never runs.
    //   The app cannot prevent it; fewer redraws make it rarer. 5 s is the owner's decision of 2026-12-27.
    // - Bursting updates has been observed to get the whole process SIGKILLed ("Updating content for activity <id>"
    //   logged many times in rapid succession, immediately followed by "Debug session ended with code 9: killed").
    // TrackingViewModel calls `update(...)` on every location-driven state emission and needs no awareness of the
    // limit: a state that comes too soon is kept, the newest one only, and sent when the interval is over. Without
    // that, a user who stops moving would keep an old distance on the Lock Screen until the next change.
    private static let minimumUpdateInterval: Duration = .seconds(5)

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
        speedMetersPerSecond: Double?,
        isPaused: Bool,
        isWaitingForFirstFix: Bool = false
    ) {
        if isPaused, canTakeOver { takeOverExistingActivity() }
        guard let ownActivityID else { return }

        let phase: Phase = isPaused ? .paused : isWaitingForFirstFix ? .waitingForFirstFix : .recording
        // Still 0 m at 0:00. The timer's anchor has moved with the clock, which `showsTheSame` would take for news.
        if phase == .waitingForFirstFix, lastPhase == .waitingForFirstFix { return }
        let reading = Reading(
            distanceMeters: distanceMeters,
            elapsedMillis: elapsedMillis,
            speedMetersPerSecond: speedMetersPerSecond,
            takenAt: uptime()
        )
        let state = contentState(of: reading, phase: phase)
        // A change between waiting, recording and paused is sent at once: the timer would otherwise keep running (or
        // stay held) on the lock screen until the next update, and a paused session sends none.
        if phase == lastPhase {
            // The stale date is renewed by the heartbeat.
            if let lastSentState, Self.showsTheSame(state, lastSentState, locale: locale) {
                dropKeptReading()
                return
            }
            // Not while paused: the app may be suspended before a kept state is due.
            if phase == .recording, let wait = timeUntilNextUpdate() {
                keep(reading, for: wait)
                return
            }
        }
        send(state, phase: phase, to: ownActivityID)
    }

    /// How long the minimum between two updates still lasts; nil when an update may be sent now.
    private func timeUntilNextUpdate() -> Duration? {
        guard let lastUpdateUptime else { return nil }
        let wait = Self.minimumUpdateInterval - (uptime() - lastUpdateUptime)
        return wait > .zero ? wait : nil
    }

    private func send(_ state: TrackingActivityAttributes.ContentState, phase: Phase, to activityID: String) {
        dropKeptReading()
        lastUpdateUptime = uptime()
        lastPhase = phase
        lastSentState = state
        if phase == .paused { stopHeartbeat() } else { startHeartbeat() }
        // Read at the send, not when the Task runs: a Pause clears the date (nil), a fix renews it from now.
        let staleDate = staleDate(phase: phase)
        callAfterTheLast { [client] in
            await client.update(id: activityID, state: state, staleDate: staleDate)
        }
    }

    /// Returns once the system has every change made so far. The process can be suspended right after a button's intent
    /// ends, so the intent waits for it.
    func sendsAreDone() async {
        await lastCall?.value
    }

    private func callAfterTheLast(_ call: @escaping @MainActor () async -> Void) {
        lastCall = Task { [lastCall] in
            await lastCall?.value
            await call()
        }
    }

    private func keep(_ reading: Reading, for wait: Duration) {
        keptReading = reading
        guard keptSendTask == nil else { return }
        keptSendTask = Task { [weak self, sleep] in
            do {
                try await sleep(wait)
            } catch {
                return  // Cancelled: a newer state was sent, or the session ended.
            }
            // A Pause or the end can come between the end of the sleep and this line.
            guard !Task.isCancelled, let self else { return }
            self.sendKeptReading()
        }
    }

    private func sendKeptReading() {
        guard let keptReading, let ownActivityID else { return }
        let state = contentState(of: keptReading, phase: lastPhase)
        // It was news when it was kept; a wall clock set since then can have undone that.
        if let lastSentState, Self.showsTheSame(state, lastSentState, locale: locale) {
            dropKeptReading()
            return
        }
        send(state, phase: lastPhase, to: ownActivityID)
    }

    private func dropKeptReading() {
        keptReading = nil
        keptSendTask?.cancel()
        keptSendTask = nil
    }

    /// Makes the Activity the system holds this controller's own, whatever the session does: for one that was resumed
    /// or paused from that very Activity while no Tracking screen was open.
    func takeOverExistingActivity() {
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

    /// One heartbeat: while Tracking, waiting for the first fix included, the last state again with a fresh stale date,
    /// or the kept one when that is due just now. Skipped while Paused, with no Activity, or right after an update of a
    /// fix (which carried a fresh stale date itself).
    func sendHeartbeat() {
        guard let ownActivityID, let lastSentState, lastPhase != .paused, timeUntilNextUpdate() == nil else { return }
        let state = keptReading.map { contentState(of: $0, phase: lastPhase) } ?? lastSentState
        send(state, phase: lastPhase, to: ownActivityID)
    }

    /// Whether the Live Activity draws `state` as it draws `sent`: the same distance and speed text in `locale`, and
    /// the same timer within `timerAnchorTolerance`: a running one anchored at the same moment, a held one at the same
    /// elapsed time, whenever it was held.
    nonisolated static func showsTheSame(
        _ state: TrackingActivityAttributes.ContentState,
        _ sent: TrackingActivityAttributes.ContentState,
        locale: Locale
    ) -> Bool {
        guard state.status == sent.status,
              state.shownDistance(locale: locale) == sent.shownDistance(locale: locale),
              state.shownSpeed(locale: locale) == sent.shownSpeed(locale: locale) else { return false }
        switch (state.pausedAt, sent.pausedAt) {
        case (nil, nil):
            return abs(state.timerStart.timeIntervalSince(sent.timerStart)) < timerAnchorTolerance
        case let (.some(paused), .some(sentPaused)):
            let held = paused.timeIntervalSince(state.timerStart)
            return abs(held - sentPaused.timeIntervalSince(sent.timerStart)) < timerAnchorTolerance
        default:
            return false
        }
    }

    private func startHeartbeat() {
        guard heartbeatTask == nil else { return }
        heartbeatTask = Task { [weak self, sleep] in
            while !Task.isCancelled {
                do {
                    try await sleep(Self.heartbeatInterval)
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
    /// minus the elapsed time, and while it does not run (paused, or no fix yet) the timer is held at now. A
    /// running timer has also run since the reading, which may have been kept.
    private func contentState(of reading: Reading, phase: Phase) -> TrackingActivityAttributes.ContentState {
        let reference = now()
        let sinceReading = phase == .recording ? (uptime() - reading.takenAt) / .seconds(1) : 0
        return TrackingActivityAttributes.ContentState(
            status: phase,
            distanceMeters: reading.distanceMeters,
            speedMetersPerSecond: reading.speedMetersPerSecond,
            timerStart: reference.addingTimeInterval(-Double(reading.elapsedMillis) / 1000 - sinceReading),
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
    func end(distanceMeters: Double, elapsedMillis: Int64, speedMetersPerSecond: Double?) {
        stopHeartbeat()
        dropKeptReading()
        canTakeOver = false
        let ownID = ownActivityID
        ownActivityID = nil
        let ids = client.existingIDs

        let finalState = contentState(
            of: Reading(
                distanceMeters: distanceMeters,
                elapsedMillis: elapsedMillis,
                speedMetersPerSecond: speedMetersPerSecond,
                takenAt: uptime()
            ),
            phase: .paused
        )

        // This controller's Activity keeps the final totals for a few seconds; any other one (an orphan of
        // a killed process) goes at once.
        callAfterTheLast { [client] in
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
