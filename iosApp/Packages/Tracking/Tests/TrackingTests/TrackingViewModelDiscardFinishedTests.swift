//
//  TrackingViewModelDiscardFinishedTests.swift
//  TrackingTests
//
//  Discard of a Finished session: offered for Finished only (`domain`'s `canDiscard`), it deletes the session
//  without saving it and tells the View to leave (it returns true; the View calls `dismiss()`).
//

import SharedKit
import TestSupport
import Tracking
import XCTest

@MainActor
final class TrackingViewModelDiscardFinishedTests: TrackingTestCase {

    /// A session with a loaded profile and both moving fixes, finished by the manager as at the route's end.
    private func makeSessionFinishedByTheManager(sessionStore: FakeTrackingSessionStore) async -> TrackingSubject {
        let subject = makeSubject(
            updates: TrackingFixtures.movingUpdates,
            profile: UserProfile(weightKg: Self.weightKg),
            sessionStore: sessionStore
        )
        let viewModel = subject.viewModel
        viewModel.onStartClicked()
        await waitUntil {
            viewModel.currentPath.count == TrackingFixtures.movingPath.count && viewModel.calories != nil
        }
        subject.trackingSessionManager.stop()
        await waitUntil { viewModel.canFinish }
        return subject
    }

    func test_canDiscardFinished_isOfferedForAFinishedSessionOnly() async {
        let subject = makeSubject(updates: TrackingFixtures.movingUpdates)
        let viewModel = subject.viewModel
        XCTAssertFalse(viewModel.canDiscardFinished, "idle")

        viewModel.onStartClicked()
        await waitUntil { viewModel.currentPath.count == TrackingFixtures.movingPath.count }
        XCTAssertFalse(viewModel.canDiscardFinished, "tracking")

        viewModel.onPauseClicked()
        await waitUntil { viewModel.trackingState is TrackingStatePaused }
        XCTAssertFalse(viewModel.canDiscardFinished, "paused")

        viewModel.onStopClicked()
        XCTAssertFalse(viewModel.canDiscardFinished, "paused with the stop sheet open")

        await finishAsAtTheRouteEnd(subject)
        XCTAssertTrue(viewModel.canDiscardFinished, "finished")
        XCTAssertTrue(viewModel.canFinish, "finished")
    }

    func test_onDiscardFinishedClicked_clearsTheStoredSessionAndTellsTheViewToLeave() async {
        let store = FakeTrackingSessionStore()
        let subject = await makeSessionFinishedByTheManager(sessionStore: store)
        let viewModel = subject.viewModel
        XCTAssertNotNil(store.storedSession)

        let leaves = viewModel.onDiscardFinishedClicked()
        XCTAssertTrue(leaves, "The View leaves for the previous screen")
        XCTAssertTrue(viewModel.trackingState is TrackingStateFinished, "The discard has not run yet")
        XCTAssertFalse(viewModel.canFinish, "No Finish while the discard runs")
        await waitUntil { viewModel.trackingState is TrackingStateIdle }

        XCTAssertEqual(store.clearCount, 1)
        XCTAssertNil(store.storedSession)
        XCTAssertTrue(subject.activityHistoryRepository.savedActivities.isEmpty)
        XCTAssertFalse(viewModel.canFinish)
        XCTAssertFalse(viewModel.canDiscardFinished)
        XCTAssertTrue(viewModel.canStart, "The shared manager is Idle: the next screen can start a session")
    }

