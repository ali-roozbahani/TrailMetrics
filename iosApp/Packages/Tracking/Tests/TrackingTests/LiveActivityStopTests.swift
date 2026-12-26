//
//  LiveActivityStopTests.swift
//  TrackingTests
//
//  The Live Activity's Stop (`stopFromLiveActivity`, what the app target's StopTrackingIntent runs): it pauses the
//  session and asks with the stop sheet, keeps the session and its Live Activity, and ends the Live Activities when
//  there is no session. The Tracking screen it opens: `LiveActivityStopOfferTests`.
//

import SharedKit
import TestSupport
@testable import Tracking
import XCTest

@MainActor
final class LiveActivityStopTests: TrackingTestCase {

    private static let existingActivities = ["own", "orphan"]

    // MARK: - A session to stop

    func test_aRecordingSession_isPausedWithTheSheet_andStaysStoredWithItsLiveActivity() async throws {
        let store = FakeTrackingSessionStore()
        let subject = await makeRecordingSubject(sessionStore: store)
        let viewModel = subject.viewModel
        let client = FakeLiveActivityClient(existingIDs: Self.existingActivities)

        try await stopFromLiveActivity(trackingSessionManager: subject.trackingSessionManager, client: client)

        await waitUntil { viewModel.isStopSheetOpen }
        XCTAssertTrue(viewModel.trackingState is TrackingStatePaused)
        XCTAssertTrue(viewModel.canSaveStoppedSession)
        await waitUntil { store.storedSession?.state is TrackingStatePaused }
        XCTAssertEqual(store.clearCount, 0)
        XCTAssertTrue(client.endCalls.isEmpty)
        await waitUntil { subject.liveActivityClient.updates.last?.state.pausedAt != nil }
        XCTAssertTrue(subject.liveActivityClient.endCalls.isEmpty)

        viewModel.onStopSheetClosed()

        XCTAssertTrue(viewModel.trackingState is TrackingStateTracking, "Closing the sheet records on")
    }

    /// A process the system launched for the intent: nothing in memory, the session in the store.
    func test_aStoredSession_isRestoredPausedWithTheSheet_andClosingItLeavesItPaused() async throws {
        let store = storedPaused()
        let subject = makeSubject(sessionStore: store)
        let viewModel = subject.viewModel
        let client = FakeLiveActivityClient(existingIDs: Self.existingActivities)

        try await stopFromLiveActivity(trackingSessionManager: subject.trackingSessionManager, client: client)

        await waitUntil { viewModel.isStopSheetOpen }
        XCTAssertTrue(viewModel.trackingState is TrackingStatePaused)
        XCTAssertNotNil(store.storedSession)
        XCTAssertEqual(store.clearCount, 0)
        XCTAssertTrue(client.endCalls.isEmpty)

        viewModel.onStopSheetClosed()

        XCTAssertFalse(viewModel.isStopSheetOpen)
        XCTAssertTrue(viewModel.trackingState is TrackingStatePaused)
        XCTAssertEqual(subject.serviceLauncher.startCount, 0)
    }

