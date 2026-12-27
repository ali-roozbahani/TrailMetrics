//
//  TrackingLiveActivityUpdateIntervalTests.swift
//  TrackingTests
//
//  A running session's Live Activity is updated at most every 5 seconds (owner decision of 2026-12-27): a tap on its
//  Stop is lost when the system has just redrawn it. The newest state inside the 5 seconds is kept and sent when they
//  are over; Pause, Resume and the end are sent at once and nothing older follows them. The clocks and the sleep are
//  the test's.
//

import TestSupport
@testable import Tracking
import XCTest

@MainActor
final class TrackingLiveActivityUpdateIntervalTests: XCTestCase {

    private let origin = Date(timeIntervalSinceReferenceDate: 1_000_000)
    private var clockNow = Date(timeIntervalSinceReferenceDate: 1_000_000)
    private lazy var uptimeNow = ContinuousClock.now
    private let sleeper = ManualSleeper()
    private let client = FakeLiveActivityClient()
    private let heartbeat = TrackingLiveActivityController.heartbeatInterval

    private func makeController() -> TrackingLiveActivityController {
        TrackingLiveActivityController(
            client: client,
            now: { [weak self] in self?.clockNow ?? .distantPast },
            uptime: { [weak self] in self?.uptimeNow ?? ContinuousClock.now },
            sleep: { [sleeper] duration in try await sleeper.sleep(duration) },
            locale: Locale(identifier: "en_IE")   // metric texts whatever the simulator's locale (D9)
        )
    }

    /// A started controller whose first update (100 m, timer started at `origin`) was just sent.
    private func controllerWithOneUpdate() async -> TrackingLiveActivityController {
        let controller = makeController()
        controller.start(activityType: "Running")
        fix(controller, metres: 100)
        await waitUntil { client.updates.count == 1 && sleeper.waitingDurations == [heartbeat] }
        return controller
    }

    /// An update whose elapsed time is the time since `origin`, so the timer's anchor stays at `origin`.
    private func fix(_ controller: TrackingLiveActivityController, metres: Double, isPaused: Bool = false) {
        controller.update(
            distanceMeters: metres,
            elapsedMillis: Int64((clockNow.timeIntervalSince(origin) * 1_000).rounded()),
            currentSpeedMetersPerSecond: 2,
            isPaused: isPaused
        )
    }

    private func pass(milliseconds: Int) {
        clockNow = clockNow.addingTimeInterval(Double(milliseconds) / 1_000)
        uptimeNow = uptimeNow.advanced(by: .milliseconds(milliseconds))
    }

    /// Lets the controller's `Task`s run, so an update that would be sent has been.
    private func settleTasks() async {
        for _ in 0..<50 { await Task.yield() }
    }

    private var sentMetres: [Double] { client.updates.map(\.state.distanceMeters) }

    // MARK: - At most every 5 seconds

    func test_anUpdate4900MillisecondsAfterTheLast_isNotSent_andOneAfter5SecondsIs() async {
        let controller = await controllerWithOneUpdate()

        pass(milliseconds: 4_900)
        fix(controller, metres: 110)
        await settleTasks()
        XCTAssertEqual(sentMetres, [100], "4.9 s after the last update")

        pass(milliseconds: 100)
        fix(controller, metres: 111)
        await settleTasks()
        XCTAssertEqual(sentMetres, [100, 111], "5 s after the last update")
        XCTAssertEqual(sleeper.waitingDurations, [heartbeat], "Nothing is kept any more")
    }

    // MARK: - The newest state inside the 5 seconds is kept

    func test_theNewestKeptState_isSentWhenThe5SecondsAreOver_withNoFurtherCall() async {
        let controller = await controllerWithOneUpdate()

        pass(milliseconds: 2_000)
        fix(controller, metres: 104)
        pass(milliseconds: 1_000)
        fix(controller, metres: 106)
        await settleTasks()
        XCTAssertEqual(sentMetres, [100])
        XCTAssertEqual(sleeper.requested, [heartbeat, .seconds(3)], "One pending send, for the rest of the 5 seconds")

        pass(milliseconds: 2_000)
        sleeper.wake(.seconds(3))
        await settleTasks()

        XCTAssertEqual(sentMetres, [100, 106])
        XCTAssertEqual(client.updates.last?.state.timerStart, origin, "The timer's anchor has not moved by the wait")
        XCTAssertEqual(
            client.updates.last?.staleDate,
            clockNow.addingTimeInterval(TrackingLiveActivityController.staleInterval),
            "The stale date counts from the send"
        )
        XCTAssertEqual(sleeper.waitingDurations, [heartbeat], "No timer runs while nothing is pending")
    }

