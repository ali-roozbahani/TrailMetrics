//
//  TrackingLiveActivityHeartbeatTests.swift
//  TrackingTests
//
//  The heartbeat of a Tracking session's Live Activity (owner decisions of 2026-11-28 and 2026-12-04): every
//  `heartbeatInterval` (60 s) the last state is sent again with a stale date `staleInterval` (120 s) ahead, also with
//  no new fix, so a live app that stands still is never stale, and an Activity whose process is gone goes stale within
//  `staleInterval`. Paused sends no stale date and no heartbeat. The loop's sleep is the test's (`ManualSleeper`), the
//  clocks are fixed.
//

import TestSupport
@testable import Tracking
import XCTest

@MainActor
final class TrackingLiveActivityHeartbeatTests: XCTestCase {

    private let origin = Date(timeIntervalSinceReferenceDate: 1_000_000)
    private var clockNow = Date(timeIntervalSinceReferenceDate: 1_000_000)
    private let uptimeOrigin = ContinuousClock.now
    private lazy var uptimeNow = uptimeOrigin
    private let sleeper = ManualSleeper()

    private func makeController(_ client: FakeLiveActivityClient) -> TrackingLiveActivityController {
        TrackingLiveActivityController(
            client: client,
            now: { [weak self] in self?.clockNow ?? .distantPast },
            uptime: { [weak self] in self?.uptimeNow ?? ContinuousClock.now },
            sleep: { [sleeper] duration in try await sleeper.sleep(duration) },
            locale: Locale(identifier: "en_IE")   // metric texts whatever the simulator's locale (D9)
        )
    }

    private static let heartbeatSeconds = Int(TrackingLiveActivityController.heartbeatInterval.components.seconds)

    private func pass(seconds: Int) {
        clockNow = clockNow.addingTimeInterval(TimeInterval(seconds))
        uptimeNow = uptimeNow.advanced(by: .seconds(seconds))
    }

    /// Lets the controller's `Task`s run until `condition` holds (a bounded number of yields).
    private func settle(until condition: () -> Bool) async {
        for _ in 0..<200 where !condition() {
            await Task.yield()
        }
    }

    func test_theHeartbeatSleepsForTheHeartbeatInterval() async {
        let controller = makeController(FakeLiveActivityClient())
        controller.start(activityType: "Running")

        await settle { sleeper.waiting > 0 }

        XCTAssertEqual(sleeper.requested.first, TrackingLiveActivityController.heartbeatInterval)
        XCTAssertEqual(
            TrackingLiveActivityController.heartbeatInterval, .seconds(60), "The owner's heartbeat of 2026-12-04"
        )
        XCTAssertEqual(TrackingLiveActivityController.staleInterval, 120, "The owner's stale window of 2026-12-04")
        XCTAssertLessThan(
            Double(TrackingLiveActivityController.heartbeatInterval.components.seconds),
            TrackingLiveActivityController.staleInterval,
            "A heartbeat must come before the stale date it renews"
        )
    }

    func test_eachHeartbeat_resendsTheLastStateWithAFreshStaleDate() async {
        let client = FakeLiveActivityClient()
        let controller = makeController(client)
        controller.start(activityType: "Running")
        controller.update(distanceMeters: 400, elapsedMillis: 60_000, currentSpeedMetersPerSecond: 2, isPaused: false)
        await settle { client.updates.count == 1 }
        let sentWithTheFix = client.updates[0].state

        pass(seconds: Self.heartbeatSeconds)
        await settle { sleeper.waiting > 0 }
        sleeper.wakeAll()
        await settle { client.updates.count == 2 }

        XCTAssertEqual(client.updates[1].state, sentWithTheFix, "The same state: the timer's anchor does not move")
        XCTAssertEqual(
            client.updates[1].staleDate,
            clockNow.addingTimeInterval(TrackingLiveActivityController.staleInterval)
        )
    }

    func test_aLiveAppStandingStill_isNeverStale() async {
        let client = FakeLiveActivityClient()
        let controller = makeController(client)
        controller.start(activityType: "Running")
        var latestStaleDate = client.requested.last?.staleDate

        // Ten minutes with no fix: the heartbeat alone keeps the Activity current, with one update a heartbeat.
        let beats = 600 / Self.heartbeatSeconds
        for beat in 1...beats {
            pass(seconds: Self.heartbeatSeconds)
            XCTAssertGreaterThan(latestStaleDate ?? .distantPast, clockNow, "stale before heartbeat \(beat)")
            await settle { sleeper.waiting > 0 }
            sleeper.wakeAll()
            await settle { client.updates.count == beat }
            latestStaleDate = client.updates.last?.staleDate
        }
        XCTAssertEqual(client.updates.count, beats)
    }

    func test_withNoHeartbeatAfterIt_aSentStateIsStaleAfterTheStaleInterval() {
        let client = FakeLiveActivityClient()
        let lastSentAt = clockNow

        // A process that is gone sends nothing after this: the system marks the Activity stale at this date.
        makeController(client).start(activityType: "Running")

        XCTAssertEqual(
            client.requested.last?.staleDate,
            lastSentAt.addingTimeInterval(TrackingLiveActivityController.staleInterval)
        )
    }

