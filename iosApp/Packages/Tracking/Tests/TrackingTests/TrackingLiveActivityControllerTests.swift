//
//  TrackingLiveActivityControllerTests.swift
//  TrackingTests
//
//  Which Live Activities the controller ends and requests, on a fake ActivityKit. ActivityKit itself
//  (`ActivityKitLiveActivityClient`) is not covered by a test: the PR lists a human check for it.
//

import TestSupport
@testable import Tracking
import XCTest

@MainActor
final class TrackingLiveActivityControllerTests: XCTestCase {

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
            // Metric texts whatever the simulator's locale (D9): in en_US 1 m and 2 m both show "0.00 mi", so an update
            // that changes the distance by a metre would not be sent and the throttle cases would not see it.
            locale: Locale(identifier: "en_IE")
        )
    }

    func test_start_withNoOtherActivity_requestsOne() {
        let client = FakeLiveActivityClient()

        makeController(client).start(activityType: "Running")

        XCTAssertEqual(client.requestedTypes, ["Running"])
        XCTAssertEqual(client.endCalls, [])
    }

    func test_start_afterARestore_endsTheOrphanImmediatelyAndKeepsTheNewActivity() async {
        let client = FakeLiveActivityClient(existingIDs: ["orphan"])

        makeController(client).start(activityType: "Running")
        await waitUntil { client.endCalls.count == 1 }

        XCTAssertEqual(client.endCalls, [.init(id: "orphan", finalState: nil, dismissal: .immediate)])
        XCTAssertEqual(client.existingIDs, ["new-1"])
    }

    func test_start_whileItsOwnActivityLives_doesNothing() {
        let client = FakeLiveActivityClient()
        let controller = makeController(client)
        controller.start(activityType: "Running")

        controller.start(activityType: "Running")

        XCTAssertEqual(client.requestedTypes, ["Running"])
        XCTAssertEqual(client.endCalls, [])
    }

    func test_start_whenTheUserDismissedItsActivity_requestsANewOne() {
        let client = FakeLiveActivityClient()
        let controller = makeController(client)
        controller.start(activityType: "Running")
        client.dropAll()

        controller.start(activityType: "Running")

        XCTAssertEqual(client.requestedTypes, ["Running", "Running"])
    }

    func test_start_withActivitiesDisabled_doesNothing() {
        let client = FakeLiveActivityClient(existingIDs: ["orphan"])
        client.areActivitiesEnabled = false

        makeController(client).start(activityType: "Running")

        XCTAssertEqual(client.requestedTypes, [])
        XCTAssertEqual(client.endCalls, [])
    }

    func test_end_endsItsOwnWithTheFinalTotalsAndEveryOtherImmediately() async {
        let client = FakeLiveActivityClient()
        let controller = makeController(client)
        controller.start(activityType: "Running")
        client.addExisting("late-orphan")

        controller.end(distanceMeters: 120, elapsedMillis: 5_000, speedMetersPerSecond: nil)
        await waitUntil { client.endCalls.count == 2 }

        let finalState = TrackingActivityAttributes.ContentState(
            status: .paused,
            distanceMeters: 120,
            speedMetersPerSecond: nil,
            timerStart: origin.addingTimeInterval(-5),
            pausedAt: origin
        )
        XCTAssertEqual(client.endCalls, [
            .init(id: "new-1", finalState: finalState, dismissal: .afterDelay(5)),
            .init(id: "late-orphan", finalState: nil, dismissal: .immediate)
        ])
        XCTAssertEqual(client.existingIDs, [])
    }

    func test_end_withoutAnOwnActivity_stillEndsTheOrphans() async {
        let client = FakeLiveActivityClient(existingIDs: ["orphan"])

        makeController(client).end(distanceMeters: 0, elapsedMillis: 0, speedMetersPerSecond: nil)
        await waitUntil { client.endCalls.count == 1 }

        XCTAssertEqual(client.endCalls, [.init(id: "orphan", finalState: nil, dismissal: .immediate)])
    }

    // MARK: - The Activity an ended process left for a restored Paused session

    private func updatePaused(_ controller: TrackingLiveActivityController) {
        controller.update(distanceMeters: 30, elapsedMillis: 7_000, speedMetersPerSecond: nil, isPaused: true)
    }

    func test_aRestoredPausedSession_takesOverTheActivity_showsItPaused_andResumeGoesOnWithIt() async {
        let client = FakeLiveActivityClient(existingIDs: ["left", "older"])
        let controller = makeController(client)

        updatePaused(controller)
        await waitUntil { client.updates.count == 1 && client.endCalls.count == 1 }

        XCTAssertEqual(client.updatedIDs, ["left"])
        XCTAssertEqual(client.updates.first?.state, .init(
            status: .paused,
            distanceMeters: 30,
            speedMetersPerSecond: nil,
            timerStart: origin.addingTimeInterval(-7),
            pausedAt: origin
        ))
        XCTAssertNil(client.updates.first?.staleDate)
        XCTAssertEqual(client.existingIDs, ["left"])

        controller.start(activityType: "Running")
        controller.update(distanceMeters: 30, elapsedMillis: 7_000, speedMetersPerSecond: nil, isPaused: false)
        await waitUntil { client.updates.count == 2 }

        XCTAssertEqual(client.requestedTypes, [], "No second Live Activity")
        XCTAssertNil(client.updates.last?.state.pausedAt)
        XCTAssertNotNil(client.updates.last?.staleDate)
    }

    func test_anActivityThatIsEnding_isNotTakenOver() async {
        let client = FakeLiveActivityClient(existingIDs: ["left"])
        let controller = makeController(client)
        controller.end(distanceMeters: 30, elapsedMillis: 7_000, speedMetersPerSecond: nil)

        updatePaused(controller)
        await waitUntil { client.endCalls.count == 1 }

        XCTAssertEqual(client.updatedIDs, [])
    }

    func test_update_isSentToItsOwnActivityOnlyAndThrottled() async {
        let client = FakeLiveActivityClient(existingIDs: ["orphan"])
        let controller = makeController(client)
        controller.update(distanceMeters: 1, elapsedMillis: 1, speedMetersPerSecond: nil, isPaused: false)
        XCTAssertEqual(client.updatedIDs, [], "Nothing to update before start")
        controller.start(activityType: "Running")

        controller.update(distanceMeters: 1, elapsedMillis: 1, speedMetersPerSecond: nil, isPaused: false)
        controller.update(distanceMeters: 2, elapsedMillis: 2, speedMetersPerSecond: nil, isPaused: false)
        await waitUntil { !client.updatedIDs.isEmpty }

        XCTAssertEqual(client.updatedIDs, ["new-1"], "The second update falls inside the 5 s minimum")
    }

    func test_endAllLiveActivities_endsEveryExistingActivityImmediately() async {
        let client = FakeLiveActivityClient(existingIDs: ["a", "b"])

        await endAllLiveActivities(client: client)

        XCTAssertEqual(client.endCalls.map(\.id), ["a", "b"])
        XCTAssertTrue(client.endCalls.allSatisfy { $0.dismissal == .immediate && $0.finalState == nil })
        XCTAssertEqual(client.existingIDs, [])
    }

    // MARK: - The timer is drawn by the system from a start date; Paused holds it; stale marks old data

    private func startedController(_ client: FakeLiveActivityClient) -> TrackingLiveActivityController {
        let controller = makeController(client)
        controller.start(activityType: "Running")
        return controller
    }

    func test_start_requestsARunningTimerAtZeroWithNoStaleDateYet() {
        let client = FakeLiveActivityClient()

        _ = startedController(client)

        XCTAssertEqual(client.requested, [
            .init(
                state: .init(
                    status: .recording,
                    distanceMeters: 0,
                    speedMetersPerSecond: nil,
                    timerStart: origin,
                    pausedAt: nil
                ),
                staleDate: origin.addingTimeInterval(TrackingLiveActivityController.staleInterval)
            )
        ])
    }

    func test_update_whileRunning_anchorsTheTimerToNowMinusElapsedAndSetsAStaleDate() async {
        let client = FakeLiveActivityClient()
        let controller = startedController(client)
        clockNow = origin.addingTimeInterval(10)

        controller.update(distanceMeters: 30, elapsedMillis: 7_000, speedMetersPerSecond: 3, isPaused: false)
        await waitUntil { client.updates.count == 1 }

        XCTAssertEqual(client.updates, [
            .init(
                state: .init(
                    status: .recording,
                    distanceMeters: 30,
                    speedMetersPerSecond: 3,
                    timerStart: origin.addingTimeInterval(3),
                    pausedAt: nil
                ),
                staleDate: origin.addingTimeInterval(10 + TrackingLiveActivityController.staleInterval)
            )
        ])
    }

    func test_update_whilePaused_holdsTheTimerAtNowAndHasNoStaleDate() async {
        let client = FakeLiveActivityClient()
        let controller = startedController(client)
        clockNow = origin.addingTimeInterval(10)

        controller.update(distanceMeters: 30, elapsedMillis: 7_000, speedMetersPerSecond: nil, isPaused: true)
        await waitUntil { client.updates.count == 1 }

        XCTAssertEqual(client.updates, [
            .init(
                state: .init(
                    status: .paused,
                    distanceMeters: 30,
                    speedMetersPerSecond: nil,
                    timerStart: origin.addingTimeInterval(3),
                    pausedAt: origin.addingTimeInterval(10)
                ),
                staleDate: nil
            )
        ])
    }

    // MARK: - Waiting for the first fix (D5): held at 0:00, but not as a paused session

    func test_whileWaitingForTheFirstFix_theTimerStandsAtZeroAndTheActivityStaysLive() async {
        let client = FakeLiveActivityClient()
        let controller = makeController(client)

        controller.start(activityType: "Running", isWaitingForFirstFix: true)
        clockNow = origin.addingTimeInterval(30)
        uptimeNow = uptimeOrigin.advanced(by: .seconds(30))
        controller.update(
            distanceMeters: 0,
            elapsedMillis: 0,
            speedMetersPerSecond: nil,
            isPaused: false,
            isWaitingForFirstFix: true
        )
        controller.sendHeartbeat()
        await waitUntil { !client.updates.isEmpty }

        let atZero = TrackingActivityAttributes.ContentState(
            status: .waitingForFirstFix,
            distanceMeters: 0,
            speedMetersPerSecond: 0,
            timerStart: origin,
            pausedAt: origin
        )
        let staleInterval = TrackingLiveActivityController.staleInterval
        XCTAssertEqual(client.requested, [.init(state: atZero, staleDate: origin.addingTimeInterval(staleInterval))])
        XCTAssertEqual(
            client.updates,
            [.init(state: atZero, staleDate: origin.addingTimeInterval(30 + staleInterval))],
            "The heartbeat alone: nothing new to show, but unlike a paused session it has a stale date"
        )
    }

    func test_theFirstFix_startsTheTimerAtOnceFromZero() async {
        let client = FakeLiveActivityClient()
        let controller = makeController(client)
        controller.start(activityType: "Running", isWaitingForFirstFix: true)
        clockNow = origin.addingTimeInterval(30)
        // Right after a heartbeat: the change is sent all the same.
        controller.sendHeartbeat()

        controller.update(distanceMeters: 5, elapsedMillis: 0, speedMetersPerSecond: 1, isPaused: false)
        await waitUntil { client.updates.count == 2 }

        XCTAssertEqual(client.updates.last?.state.timerStart, origin.addingTimeInterval(30))
        XCTAssertNil(client.updates.last?.state.pausedAt, "The timer runs")
    }

    func test_update_whenTheWallClockGoesBack_isThrottledByTheMonotonicClockOnly() async {
        let client = FakeLiveActivityClient()
        let controller = startedController(client)
        controller.update(distanceMeters: 1, elapsedMillis: 1_000, speedMetersPerSecond: nil, isPaused: false)
        // The system time is set back an hour; 5.5 s pass on the monotonic clock.
        clockNow = origin.addingTimeInterval(-3_600)
        uptimeNow = uptimeOrigin.advanced(by: .milliseconds(5_500))

        controller.update(distanceMeters: 2, elapsedMillis: 6_500, speedMetersPerSecond: nil, isPaused: false)
        await waitUntil { client.updates.count == 2 }

        XCTAssertEqual(client.updates.map(\.state.distanceMeters), [1, 2])
    }

    func test_update_whenTheWallClockJumpsForward_isStillThrottledWithinFiveSeconds() async {
        let client = FakeLiveActivityClient()
        let controller = startedController(client)
        controller.update(distanceMeters: 1, elapsedMillis: 1_000, speedMetersPerSecond: nil, isPaused: false)
        // The system time jumps an hour forward; only 4.9 s pass on the monotonic clock.
        clockNow = origin.addingTimeInterval(3_600)
        uptimeNow = uptimeOrigin.advanced(by: .milliseconds(4_900))
        controller.update(distanceMeters: 2, elapsedMillis: 5_900, speedMetersPerSecond: nil, isPaused: false)
        uptimeNow = uptimeOrigin.advanced(by: .milliseconds(5_000))

        controller.update(distanceMeters: 3, elapsedMillis: 6_000, speedMetersPerSecond: nil, isPaused: false)
        await waitUntil { client.updates.count == 2 }

        // Only the update 5 s later on the monotonic clock is sent.
        XCTAssertEqual(client.updates.map(\.state.distanceMeters), [1, 3])
    }

    func test_update_pauseRightAfterARunningUpdate_isNotThrottled() async {
        let client = FakeLiveActivityClient()
        let controller = startedController(client)
        controller.update(distanceMeters: 1, elapsedMillis: 1_000, speedMetersPerSecond: nil, isPaused: false)
        clockNow = origin.addingTimeInterval(0.2)

        controller.update(distanceMeters: 1, elapsedMillis: 1_200, speedMetersPerSecond: nil, isPaused: true)
        await waitUntil { client.updates.count == 2 }

        XCTAssertEqual(client.updates.map(\.state.pausedAt), [nil, origin.addingTimeInterval(0.2)])
    }

    func test_end_freezesTheTimerAtTheEndOfTheSession() async {
        let client = FakeLiveActivityClient()
        let controller = startedController(client)
        clockNow = origin.addingTimeInterval(20)

        controller.end(distanceMeters: 50, elapsedMillis: 9_000, speedMetersPerSecond: nil)
        await waitUntil { client.endCalls.count == 1 }

        XCTAssertEqual(
            client.endCalls.first?.finalState,
            .init(
                status: .paused,
                distanceMeters: 50,
                speedMetersPerSecond: nil,
                timerStart: origin.addingTimeInterval(11),
                pausedAt: origin.addingTimeInterval(20)
            )
        )
    }
}
