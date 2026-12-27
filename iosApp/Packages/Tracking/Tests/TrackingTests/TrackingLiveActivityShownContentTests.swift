//
//  TrackingLiveActivityShownContentTests.swift
//  TrackingTests
//
//  An update is sent to the Live Activity only when what it shows changes (owner decision of 2026-12-04): the
//  distance and speed as text and the timer's anchor. A Running/Paused change is sent at once; the heartbeat (its own
//  tests) is the one update sent with nothing new to show. On a fake ActivityKit, with fixed clocks.
//

import TestSupport
@testable import Tracking
import XCTest

@MainActor
final class TrackingLiveActivityShownContentTests: XCTestCase {

    private let origin = Date(timeIntervalSinceReferenceDate: 1_000_000)
    private var clockNow = Date(timeIntervalSinceReferenceDate: 1_000_000)
    private let uptimeOrigin = ContinuousClock.now
    private lazy var uptimeNow = uptimeOrigin

    private func startedController(_ client: FakeLiveActivityClient) -> TrackingLiveActivityController {
        let controller = TrackingLiveActivityController(
            client: client,
            now: { [weak self] in self?.clockNow ?? .distantPast },
            uptime: { [weak self] in self?.uptimeNow ?? ContinuousClock.now },
            locale: Locale(identifier: "en_IE")   // the metric texts in the comments below, on any simulator locale
        )
        controller.start(activityType: "Running")
        return controller
    }

    /// A started controller with one Running update sent: 400 m, 7.2 km/h, 60 s elapsed, at `origin + 10`.
    private func controllerWithOneRunningUpdate(
        _ client: FakeLiveActivityClient
    ) async -> TrackingLiveActivityController {
        let controller = startedController(client)
        clockNow = origin.addingTimeInterval(10)
        uptimeNow = uptimeOrigin.advanced(by: .seconds(10))
        controller.update(distanceMeters: 400, elapsedMillis: 60_000, currentSpeedMetersPerSecond: 2, isPaused: false)
        await waitUntil { client.updates.count == 1 }
        return controller
    }

    /// The next fix, five seconds later on both clocks (the minimum between two updates), with the elapsed time
    /// accounted for those five seconds.
    private func nextFix(
        _ controller: TrackingLiveActivityController,
        distanceMeters: Double,
        speed: Double?,
        accountedMillis: Int64 = 65_000
    ) {
        clockNow = origin.addingTimeInterval(15)
        uptimeNow = uptimeOrigin.advanced(by: .seconds(15))
        controller.update(
            distanceMeters: distanceMeters,
            elapsedMillis: accountedMillis,
            currentSpeedMetersPerSecond: speed,
            isPaused: false
        )
    }

    func test_update_whoseShownContentEqualsTheLastSent_isNotSent() async {
        let client = FakeLiveActivityClient()
        let controller = await controllerWithOneRunningUpdate(client)

        // 400.4 m still shows "400 m", 2.01 m/s still shows "7.2 km/h", and the timer's anchor has not moved.
        nextFix(controller, distanceMeters: 400.4, speed: 2.01)
        await settleTasks()

        XCTAssertEqual(client.updates.count, 1, "Nothing new to show: no update")
    }

    func test_update_kilometresThatShowTheSame_isNotSent() async {
        let client = FakeLiveActivityClient()
        let controller = startedController(client)
        clockNow = origin.addingTimeInterval(10)
        uptimeNow = uptimeOrigin.advanced(by: .seconds(10))
        controller.update(distanceMeters: 1_231, elapsedMillis: 60_000, currentSpeedMetersPerSecond: 2, isPaused: false)
        await waitUntil { client.updates.count == 1 }

        nextFix(controller, distanceMeters: 1_234, speed: 2)   // "1.23 km" both times
        await settleTasks()

        XCTAssertEqual(client.updates.count, 1)
    }