    func test_paused_sendsNoStaleDateAndStopsTheHeartbeat() async {
        let client = FakeLiveActivityClient()
        let controller = makeController(client)
        controller.start(activityType: "Running")
        await settle { sleeper.waiting > 0 }

        controller.update(distanceMeters: 400, elapsedMillis: 60_000, currentSpeedMetersPerSecond: nil, isPaused: true)
        await settle { client.updates.count == 1 }
        await settle { sleeper.cancelled > 0 }
        pass(seconds: 5)
        controller.sendHeartbeat()
        await settle { client.updates.count > 1 }

        XCTAssertNil(client.updates.last?.staleDate)
        XCTAssertEqual(client.updates.count, 1, "No heartbeat while Paused")
        XCTAssertEqual(sleeper.cancelled, 1)
    }

    func test_trackingPausedTracking_theStaleDateIsSetClearedAndSetAgain() async {
        let client = FakeLiveActivityClient()
        let controller = makeController(client)
        controller.start(activityType: "Running")
        let stale = TrackingLiveActivityController.staleInterval

        pass(seconds: 2)
        controller.update(distanceMeters: 10, elapsedMillis: 2_000, currentSpeedMetersPerSecond: 5, isPaused: false)
        let trackingAt = clockNow
        pass(seconds: 2)
        controller.update(distanceMeters: 10, elapsedMillis: 4_000, currentSpeedMetersPerSecond: nil, isPaused: true)
        pass(seconds: 2)
        controller.update(distanceMeters: 10, elapsedMillis: 4_000, currentSpeedMetersPerSecond: nil, isPaused: false)
        let resumedAt = clockNow
        await settle { client.updates.count == 3 }

        // The Pause update clears the Tracking update's stale date explicitly: kept, it would mark the paused
        // Activity stale `staleInterval` after the Pause.
        XCTAssertEqual(
            client.updates.map(\.staleDate),
            [trackingAt.addingTimeInterval(stale), nil, resumedAt.addingTimeInterval(stale)]
        )
    }

    func test_resume_startsTheHeartbeatAgain() async {
        let client = FakeLiveActivityClient()
        let controller = makeController(client)
        controller.start(activityType: "Running")
        controller.update(distanceMeters: 400, elapsedMillis: 60_000, currentSpeedMetersPerSecond: nil, isPaused: true)
        await settle { sleeper.cancelled > 0 }

        pass(seconds: 2)
        controller.update(distanceMeters: 400, elapsedMillis: 60_000, currentSpeedMetersPerSecond: nil, isPaused: false)
        await settle { sleeper.waiting > 0 }
        pass(seconds: 5)
        sleeper.wakeAll()
        await settle { client.updates.count == 3 }

        XCTAssertNotNil(client.updates.last?.staleDate)
    }

    func test_end_stopsTheHeartbeat() async {
        let client = FakeLiveActivityClient()
        let controller = makeController(client)
        controller.start(activityType: "Running")
        await settle { sleeper.waiting > 0 }

        controller.end(distanceMeters: 400, elapsedMillis: 60_000, currentSpeedMetersPerSecond: nil)
        await settle { sleeper.cancelled > 0 }
        controller.sendHeartbeat()
        await settle { !client.updates.isEmpty }

        XCTAssertEqual(sleeper.cancelled, 1)
        XCTAssertTrue(client.updates.isEmpty, "No heartbeat after the end")
    }

    func test_aHeartbeatRightAfterAFix_isSkipped_theFixCarriedAFreshStaleDate() async {
        let client = FakeLiveActivityClient()
        let controller = makeController(client)
        controller.start(activityType: "Running")
        pass(seconds: 2)
        controller.update(distanceMeters: 10, elapsedMillis: 2_000, currentSpeedMetersPerSecond: 5, isPaused: false)
        await settle { client.updates.count == 1 }

        controller.sendHeartbeat()
        await settle { client.updates.count > 1 }

        XCTAssertEqual(client.updates.count, 1, "Inside the 5 s minimum between updates")
    }
}

/// The controller's sleep, woken by the test: each `sleep` waits until `wakeAll()`, `wake(_:)` of its duration, or its
/// task is cancelled.
@MainActor
final class ManualSleeper {
    private var continuations: [UUID: (duration: Duration, wake: CheckedContinuation<Void, Error>)] = [:]
    private(set) var requested: [Duration] = []
    private(set) var cancelled = 0
    var waiting: Int { continuations.count }
    var waitingDurations: [Duration] { continuations.values.map(\.duration) }

    func sleep(_ duration: Duration) async throws {
        requested.append(duration)
        let id = UUID()
        try await withTaskCancellationHandler(
            operation: { () async throws in
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    // The body runs at once, on the caller's actor: the main actor.
                    MainActor.assumeIsolated { self.store(continuation, id: id, duration: duration) }
                }
            },
            onCancel: { Task { @MainActor in self.cancel(id) } }
        )
    }

    private func store(_ continuation: CheckedContinuation<Void, Error>, id: UUID, duration: Duration) {
        if Task.isCancelled {
            continuation.resume(throwing: CancellationError())
        } else {
            continuations[id] = (duration, continuation)
        }
    }

    func wakeAll() {
        let waiting = continuations.values
        continuations = [:]
        waiting.forEach { $0.wake.resume() }
    }

    /// Wakes the sleeps of exactly `duration`.
    func wake(_ duration: Duration) {
        let due = continuations.filter { $0.value.duration == duration }
        due.keys.forEach { continuations[$0] = nil }
        due.values.forEach { $0.wake.resume() }
    }

    private func cancel(_ id: UUID) {
        guard let sleeping = continuations.removeValue(forKey: id) else { return }
        cancelled += 1
        sleeping.wake.resume(throwing: CancellationError())
    }
}