    func test_aKeptState_afterTheWallClockWasSet_isAnchoredToTheClockAtTheSend() async {
        let controller = await controllerWithOneUpdate()
        pass(milliseconds: 2_000)
        fix(controller, metres: 104)
        await settleTasks()

        pass(milliseconds: 3_000)
        clockNow = clockNow.addingTimeInterval(-3_600)
        sleeper.wake(.seconds(3))
        await settleTasks()

        XCTAssertEqual(sentMetres, [100, 104])
        XCTAssertEqual(client.updates.last?.state.timerStart, clockNow.addingTimeInterval(-5), "5 s elapsed")
    }

    func test_theSpacingAlsoHoldsAfterAKeptStateWasSent() async {
        let controller = await controllerWithOneUpdate()
        pass(milliseconds: 2_000)
        fix(controller, metres: 104)
        await settleTasks()
        pass(milliseconds: 3_000)
        sleeper.wake(.seconds(3))
        await settleTasks()

        pass(milliseconds: 1_000)
        fix(controller, metres: 112)
        await settleTasks()

        XCTAssertEqual(sentMetres, [100, 104])
        XCTAssertEqual(Set(sleeper.waitingDurations), [heartbeat, .seconds(4)])
    }

    // MARK: - Nothing new to show

    func test_anUpdateThatShowsTheSame_isNeitherSentNorKept() async {
        let controller = await controllerWithOneUpdate()

        pass(milliseconds: 2_000)
        fix(controller, metres: 100.3)
        await settleTasks()

        XCTAssertEqual(sentMetres, [100])
        XCTAssertEqual(sleeper.requested, [heartbeat])
    }

    func test_aNewerStateThatShowsTheLastSent_dropsTheKeptOne() async {
        let controller = await controllerWithOneUpdate()
        pass(milliseconds: 2_000)
        fix(controller, metres: 104)
        await settleTasks()

        fix(controller, metres: 100)
        await settleTasks()
        XCTAssertEqual(sleeper.waitingDurations, [heartbeat], "The pending send is cancelled")
        XCTAssertEqual(sleeper.cancelled, 1)

        pass(milliseconds: 3_000)
        sleeper.wake(.seconds(3))
        await settleTasks()
        XCTAssertEqual(sentMetres, [100])
    }

    func test_aKeptStateThatShowsTheLastSentWhenItIsDue_isNotSent() async {
        let controller = await controllerWithOneUpdate()
        pass(milliseconds: 2_000)
        // Kept for its anchor alone, which the wall clock moved; the clock is right again when the send is due.
        controller.update(distanceMeters: 100, elapsedMillis: 62_000, currentSpeedMetersPerSecond: 2, isPaused: false)
        await settleTasks()
        XCTAssertEqual(Set(sleeper.waitingDurations), [heartbeat, .seconds(3)])

        pass(milliseconds: 3_000)
        clockNow = clockNow.addingTimeInterval(60)
        sleeper.wake(.seconds(3))
        await settleTasks()

        XCTAssertEqual(sentMetres, [100])
    }

    // MARK: - Pause, Resume and the end are sent at once, and nothing older follows

    func test_pauseInsideThe5Seconds_isSentAtOnce_andTheKeptStateNever() async {
        let controller = await controllerWithOneUpdate()
        pass(milliseconds: 2_000)
        fix(controller, metres: 104)
        await settleTasks()

        fix(controller, metres: 105, isPaused: true)
        await settleTasks()
        XCTAssertEqual(sentMetres, [100, 105])
        XCTAssertEqual(sleeper.waiting, 0, "No timer runs while paused")

        pass(milliseconds: 3_000)
        sleeper.wakeAll()
        await settleTasks()
        XCTAssertEqual(sentMetres, [100, 105])
        XCTAssertNotNil(client.updates.last?.state.pausedAt)
    }

    func test_pauseInTheTurnThatWakesThePendingSend_isTheLastSent() async {
        let controller = await controllerWithOneUpdate()
        pass(milliseconds: 2_000)
        fix(controller, metres: 104)
        await settleTasks()

        pass(milliseconds: 3_000)
        sleeper.wake(.seconds(3))
        fix(controller, metres: 105, isPaused: true)
        await settleTasks()

        XCTAssertEqual(sentMetres, [100, 105])
        XCTAssertNotNil(client.updates.last?.state.pausedAt)
    }

    func test_resumeInsideThe5Seconds_isSentAtOnce_andTheNextFixIsKept() async {
        let controller = await controllerWithOneUpdate()
        pass(milliseconds: 1_000)
        fix(controller, metres: 102, isPaused: true)
        pass(milliseconds: 1_000)
        fix(controller, metres: 102)
        await settleTasks()
        XCTAssertEqual(client.updates.map { $0.state.pausedAt == nil }, [true, false, true])

        pass(milliseconds: 1_000)
        fix(controller, metres: 104)
        await settleTasks()
        XCTAssertEqual(sentMetres, [100, 102, 102])

        pass(milliseconds: 4_000)
        sleeper.wake(.seconds(4))
        await settleTasks()
        XCTAssertEqual(sentMetres, [100, 102, 102, 104], "5 s after the Resume")
    }