    func test_onDiscardFinishedClicked_forARestoredFinishedSession_clearsItAndANewSessionStarts() async {
        let finished = TrackingStateFinished(metrics: TrackingFixtures.metrics(path: TrackingFixtures.movingPath))
        let store = FakeTrackingSessionStore(stored: TrackingFixtures.storedSession(finished))
        let subject = makeSubject(updates: TrackingFixtures.movingUpdates, sessionStore: store)
        let viewModel = subject.viewModel
        do {
            _ = try await subject.trackingSessionManager.restore()
        } catch {
            return XCTFail("restore() must not fail: \(error)")
        }
        await waitUntil { viewModel.canDiscardFinished }

        XCTAssertTrue(viewModel.onDiscardFinishedClicked())
        await waitUntil { viewModel.trackingState is TrackingStateIdle }
        XCTAssertNil(store.storedSession)

        // The screen leaves, but the shared manager is Idle: a Start begins a new session.
        viewModel.onStartClicked()
        await waitUntil { viewModel.trackingState is TrackingStateTracking }
        XCTAssertTrue(viewModel.canPause)
    }

    func test_onDiscardFinishedClicked_twice_discardsOnce() async {
        let store = FakeTrackingSessionStore()
        let subject = await makeSessionFinishedByTheManager(sessionStore: store)
        let viewModel = subject.viewModel

        XCTAssertTrue(viewModel.onDiscardFinishedClicked())
        XCTAssertFalse(viewModel.canDiscardFinished, "Not offered again while the discard runs")
        XCTAssertFalse(viewModel.onDiscardFinishedClicked(), "A second confirmation neither discards nor leaves")
        await waitUntil { viewModel.trackingState is TrackingStateIdle }

        XCTAssertEqual(store.clearCount, 1)
    }

    func test_onDiscardFinishedClicked_whileTracking_doesNothing() async {
        let store = FakeTrackingSessionStore()
        let subject = makeSubject(updates: TrackingFixtures.movingUpdates, sessionStore: store)
        let viewModel = subject.viewModel
        viewModel.onStartClicked()
        await waitUntil { viewModel.currentPath.count == TrackingFixtures.movingPath.count }

        XCTAssertFalse(viewModel.onDiscardFinishedClicked(), "Nothing to discard: the View stays")

        XCTAssertTrue(viewModel.trackingState is TrackingStateTracking)
        XCTAssertEqual(store.clearCount, 0)
        XCTAssertEqual(subject.serviceLauncher.stopCount, 0)
    }

    func test_onDiscardFinishedClicked_whileAFinishSaves_doesNothingAndTheSaveClearsOnce() async {
        let store = FakeTrackingSessionStore()
        let subject = await makeSessionFinishedByTheManager(sessionStore: store)
        let viewModel = subject.viewModel

        var onSavedCallCount = 0
        viewModel.onFinishClicked(snapshotFilePath: nil) { onSavedCallCount += 1 }
        XCTAssertFalse(viewModel.canDiscardFinished, "Not offered while the save runs")
        XCTAssertFalse(viewModel.onDiscardFinishedClicked(), "A Finish saves it: the View does not leave by Discard")
        await waitUntil { onSavedCallCount > 0 }

        XCTAssertEqual(subject.activityHistoryRepository.savedActivities.count, 1)
        XCTAssertEqual(store.clearCount, 1)
    }

    func test_onDiscardFinishedClicked_whileThePictureOfAFinishIsTaken_doesNothing() async {
        let store = FakeTrackingSessionStore()
        let viewModel = await makeSessionFinishedByTheManager(sessionStore: store).viewModel
        viewModel.onSaveClicked(requestPicture: {}, onSaved: {})

        XCTAssertFalse(viewModel.onDiscardFinishedClicked())

        XCTAssertEqual(store.clearCount, 0)
    }

    func test_canDiscardFinished_isFalseWhileTheScreenLeavesThroughTheStopSheetsDiscard() async {
        let subject = makeSubject(updates: TrackingFixtures.movingUpdates)
        let viewModel = subject.viewModel
        viewModel.onStartClicked()
        await waitUntil { viewModel.currentPath.count == TrackingFixtures.movingPath.count }

        viewModel.onStopClicked()

        viewModel.onDiscardClicked()

        XCTAssertFalse(viewModel.canDiscardFinished)
        await waitUntil { viewModel.trackingState is TrackingStateIdle }
        XCTAssertFalse(viewModel.canDiscardFinished)
    }
}
