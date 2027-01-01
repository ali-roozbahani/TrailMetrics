//
//  LiveActivityControlsTests.swift
//  TrackingTests
//
//  Pause and Resume of the Live Activity (`pauseFromLiveActivity`, `resumeFromLiveActivity`, what the app target's
//  intents run), with the Tracking screen open and in a process the system launched for the button, which has none.
//

import SharedKit
import TestSupport
@testable import Tracking
import XCTest

@MainActor
final class LiveActivityControlsTests: TrackingTestCase {

    private func pause(_ subject: TrackingSubject) async throws {
        try await pauseFromLiveActivity(
            trackingSessionManager: subject.trackingSessionManager,
            client: subject.liveActivityClient,
            owner: subject.liveActivityOwner
        )
    }

    private func resume(_ subject: TrackingSubject) async throws {
        try await resumeFromLiveActivity(
            trackingSessionManager: subject.trackingSessionManager,
            client: subject.liveActivityClient,
            owner: subject.liveActivityOwner
        )
    }

    // MARK: - The Tracking screen is open

    /// No wait: the process can be suspended as soon as the intent has ended.
    func test_pauseThenResume_areOnTheScreenAndInTheLiveActivityWhenTheIntentEnds() async throws {
        let subject = await makeRecordingSubject()
        let client = subject.liveActivityClient

        try await pause(subject)

        XCTAssertTrue(subject.viewModel.canResume)
        XCTAssertEqual(client.updates.last?.state.status, .paused)
        XCTAssertNil(client.updates.last?.staleDate, "It can be resumed for as long as it is paused")
        let metrics = try XCTUnwrap(subject.viewModel.currentMetrics)
        XCTAssertEqual(
            client.updates.last?.state.speedMetersPerSecond ?? 0,
            metrics.distanceMeters / (Double(metrics.elapsedMillis) / 1000),
            accuracy: 0.01,
            "The session's average"
        )

        try await resume(subject)

        XCTAssertTrue(subject.viewModel.canPause)
        XCTAssertEqual(client.updates.last?.state.status, .recording)
        XCTAssertNotNil(client.updates.last?.staleDate)
        XCTAssertEqual(client.requested.count, 1, "The same Live Activity goes on")
        XCTAssertNil(subject.liveActivityOwner.withoutScreen)
    }

    func test_aSecondTap_changesNothing() async throws {
        let subject = await makeRecordingSubject()
        try await pause(subject)
        let paused = subject.trackingSessionManager.currentState.value
        let sentCount = subject.liveActivityClient.updates.count

        try await pause(subject)

        XCTAssertTrue((subject.trackingSessionManager.currentState.value as AnyObject).isEqual(paused))
        XCTAssertEqual(subject.liveActivityClient.updates.count, sentCount)

        try await resume(subject)
        let startCount = subject.serviceLauncher.startCount
        try await resume(subject)

        XCTAssertEqual(subject.serviceLauncher.startCount, startCount)
    }

    func test_pauseWhileWaitingForTheFirstFix_doesNothing() async throws {
        let subject = makeSubject()
        subject.viewModel.onScreenShown()

        try await pause(subject)

        XCTAssertTrue(subject.viewModel.isWaitingForFirstFix)
        XCTAssertEqual(subject.liveActivityClient.requested.first?.state.status, .waitingForFirstFix)
        XCTAssertEqual(subject.liveActivityClient.requested.first?.state.speedMetersPerSecond, 0)
    }

    func test_resume_closesTheOpenStopSheet() async throws {
        let subject = await makeStoppedSubject()

        try await resume(subject)

        XCTAssertFalse(subject.viewModel.isStopSheetOpen)
        XCTAssertTrue(subject.viewModel.canPause)
    }