    func test_update_aDistanceThatShowsDifferently_isSent() async {
        let client = FakeLiveActivityClient()
        let controller = await controllerWithOneRunningUpdate(client)

        nextFix(controller, distanceMeters: 401, speed: 2)
        await waitUntil { client.updates.count == 2 }

        XCTAssertEqual(client.updates.map(\.state.distanceMeters), [400, 401])
    }

    func test_update_aSpeedThatShowsDifferently_isSent() async {
        let client = FakeLiveActivityClient()
        let controller = await controllerWithOneRunningUpdate(client)

        nextFix(controller, distanceMeters: 400, speed: 2.1)   // "7.6 km/h"
        await waitUntil { client.updates.count == 2 }

        XCTAssertEqual(client.updates.map(\.state.currentSpeedMetersPerSecond), [2, 2.1])
    }

    func test_update_aSpeedThatIsLost_isSent() async {
        let client = FakeLiveActivityClient()
        let controller = await controllerWithOneRunningUpdate(client)

        nextFix(controller, distanceMeters: 400, speed: nil)   // "-- km/h"
        await waitUntil { client.updates.count == 2 }

        XCTAssertEqual(client.updates.last?.state.currentSpeedMetersPerSecond, nil)
    }

    func test_update_aTimerAnchorThatMoves_isSent() async {
        let client = FakeLiveActivityClient()
        let controller = await controllerWithOneRunningUpdate(client)

        // Five seconds passed but only four were accounted: the timer would start a second later.
        nextFix(controller, distanceMeters: 400, speed: 2, accountedMillis: 64_000)
        await waitUntil { client.updates.count == 2 }

        XCTAssertEqual(
            client.updates.map(\.state.timerStart),
            [origin.addingTimeInterval(-50), origin.addingTimeInterval(-49)]
        )
    }

    func test_update_runningToPausedWithTheSameMetrics_isSentAtOnce() async {
        let client = FakeLiveActivityClient()
        let controller = await controllerWithOneRunningUpdate(client)

        clockNow = origin.addingTimeInterval(10.2)
        uptimeNow = uptimeOrigin.advanced(by: .milliseconds(10_200))
        controller.update(distanceMeters: 400, elapsedMillis: 60_200, currentSpeedMetersPerSecond: 2, isPaused: true)
        await waitUntil { client.updates.count == 2 }

        XCTAssertEqual(client.updates.map(\.state.pausedAt), [nil, origin.addingTimeInterval(10.2)])
    }

    func test_update_pausedToRunningWithTheSameMetrics_isSentAtOnce() async {
        let client = FakeLiveActivityClient()
        let controller = startedController(client)
        clockNow = origin.addingTimeInterval(10)
        controller.update(distanceMeters: 400, elapsedMillis: 60_000, currentSpeedMetersPerSecond: nil, isPaused: true)
        await waitUntil { client.updates.count == 1 }

        clockNow = origin.addingTimeInterval(10.3)
        uptimeNow = uptimeOrigin.advanced(by: .milliseconds(300))
        controller.update(distanceMeters: 400, elapsedMillis: 60_000, currentSpeedMetersPerSecond: nil, isPaused: false)
        await waitUntil { client.updates.count == 2 }

        XCTAssertEqual(client.updates.map { $0.state.pausedAt == nil }, [false, true])
    }

    func test_update_afterASkippedOne_comparesWithTheLastSent() async {
        let client = FakeLiveActivityClient()
        let controller = await controllerWithOneRunningUpdate(client)
        nextFix(controller, distanceMeters: 400.6, speed: 2)   // "400 m": skipped

        clockNow = origin.addingTimeInterval(20)
        uptimeNow = uptimeOrigin.advanced(by: .seconds(20))
        controller.update(distanceMeters: 401.2, elapsedMillis: 70_000, currentSpeedMetersPerSecond: 2, isPaused: false)
        await waitUntil { client.updates.count == 2 }

        XCTAssertEqual(client.updates.map(\.state.distanceMeters), [400, 401.2])
    }

    /// Lets the controller's update `Task`s run, so an update that would be sent has been.
    private func settleTasks() async {
        for _ in 0..<50 { await Task.yield() }
    }
}
