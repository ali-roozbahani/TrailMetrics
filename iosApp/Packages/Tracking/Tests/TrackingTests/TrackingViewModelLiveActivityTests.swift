//
//  TrackingViewModelLiveActivityTests.swift
//  TrackingTests
//
//  What the ViewModel hands the Live Activity controller, on a fake ActivityKit client: that Pause reaches
//  the Activity as a held timer, Resume as a running one, that it stays while the stop sheet
//  is open, and that Save and Discard end it with the final totals.
//

import SharedKit
import TestSupport
import XCTest

@MainActor
final class TrackingViewModelLiveActivityTests: TrackingTestCase {

    func test_whileWaitingForTheFirstFix_theLiveActivityStandsAtZero_andRunsFromTheFixOn() async throws {
        let locationRepository = ChangingLocationRepository(location: TrackingFixtures.startPoint, updates: [])
        let subject = makeSubject(changingLocationRepository: locationRepository)
        subject.viewModel.onScreenShown()

        let requested = try XCTUnwrap(subject.liveActivityClient.requested.first)
        XCTAssertEqual(requested.state.pausedAt, requested.state.timerStart, "Held at 0:00")
        XCTAssertNotNil(requested.staleDate, "Not a paused session")

        locationRepository.setUpdates(TrackingFixtures.movingUpdates)
        // Collects again.
        subject.trackingSessionManager.resume()

        await waitUntil { !subject.liveActivityClient.updates.isEmpty }
        XCTAssertNil(subject.liveActivityClient.updates.first?.state.pausedAt)
        XCTAssertEqual(subject.liveActivityClient.requested.count, 1)
    }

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

    /// Discard after Stop: the final content shows no speed of the last fix, and its time runs up to the Stop
    /// (the manager's clock moves 10 s per reading, so the Stop comes 10 s after the last fix).
    func test_discardAfterStop_endsWithTheTimeUpToTheStopAndNoSpeed() async {
        let subject = makeSubject(updates: TrackingFixtures.movingUpdates)
        let viewModel = subject.viewModel
        viewModel.onStartClicked()
        await waitUntil { viewModel.currentPath.count == TrackingFixtures.movingPath.count }
        let elapsedAtLastFix = viewModel.currentMetrics?.elapsedMillis ?? 0
        XCTAssertNotNil(viewModel.currentMetrics?.currentSpeedMetersPerSecond, "The last fix has a speed")
        viewModel.onStopClicked()
        XCTAssertNil(viewModel.currentMetrics?.currentSpeedMetersPerSecond, "The paused panel's Speed is empty")

        viewModel.onDiscardClicked()

        await waitUntil { !subject.liveActivityClient.endCalls.isEmpty }
        guard let finalState = subject.liveActivityClient.endCalls.first?.finalState,
              let pausedAt = finalState.pausedAt else {
            return XCTFail("The Live Activity did not end with held final totals")
        }
        XCTAssertEqual(
            finalState.speedMetersPerSecond ?? 0,
            finalState.distanceMeters / (Double(elapsedAtLastFix + 10_000) / 1000),
            accuracy: 0.01,
            "The session's average, not the speed of the last fix"
        )
        let shownElapsedMillis = pausedAt.timeIntervalSince(finalState.timerStart) * 1000
        XCTAssertEqual(shownElapsedMillis, Double(elapsedAtLastFix + 10_000), accuracy: 1,
                       "The final time counts up to the Stop, not to the last fix")
    }

    func test_whileTheStopSheetIsOpen_theLiveActivityStaysAndShowsPaused() async {
        let subject = await makeStoppedSubject()

        await waitUntil { subject.liveActivityClient.updates.last?.state.pausedAt != nil }
        await Task.yield()
        XCTAssertTrue(subject.liveActivityClient.endCalls.isEmpty)

        subject.viewModel.onStopSheetClosed()

        await waitUntil { subject.liveActivityClient.updates.last?.state.pausedAt == nil }
        XCTAssertTrue(subject.liveActivityClient.endCalls.isEmpty)
        XCTAssertEqual(subject.liveActivityClient.requested.count, 1, "The same Live Activity goes on")
    }

    func test_discardInTheStopSheet_endsTheLiveActivityOnce() async {
        let subject = await makeStoppedSubject()

        subject.viewModel.onDiscardClicked()

        await waitUntil { subject.viewModel.trackingState is TrackingStateIdle }
        await waitUntil { !subject.liveActivityClient.endCalls.isEmpty }
        await Task.yield()
        XCTAssertEqual(subject.liveActivityClient.endCalls.count, 1)
    }

    func test_saveInTheStopSheet_endsTheLiveActivityOnceWithTheTotals() async {
        let subject = await makeStoppedSubject()
        let savedDistance = subject.viewModel.currentMetrics?.distanceMeters

        var onSavedCallCount = 0
        subject.viewModel.onFinishClicked(snapshotFilePath: nil) { onSavedCallCount += 1 }

        await waitUntil { onSavedCallCount == 1 }
        await waitUntil { !subject.liveActivityClient.endCalls.isEmpty }
        await Task.yield()
        XCTAssertEqual(subject.liveActivityClient.endCalls.count, 1)
        XCTAssertEqual(subject.liveActivityClient.endCalls.first?.finalState?.distanceMeters, savedDistance)
    }

    func test_aFailedSaveInTheStopSheet_keepsTheLiveActivity() async {
        let activityHistoryRepository = FakeActivityHistoryRepository()
        activityHistoryRepository.setFailing(true)
        let subject = await makeStoppedSubject(activityHistoryRepository: activityHistoryRepository)
        let recorder = EventRecorder(subject.viewModel.makeEventsStream())
        defer { recorder.stop() }

        subject.viewModel.onFinishClicked(snapshotFilePath: nil) {}

        await waitUntil { !recorder.events.isEmpty }
        await Task.yield()
        XCTAssertTrue(subject.liveActivityClient.endCalls.isEmpty)
    }
}