    func test_aPausedSession_sendsAndKeepsNothingWhileItShowsTheSame() async {
        let controller = await controllerWithOneUpdate()
        pass(milliseconds: 1_000)
        controller.update(distanceMeters: 102, elapsedMillis: 1_000, currentSpeedMetersPerSecond: nil, isPaused: true)
        await settleTasks()

        for _ in 0..<2 {
            pass(milliseconds: 3_000)
            controller.update(
                distanceMeters: 102, elapsedMillis: 1_000, currentSpeedMetersPerSecond: nil, isPaused: true
            )
            await settleTasks()
        }

        XCTAssertEqual(sentMetres, [100, 102], "The held timer shows the same whenever it is drawn")
        XCTAssertEqual(sleeper.waiting, 0)
    }

    func test_endInsideThe5Seconds_isSentAtOnce_andNothingAfterIt() async {
        let controller = await controllerWithOneUpdate()
        pass(milliseconds: 2_000)
        fix(controller, metres: 104)
        await settleTasks()

        pass(milliseconds: 3_000)
        sleeper.wake(.seconds(3))
        controller.end(distanceMeters: 105, elapsedMillis: 5_000, currentSpeedMetersPerSecond: nil)
        fix(controller, metres: 106)
        await settleTasks()

        XCTAssertEqual(client.endCalls.map(\.finalState?.distanceMeters), [105])
        XCTAssertEqual(sentMetres, [100])
        XCTAssertEqual(sleeper.waiting, 0, "No timer is left")
    }

    func test_startOfANewActivity_dropsTheKeptState() async {
        let controller = await controllerWithOneUpdate()
        pass(milliseconds: 2_000)
        fix(controller, metres: 104)
        await settleTasks()

        client.dropAll()
        controller.start(activityType: "Running", isWaitingForFirstFix: true)
        await settleTasks()
        pass(milliseconds: 3_000)
        sleeper.wake(.seconds(3))
        await settleTasks()

        XCTAssertEqual(client.updatedIDs, ["new-1"], "Nothing of the old session reaches the new Activity")
    }

    // MARK: - An update the system has not finished

    func test_pause_waitsForAnUpdateStillOnItsWay_soTheOlderOneCannotArriveLater() async {
        let controller = makeController()
        controller.start(activityType: "Running")
        client.holdsUpdates = true
        fix(controller, metres: 100)
        await waitUntil { client.heldUpdateCount == 1 }
        client.holdsUpdates = false

        fix(controller, metres: 101, isPaused: true)
        await settleTasks()
        client.releaseUpdates()
        await waitUntil { client.updates.count == 2 }

        XCTAssertEqual(sentMetres, [100, 101])
    }

    func test_end_waitsForAnUpdateStillOnItsWay_soNoneArrivesAfterIt() async {
        let controller = makeController()
        controller.start(activityType: "Running")
        client.holdsUpdates = true
        fix(controller, metres: 100)
        await waitUntil { client.heldUpdateCount == 1 }

        controller.end(distanceMeters: 101, elapsedMillis: 0, currentSpeedMetersPerSecond: nil)
        await settleTasks()
        XCTAssertEqual(client.endCalls, [], "The update is not through yet")

        client.releaseUpdates()
        await waitUntil { client.endCalls.count == 1 }
        XCTAssertEqual(sentMetres, [100])
    }

    // MARK: - The heartbeat, and the controller's own end

    func test_aHeartbeatWhenTheKeptStateIsDue_sendsTheKeptOne_once() async {
        let controller = await controllerWithOneUpdate()
        pass(milliseconds: 2_000)
        fix(controller, metres: 104)
        await settleTasks()

        pass(milliseconds: 3_000)
        controller.sendHeartbeat()
        sleeper.wake(.seconds(3))
        await settleTasks()

        XCTAssertEqual(sentMetres, [100, 104])
    }

    func test_aPendingSend_doesNotKeepTheControllerAlive() async {
        var controller: TrackingLiveActivityController? = await controllerWithOneUpdate()
        weak let released = controller
        pass(milliseconds: 2_000)
        if let controller { fix(controller, metres: 104) }
        await settleTasks()
        XCTAssertEqual(sleeper.waiting, 2, "The heartbeat and the pending send")

        controller = nil
        await settleTasks()

        XCTAssertNil(released)
    }
}