    func test_resumeWhileTheSessionIsSaved_doesNothing_andTheActivityIsSavedOnce() async throws {
        let subject = makeSubject(updates: TrackingFixtures.movingUpdates)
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

        try await resume(subject)

        XCTAssertTrue(subject.trackingSessionManager.currentState.value is TrackingStatePaused)
        subject.userProfileRepository.releaseReads()
        await waitUntil { onSavedCallCount == 1 }
        XCTAssertTrue(subject.trackingSessionManager.currentState.value is TrackingStateIdle)
        XCTAssertEqual(subject.activityHistoryRepository.savedActivities.count, 1)
        await waitUntil { !subject.trackingSessionManager.sessionSave.isRunning.value.boolValue }
    }

    func test_resumeAfterAFailedSave_works_andTheNextSaveTakesANewPicture() async throws {
        let repository = FakeActivityHistoryRepository()
        repository.setFailing(true)
        let subject = await makeStoppedSubject(activityHistoryRepository: repository)
        subject.viewModel.onFinishClicked(snapshotFilePath: "/nowhere/picture.png") {}
        await waitUntil { !subject.viewModel.isSaveRunning }
        XCTAssertNotNil(subject.viewModel.pictureForRetry)
        await waitUntil { !subject.trackingSessionManager.sessionSave.isRunning.value.boolValue }

        try await resume(subject)

        XCTAssertTrue(subject.viewModel.canPause)
        XCTAssertNil(subject.viewModel.pictureForRetry, "It lacks what is recorded from now on")
    }

    // MARK: - No Tracking screen: a process launched for the button

    private struct Launched {
        let subject: TrackingSubject
        let client: FakeLiveActivityClient
        /// Of its own: the subject's ViewModel is not registered here, as in a process with no screen.
        let owner = LiveActivityOwner()
    }

    private func launched(
        stored state: TrackingState,
        updates: [any LocationUpdate] = TrackingFixtures.movingUpdates
    ) -> Launched {
        Launched(
            subject: makeSubject(
                updates: updates,
                sessionStore: FakeTrackingSessionStore(stored: TrackingFixtures.storedSession(state))
            ),
            client: FakeLiveActivityClient(existingIDs: ["left"])
        )
    }

    private func resume(_ launched: Launched) async throws {
        try await resumeFromLiveActivity(
            trackingSessionManager: launched.subject.trackingSessionManager,
            client: launched.client,
            owner: launched.owner
        )
    }

    private var storedMetrics: TrackingMetrics { TrackingFixtures.metrics(path: TrackingFixtures.movingPath) }

    func test_resumeWithoutAScreen_recordsOn_andKeepsTheLiveActivityUpToDate() async throws {
        let launched = launched(stored: TrackingStatePaused(metrics: storedMetrics))

        try await resume(launched)

        XCTAssertTrue(launched.subject.trackingSessionManager.currentState.value is TrackingStateTracking)
        XCTAssertEqual(launched.subject.serviceLauncher.startCount, 1)
        XCTAssertEqual(launched.client.updates.last?.state.status, .recording)
        XCTAssertNotNil(launched.client.updates.last?.staleDate)
        XCTAssertEqual(Set(launched.client.updatedIDs), ["left"])
        XCTAssertTrue(launched.client.requested.isEmpty, "No second Live Activity")

        try await pauseFromLiveActivity(
            trackingSessionManager: launched.subject.trackingSessionManager,
            client: launched.client,
            owner: launched.owner
        )

        XCTAssertEqual(launched.client.updates.last?.state.status, .paused)
        XCTAssertNil(launched.client.updates.last?.staleDate)
    }

    /// The process ended while recording and its Live Activity still shows Pause: the stored session comes back paused.
    func test_pauseWithoutAScreen_showsTheStoredSessionPaused() async throws {
        let launched = launched(stored: TrackingStateTracking(metrics: storedMetrics))

        try await pauseFromLiveActivity(
            trackingSessionManager: launched.subject.trackingSessionManager,
            client: launched.client,
            owner: launched.owner
        )

        XCTAssertTrue(launched.subject.trackingSessionManager.currentState.value is TrackingStatePaused)
        XCTAssertEqual(launched.client.updates.last?.state.status, .paused)
        XCTAssertEqual(launched.subject.serviceLauncher.startCount, 0)
    }

