//
//  TrackingViewModelDiscardElsewhereTests.swift
//  TrackingTests
//
//  A session discarded through the manager (`discardLiveOrStored()`), outside this screen: the shown tracking screen
//  leaves for the Route screen (`.dismissed`). The ends this screen makes itself do not leave this way. The Live
//  Activity's Stop did this until it asked with the stop sheet (`LiveActivityStopTests`).
//

import SharedKit
import TestSupport
import Tracking
import XCTest

@MainActor
final class TrackingViewModelDiscardElsewhereTests: TrackingTestCase {

    func test_aTrackingSessionDiscardedElsewhere_leavesTheScreen() async throws {
        let store = FakeTrackingSessionStore()
        let subject = makeSubject(updates: TrackingFixtures.movingUpdates, sessionStore: store)
        let viewModel = subject.viewModel
        let recorder = EventRecorder(viewModel.makeEventsStream())
        viewModel.onStartClicked()
        await waitUntil { viewModel.currentPath.count == TrackingFixtures.movingPath.count }

        try await subject.trackingSessionManager.discardLiveOrStored()
        await waitUntil { viewModel.isDiscarding }
        await recorder.stopAndDrain()

        XCTAssertEqual(recorder.events.filter(\.isDismissed).count, 1)
        XCTAssertTrue(viewModel.trackingState is TrackingStateIdle)
        XCTAssertNil(store.storedSession)
        XCTAssertFalse(viewModel.canFinish, "No finish card on the way out")
        XCTAssertTrue(
            subject.liveActivityClient.endCalls.isEmpty,
            "Who discards elsewhere ends the Live Activities; the screen does not"
        )
    }

    func test_aRestoredPausedSessionDiscardedElsewhere_leavesTheScreen() async throws {
        let paused = TrackingStatePaused(metrics: TrackingFixtures.metrics(path: TrackingFixtures.movingPath))
        let store = FakeTrackingSessionStore(stored: TrackingFixtures.storedSession(paused))
        let subject = makeSubject(sessionStore: store)
        let viewModel = subject.viewModel
        let recorder = EventRecorder(viewModel.makeEventsStream())
        _ = try await subject.trackingSessionManager.restore()
        await waitUntil { viewModel.canResume }

        try await subject.trackingSessionManager.discardLiveOrStored()
        await waitUntil { viewModel.isDiscarding }
        await recorder.stopAndDrain()

        XCTAssertEqual(recorder.events.filter(\.isDismissed).count, 1)
        XCTAssertNil(store.storedSession)
    }

    func test_theFinishCardsDiscard_doesNotLeaveThisWay() async {
        let subject = makeSubject(updates: TrackingFixtures.movingUpdates)
        let viewModel = subject.viewModel
        let recorder = EventRecorder(viewModel.makeEventsStream())
        viewModel.onStartClicked()
        await waitUntil { viewModel.currentPath.count == TrackingFixtures.movingPath.count }
        subject.trackingSessionManager.stop()
        await waitUntil { viewModel.canDiscardFinished }

        viewModel.onDiscardFinishedClicked()
        await waitUntil { viewModel.canStart }
        await recorder.stopAndDrain()

        XCTAssertTrue(recorder.events.filter(\.isDismissed).isEmpty)
        XCTAssertFalse(viewModel.isDiscarding)
    }

    func test_aSavedFinish_doesNotLeaveThisWay() async {
        let subject = makeSubject(
            updates: TrackingFixtures.movingUpdates,
            profile: UserProfile(weightKg: Self.weightKg)
        )
        let viewModel = subject.viewModel
        let recorder = EventRecorder(viewModel.makeEventsStream())
        viewModel.onStartClicked()
        await waitUntil {
            viewModel.currentPath.count == TrackingFixtures.movingPath.count && viewModel.calories != nil
        }
        subject.trackingSessionManager.stop()
        await waitUntil { viewModel.canFinish }

        var onSavedCallCount = 0
        viewModel.onFinishClicked(snapshotFilePath: nil) { onSavedCallCount += 1 }
        await waitUntil { onSavedCallCount == 1 && viewModel.trackingState is TrackingStateIdle }
        await recorder.stopAndDrain()

        XCTAssertTrue(recorder.events.filter(\.isDismissed).isEmpty)
        XCTAssertFalse(viewModel.isDiscarding)
    }
}
