//
//  TrackingViewModelLiveActivityTests.swift
//  TrackingTests
//
//  What the ViewModel hands the Live Activity controller, on a fake ActivityKit client: that Pause reaches
//  the Activity as a held timer, Resume as a running one, and Stop as the final totals.
//

import SharedKit
import TestSupport
import XCTest

@MainActor
final class TrackingViewModelLiveActivityTests: TrackingTestCase {

    func test_onPauseClicked_sendsAHeldTimerToTheLiveActivity() async {
        let subject = makeSubject(updates: TrackingFixtures.movingUpdates)
        let viewModel = subject.viewModel
        viewModel.onStartClicked()
        await waitUntil { viewModel.currentPath.count == TrackingFixtures.movingPath.count }
        await waitUntil { subject.liveActivityClient.updates.contains { $0.state.pausedAt == nil } }

        viewModel.onPauseClicked()

        await waitUntil { viewModel.trackingState is TrackingStatePaused }
        await waitUntil { subject.liveActivityClient.updates.last?.state.pausedAt != nil }
        XCTAssertNil(subject.liveActivityClient.updates.last?.staleDate, "A paused session sends no updates")
    }

    func test_onResumeClicked_sendsARunningTimerAgain() async {
        let subject = makeSubject(updates: TrackingFixtures.movingUpdates)
        let viewModel = subject.viewModel
        viewModel.onStartClicked()
        await waitUntil { viewModel.currentPath.count == TrackingFixtures.movingPath.count }
        viewModel.onPauseClicked()
        await waitUntil { subject.liveActivityClient.updates.last?.state.pausedAt != nil }

        viewModel.onResumeClicked()

        await waitUntil { viewModel.trackingState is TrackingStateTracking }
        await waitUntil { subject.liveActivityClient.updates.last?.state.pausedAt == nil }
        XCTAssertNotNil(subject.liveActivityClient.updates.last?.staleDate)
    }

    func test_aRestoredPausedSession_hasNoStaleDateUntilItResumes() async throws {
        let paused = TrackingStatePaused(metrics: TrackingFixtures.metrics(path: TrackingFixtures.movingPath))
        let subject = makeSubject(
            updates: TrackingFixtures.movingUpdates,
            sessionStore: FakeTrackingSessionStore(stored: TrackingFixtures.storedSession(paused))
        )
        let viewModel = subject.viewModel
        _ = try await subject.trackingSessionManager.restore()
        await waitUntil { viewModel.canResume }
        XCTAssertTrue(
            subject.liveActivityClient.requested.isEmpty && subject.liveActivityClient.updates.isEmpty,
            "A restored Paused session has no Live Activity, so nothing can turn stale"
        )

        viewModel.onResumeClicked()
        await waitUntil { viewModel.trackingState is TrackingStateTracking }

        XCTAssertNotNil(subject.liveActivityClient.requested.last?.staleDate, "Resume sets a stale date again")
        viewModel.onPauseClicked()
        await waitUntil { subject.liveActivityClient.updates.last?.state.pausedAt != nil }
        XCTAssertNil(subject.liveActivityClient.updates.last?.staleDate, "Paused again: the stale date is cleared")
    }

    func test_sessionFinishedByTheManager_endsTheLiveActivityOnce() async {
        let subject = makeSubject(updates: TrackingFixtures.movingUpdates)
        let viewModel = subject.viewModel
        viewModel.onStartClicked()
        await waitUntil { viewModel.currentPath.count == TrackingFixtures.movingPath.count }

        subject.trackingSessionManager.stop()

        await waitUntil { viewModel.trackingState is TrackingStateFinished }
        await waitUntil { !subject.liveActivityClient.endCalls.isEmpty }
        let ends = subject.liveActivityClient.endCalls
        XCTAssertEqual(ends.count, 1, "The Live Activity ends once")
        XCTAssertNotNil(ends.first?.finalState, "It ends with the final totals")
        XCTAssertGreaterThan(ends.first?.finalState?.distanceMeters ?? 0, 0)
    }

    /// Stop while Tracking: the final content shows no speed of the last fix, and its time runs up to the Stop
    /// (the manager's clock moves 10 s per reading, so the Stop comes 10 s after the last fix).
    func test_onStopClicked_endsWithTheTimeUpToTheStopAndNoSpeed() async {
        let subject = makeSubject(updates: TrackingFixtures.movingUpdates)
        let viewModel = subject.viewModel
        viewModel.onStartClicked()
        await waitUntil { viewModel.currentPath.count == TrackingFixtures.movingPath.count }
        let elapsedAtLastFix = viewModel.currentMetrics?.elapsedMillis ?? 0
        XCTAssertNotNil(viewModel.currentMetrics?.currentSpeedMetersPerSecond, "The last fix has a speed")

        viewModel.onStopClicked()

        await waitUntil { !subject.liveActivityClient.endCalls.isEmpty }
        guard let finalState = subject.liveActivityClient.endCalls.first?.finalState,
              let pausedAt = finalState.pausedAt else {
            return XCTFail("The Live Activity did not end with held final totals")
        }
        XCTAssertNil(finalState.currentSpeedMetersPerSecond, "A finished session shows no current speed")
        XCTAssertNil(viewModel.currentMetrics?.currentSpeedMetersPerSecond, "The finished panel's Speed is empty")
        let shownElapsedMillis = pausedAt.timeIntervalSince(finalState.timerStart) * 1000
        XCTAssertEqual(shownElapsedMillis, Double(elapsedAtLastFix + 10_000), accuracy: 1,
                       "The final time counts up to the Stop, not to the last fix")
    }

    func test_onStopClicked_endsTheLiveActivityOnce() async {
        let subject = makeSubject(updates: TrackingFixtures.movingUpdates)
        let viewModel = subject.viewModel
        viewModel.onStartClicked()
        await waitUntil { viewModel.currentPath.count == TrackingFixtures.movingPath.count }

        viewModel.onStopClicked()

        await waitUntil { !subject.liveActivityClient.endCalls.isEmpty }
        await Task.yield()
        XCTAssertEqual(subject.liveActivityClient.endCalls.count, 1)
    }
}