    func test_aSessionThatEndsWithoutAScreen_endsItsLiveActivityOnceWithTheTotals() async throws {
        let launched = launched(stored: TrackingStatePaused(metrics: storedMetrics), updates: [])
        try await resume(launched)

        launched.subject.trackingSessionManager.stop()

        await waitUntil { !launched.client.endCalls.isEmpty }
        await Task.yield()
        XCTAssertEqual(launched.client.endCalls.count, 1)
        XCTAssertEqual(launched.client.endCalls.first?.finalState?.distanceMeters, storedMetrics.distanceMeters)
    }

    func test_aScreenThatOpens_takesTheLiveActivityOver() async throws {
        let launched = launched(stored: TrackingStatePaused(metrics: storedMetrics), updates: [])
        try await resume(launched)
        XCTAssertNotNil(launched.owner.withoutScreen)

        let screen = launched.subject.makeAnotherScreen(client: launched.client, owner: launched.owner)
        XCTAssertNil(launched.owner.withoutScreen, "Two updaters would overwrite each other")
        await waitUntil { screen.canPause }
        screen.onPauseClicked()

        await waitUntil { launched.client.updates.last?.state.status == .paused }
        XCTAssertEqual(Set(launched.client.updatedIDs), ["left"])
        XCTAssertTrue(launched.client.requested.isEmpty)
    }

    /// The launch offers the session the button resumed, and nothing ends its Live Activity.
    func test_openingTheAppAfterResumeWithoutAScreen_offersTheRecordingSession() async throws {
        let launched = launched(stored: TrackingStatePaused(metrics: storedMetrics), updates: [])
        try await resume(launched)
        var endCount = 0
        let model = SavedSessionOfferModel(trackingSessionManager: launched.subject.trackingSessionManager) {
            endCount += 1
        }

        await model.restoreOnce()

        XCTAssertEqual(model.takeOffer(isTrackingOpen: false)?.startPoint, TrackingFixtures.startPoint)
        XCTAssertEqual(endCount, 0)
        XCTAssertTrue(launched.subject.trackingSessionManager.currentState.value is TrackingStateTracking)
    }

    // MARK: - No session, failures

    private typealias Button = @MainActor (TrackingSessionManager?, LiveActivityClient, LiveActivityOwner) async throws
        -> Void

    private var bothButtons: [Button] {
        [pauseFromLiveActivity(trackingSessionManager:client:owner:),
         resumeFromLiveActivity(trackingSessionManager:client:owner:)]
    }

    func test_withNoSession_bothButtonsEndEveryLiveActivity_andStartNothing() async throws {
        for button in bothButtons {
            let subject = makeSubject()
            let client = FakeLiveActivityClient(existingIDs: ["left", "older"])

            try await button(subject.trackingSessionManager, client, LiveActivityOwner())

            XCTAssertEqual(client.endCalls.map(\.id), ["left", "older"])
            XCTAssertEqual(subject.serviceLauncher.startCount, 0)
        }
    }

    func test_aFailedRead_isThrown_keepsTheStoredSession_andEndsEveryLiveActivity() async {
        for button in bothButtons {
            let store = FakeTrackingSessionStore(
                stored: TrackingFixtures.storedSession(TrackingStatePaused(metrics: storedMetrics))
            )
            store.setLoadFailing(true)
            let subject = makeSubject(sessionStore: store)
            let client = FakeLiveActivityClient(existingIDs: ["left"])

            do {
                try await button(subject.trackingSessionManager, client, LiveActivityOwner())
                XCTFail("Expected the failed read to reach the system")
            } catch {
                // expected
            }

            XCTAssertNotNil(store.storedSession)
            XCTAssertEqual(client.endCalls.map(\.id), ["left"])
            XCTAssertEqual(subject.serviceLauncher.startCount, 0)
        }
    }
}