    func test_aStopDuringARunningSave_leavesTheSavesAnswerInCharge() async throws {
        let store = FakeTrackingSessionStore()
        let subject = makeSubject(updates: TrackingFixtures.movingUpdates, sessionStore: store)
        let viewModel = subject.viewModel
        viewModel.onScreenShown()
        await waitUntil {
            viewModel.currentPath.count == TrackingFixtures.movingPath.count && !viewModel.isLoadingUserProfile
        }
        viewModel.onStopClicked()
        // Without a loaded profile the save reads it again: holding that read holds the save.
        subject.userProfileRepository.setProfile(UserProfile(weightKg: Self.weightKg))
        subject.userProfileRepository.holdReads()
        var onSavedCallCount = 0
        viewModel.onFinishClicked(snapshotFilePath: nil) { onSavedCallCount += 1 }
        await waitUntil { subject.userProfileRepository.getUserProfileCallCount == 2 }
        let client = FakeLiveActivityClient(existingIDs: Self.existingActivities)

        try await stopFromLiveActivity(trackingSessionManager: subject.trackingSessionManager, client: client)
        XCTAssertTrue(viewModel.isStopSheetBusy)
        subject.userProfileRepository.releaseReads()
        await waitUntil { onSavedCallCount == 1 }
        // The screen leaves now. A Stop that comes this late finds no session.
        try await stopFromLiveActivity(trackingSessionManager: subject.trackingSessionManager, client: client)
        await Task.yield()

        XCTAssertNil(subject.trackingSessionManager.stopRequest.value)
        XCTAssertFalse(viewModel.isStopSheetOpen, "No sheet over a screen that leaves")
        XCTAssertTrue(viewModel.trackingState is TrackingStateIdle)
        XCTAssertNil(store.storedSession)
        XCTAssertEqual(subject.activityHistoryRepository.savedActivities.count, 1)
    }

    // MARK: - No session to stop

    func test_withNoSession_everyLiveActivityEnds_andNothingIsAsked() async throws {
        let subject = makeSubject()
        let client = FakeLiveActivityClient(existingIDs: Self.existingActivities)

        try await stopFromLiveActivity(trackingSessionManager: subject.trackingSessionManager, client: client)

        XCTAssertNil(subject.trackingSessionManager.stopRequest.value)
        XCTAssertEqual(client.endCalls.map(\.id), Self.existingActivities)
    }

    func test_aFinishedSession_isKeptForItsCard_andEveryLiveActivityEnds() async throws {
        let store = FakeTrackingSessionStore()
        let subject = await makeFinishedSubject(sessionStore: store)
        let client = FakeLiveActivityClient(existingIDs: Self.existingActivities)

        try await stopFromLiveActivity(trackingSessionManager: subject.trackingSessionManager, client: client)

        XCTAssertNil(subject.trackingSessionManager.stopRequest.value)
        XCTAssertTrue(subject.viewModel.canFinish)
        XCTAssertEqual(store.clearCount, 0)
        XCTAssertEqual(client.endCalls.map(\.id), Self.existingActivities)
    }

    // MARK: - Failures

    func test_aFailedRead_isThrown_keepsTheStoredSession_andEndsEveryLiveActivity() async {
        let store = storedPaused()
        store.setLoadFailing(true)
        let subject = makeSubject(sessionStore: store)
        let client = FakeLiveActivityClient(existingIDs: Self.existingActivities)

        do {
            try await stopFromLiveActivity(trackingSessionManager: subject.trackingSessionManager, client: client)
            XCTFail("Expected the failed read to reach the system")
        } catch {
            // expected
        }

        XCTAssertTrue(subject.trackingSessionManager.currentState.value is TrackingStateIdle)
        XCTAssertNil(subject.trackingSessionManager.stopRequest.value)
        XCTAssertNotNil(store.storedSession, "The next launch offers the session")
        XCTAssertEqual(store.clearCount, 0)
        XCTAssertEqual(client.endCalls.map(\.id), Self.existingActivities)
    }

    func test_noManager_endsEveryLiveActivity_andThrowsNotStarted() async {
        let client = FakeLiveActivityClient(existingIDs: Self.existingActivities)

        do {
            try await stopFromLiveActivity(trackingSessionManager: nil, client: client)
            XCTFail("Expected StopTrackingIntentError.notStarted")
        } catch StopTrackingIntentError.notStarted {
            // expected
        } catch {
            XCTFail("Expected StopTrackingIntentError.notStarted, got \(error)")
        }

        XCTAssertEqual(client.endCalls.map(\.id), Self.existingActivities)
    }

    private func storedPaused() -> FakeTrackingSessionStore {
        let paused = TrackingStatePaused(metrics: TrackingFixtures.metrics(path: TrackingFixtures.movingPath))
        return FakeTrackingSessionStore(stored: TrackingFixtures.storedSession(paused))
    }
}
