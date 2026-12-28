//
//  TrackingViewModelStopSheetTests.swift
//  TrackingTests
//
//  The stop sheet (design/tracking/spec.md, tracking.stop-sheet and tracking.stop-sheet-short): what Stop opens, what
//  each answer does to the session and to its stored copy, and that nothing changes the session while it is saved.
//

import Combine
import Foundation
import SharedKit
import TestSupport
import Tracking
import XCTest

@MainActor
final class TrackingViewModelStopSheetTests: TrackingTestCase {

    // MARK: - A value the observation does not see

    /// The request was opened and withdrawn before the observation had a turn: to it nothing has changed.
    func test_aRequestThatIsWithdrawnAtOnce_closesTheSheet() async throws {
        let subject = await makeRecordingSubject()
        let viewModel = subject.viewModel
        viewModel.onPauseClicked()
        await waitUntil { viewModel.trackingState is TrackingStatePaused }

        // The observation mostly has its turn between the two calls, and misses the request in a few of the rounds.
        for _ in 0..<150 {
            viewModel.onStopClicked()
            subject.trackingSessionManager.closeStopRequest()
            try await Task.sleep(for: .milliseconds(10))
            await waitUntil { !viewModel.isStopSheetOpen }
            guard !viewModel.isStopSheetOpen else { return }
        }
        XCTAssertTrue(viewModel.trackingState is TrackingStatePaused)
    }

    // MARK: - Closing the sheet and Resume

    func test_closingTheSheet_openedFromRecording_recordsOn() async {
        let subject = await makeStoppedSubject()
        let viewModel = subject.viewModel
        XCTAssertEqual(subject.locationRepository.observeCallCount, 1)

        viewModel.onStopSheetClosed()

        XCTAssertFalse(viewModel.isStopSheetOpen)
        XCTAssertTrue(viewModel.trackingState is TrackingStateTracking)
        await waitUntil { subject.locationRepository.observeCallCount == 2 }
    }

    func test_closingTheSheet_openedFromPaused_staysPaused() async {
        let subject = await makeRecordingSubject()
        let viewModel = subject.viewModel
        viewModel.onPauseClicked()
        await waitUntil { viewModel.trackingState is TrackingStatePaused }
        viewModel.onStopClicked()

        viewModel.onStopSheetClosed()

        XCTAssertFalse(viewModel.isStopSheetOpen)
        XCTAssertTrue(viewModel.trackingState is TrackingStatePaused)
        XCTAssertTrue(viewModel.canResume)
    }

    func test_resumeInTheSheet_openedFromPaused_records() async {
        let subject = await makeRecordingSubject()
        let viewModel = subject.viewModel
        viewModel.onPauseClicked()
        await waitUntil { viewModel.trackingState is TrackingStatePaused }
        viewModel.onStopClicked()

        viewModel.onResumeClicked()

        XCTAssertFalse(viewModel.isStopSheetOpen)
        XCTAssertTrue(viewModel.trackingState is TrackingStateTracking)
    }

    /// SwiftUI may report a sheet that Resume closed as closed by the user too.
    func test_aCloseReportedAfterResume_changesNothing() async {
        let viewModel = await makeStoppedSubject().viewModel
        viewModel.onResumeClicked()

        viewModel.onStopSheetClosed()

        XCTAssertTrue(viewModel.trackingState is TrackingStateTracking)
        XCTAssertFalse(viewModel.isStopSheetOpen)
    }

    // MARK: - From which distance on

    func test_save_isOfferedFrom200Metres() async throws {
        for (distance, canSave) in [(199.9, false), (200, true)] {
            let subject = try await makeRestoredSubject(distanceMeters: distance)

            subject.viewModel.onStopClicked()

            XCTAssertTrue(subject.viewModel.isStopSheetOpen, "\(distance) m")
            XCTAssertEqual(subject.viewModel.canSaveStoppedSession, canSave, "\(distance) m")
        }
    }

    func test_saveUnder200Metres_takesNoPictureAndSavesNothing() async throws {
        let subject = try await makeRestoredSubject(distanceMeters: 199.9)
        subject.viewModel.onStopClicked()

        var pictureRequestCount = 0
        subject.viewModel.onSaveClicked(requestPicture: { pictureRequestCount += 1 }, onSaved: {})
        subject.viewModel.onFinishClicked(snapshotFilePath: nil) {}
        await Task.yield()

        XCTAssertEqual(pictureRequestCount, 0)
        XCTAssertTrue(subject.activityHistoryRepository.savedActivities.isEmpty)
        XCTAssertFalse(subject.viewModel.isStopSheetBusy, "Resume and Discard still work")
    }

    // MARK: - Save

    func test_save_savesThePausedSessionAsItIs_thenLeavesNothingStored() async {
        let store = FakeTrackingSessionStore()
        let subject = await makeStoppedSubject(sessionStore: store)
        let viewModel = subject.viewModel
        let recorder = EventRecorder(viewModel.makeEventsStream())
        let states = StateRecorder(viewModel)
        let metrics = viewModel.currentMetrics

        var onSavedCallCount = 0
        viewModel.onSaveClicked(requestPicture: {}, onSaved: {})
        viewModel.onFinishClicked(snapshotFilePath: "/tmp/stop-sheet.png") { onSavedCallCount += 1 }
        await waitUntil { onSavedCallCount == 1 }
        await recorder.stopAndDrain()

        let saved = subject.activityHistoryRepository.savedActivities
        XCTAssertEqual(saved.count, 1)
        XCTAssertEqual(saved.first?.distanceMeters, metrics?.distanceMeters)
        XCTAssertEqual(saved.first?.durationMillis, metrics?.elapsedMillis)
        XCTAssertEqual(saved.first?.startedAtEpochMillis, Self.startedAtMillis)
        XCTAssertEqual(saved.first?.snapshotFilePath, "/tmp/stop-sheet.png")
        XCTAssertNil(store.storedSession)
        XCTAssertTrue(viewModel.trackingState is TrackingStateIdle)
        XCTAssertFalse(viewModel.isStopSheetOpen)
        XCTAssertFalse(viewModel.canStart, "The screen leaves")
        XCTAssertFalse(states.sawFinishCard)
        XCTAssertTrue(recorder.events.isEmpty, "The View leaves through onSaved alone, got \(recorder.events)")
    }

    func test_aRepeatedSave_takesOnePictureAndSavesOneActivity() async {
        let subject = await makeStoppedSubject()
        let viewModel = subject.viewModel

        var pictureRequestCount = 0
        var onSavedCallCount = 0
        let tapSave = {
            viewModel.onSaveClicked(
                requestPicture: { pictureRequestCount += 1 },
                onSaved: { onSavedCallCount += 1 }
            )
        }
        tapSave()
        tapSave()
        viewModel.onFinishClicked(snapshotFilePath: "/tmp/only.png") { onSavedCallCount += 1 }
        tapSave()
        await waitUntil { onSavedCallCount > 0 }
        tapSave()
        await Task.yield()

        XCTAssertEqual(pictureRequestCount, 1)
        XCTAssertEqual(onSavedCallCount, 1)
        XCTAssertEqual(subject.activityHistoryRepository.savedActivities.map(\.snapshotFilePath), ["/tmp/only.png"])
    }

    func test_aFailedSave_keepsTheStoredPausedSessionAndTheSheet_andTheRetryUsesTheSamePicture() async throws {
        let store = FakeTrackingSessionStore()
        let activityHistoryRepository = FakeActivityHistoryRepository()
        activityHistoryRepository.setFailing(true)
        let subject = await makeStoppedSubject(
            activityHistoryRepository: activityHistoryRepository,
            sessionStore: store
        )
        let viewModel = subject.viewModel
        let recorder = EventRecorder(viewModel.makeEventsStream())
        defer { recorder.stop() }
        let picture = try makePictureFile()

        viewModel.onSaveClicked(requestPicture: {}, onSaved: {})
        viewModel.onFinishClicked(snapshotFilePath: picture.path) { XCTFail("Not saved") }
        await waitUntil { !recorder.events.isEmpty }

        guard case .showError = recorder.events.first else { return XCTFail("got \(recorder.events)") }
        XCTAssertTrue(viewModel.isStopSheetOpen)
        XCTAssertFalse(viewModel.isStopSheetBusy)
        XCTAssertTrue(viewModel.trackingState is TrackingStatePaused)
        XCTAssertTrue(store.storedSession?.state is TrackingStatePaused)
        XCTAssertEqual(store.clearCount, 0)

        activityHistoryRepository.setFailing(false)
        var onSavedCallCount = 0
        viewModel.onSaveClicked(
            requestPicture: { XCTFail("The retry takes no second picture") },
            onSaved: { onSavedCallCount += 1 }
        )
        await waitUntil { onSavedCallCount == 1 }

        XCTAssertEqual(activityHistoryRepository.savedActivities.map(\.snapshotFilePath), [picture.path])
        XCTAssertTrue(FileManager.default.fileExists(atPath: picture.path), "The picture is the activity's now")
        XCTAssertNil(store.storedSession)
    }

    func test_resumeAfterAFailedSave_removesThePictureOfTheShorterSession() async throws {
        let activityHistoryRepository = FakeActivityHistoryRepository()
        activityHistoryRepository.setFailing(true)
        let viewModel = await makeStoppedSubject(activityHistoryRepository: activityHistoryRepository).viewModel
        let recorder = EventRecorder(viewModel.makeEventsStream())
        defer { recorder.stop() }
        let picture = try makePictureFile()
        viewModel.onFinishClicked(snapshotFilePath: picture.path) {}
        await waitUntil { !recorder.events.isEmpty }

        viewModel.onResumeClicked()

        await waitUntil { !FileManager.default.fileExists(atPath: picture.path) }
        viewModel.onStopClicked()
        var pictureRequestCount = 0
        viewModel.onSaveClicked(requestPicture: { pictureRequestCount += 1 }, onSaved: {})
        XCTAssertEqual(pictureRequestCount, 1, "The longer session gets a picture of its own")
    }

    func test_leavingAfterAFailedSave_removesItsPicture() async throws {
        let activityHistoryRepository = FakeActivityHistoryRepository()
        activityHistoryRepository.setFailing(true)
        var viewModel: TrackingViewModel? =
            await makeStoppedSubject(activityHistoryRepository: activityHistoryRepository).viewModel
        let picture = try makePictureFile()
        viewModel?.onFinishClicked(snapshotFilePath: picture.path) {}
        await waitUntil { viewModel?.isStopSheetBusy == false }
        XCTAssertTrue(FileManager.default.fileExists(atPath: picture.path), "Kept for the retry")

        viewModel = nil

        await waitUntil { !FileManager.default.fileExists(atPath: picture.path) }
    }

    // MARK: - While a save runs

    func test_whileThePictureIsTaken_noOtherAnswerChangesTheSession() async {
        let store = FakeTrackingSessionStore()
        let subject = await makeStoppedSubject(sessionStore: store)
        subject.viewModel.onSaveClicked(requestPicture: {}, onSaved: {})

        await assertNoAnswerChangesTheSession(subject, store: store)
    }

    func test_whileTheActivityIsSaved_noOtherAnswerChangesTheSession() async {
        let store = FakeTrackingSessionStore()
        let subject = makeSubject(updates: TrackingFixtures.movingUpdates, sessionStore: store)
        let viewModel = subject.viewModel
        viewModel.onStartClicked()
        await waitUntil {
            viewModel.currentPath.count == TrackingFixtures.movingPath.count
                && subject.userProfileRepository.getUserProfileCallCount == 1
        }
        // The load's result is applied after the call is counted; let it finish.
        await Task.yield()
        viewModel.onStopClicked()
        // Without a loaded profile the save reads it again: holding that read holds the save.
        subject.userProfileRepository.setProfile(UserProfile(weightKg: Self.weightKg))
        subject.userProfileRepository.holdReads()
        var onSavedCallCount = 0
        viewModel.onFinishClicked(snapshotFilePath: nil) { onSavedCallCount += 1 }
        await waitUntil { subject.userProfileRepository.getUserProfileCallCount == 2 }

        await assertNoAnswerChangesTheSession(subject, store: store)

        subject.userProfileRepository.releaseReads()
        await waitUntil { onSavedCallCount == 1 }
        XCTAssertEqual(subject.activityHistoryRepository.savedActivities.count, 1)
    }

    // MARK: - Discard

    func test_discard_endsTheSessionWithNothingSavedOrStoredAndNoFinishCard() async {
        let store = FakeTrackingSessionStore()
        let subject = await makeStoppedSubject(sessionStore: store)
        let viewModel = subject.viewModel
        let recorder = EventRecorder(viewModel.makeEventsStream())
        let states = StateRecorder(viewModel)

        XCTAssertTrue(viewModel.onDiscardClicked(), "The View leaves")
        XCTAssertFalse(viewModel.onDiscardClicked(), "Once")
        viewModel.onStopSheetClosed()
        await waitUntil { viewModel.trackingState is TrackingStateIdle }
        await waitUntil { store.clearCount == 1 }
        await recorder.stopAndDrain()

        XCTAssertNil(store.storedSession)
        XCTAssertTrue(subject.activityHistoryRepository.savedActivities.isEmpty)
        XCTAssertFalse(viewModel.isStopSheetOpen)
        XCTAssertFalse(states.sawFinishCard)
        XCTAssertFalse(viewModel.canStart, "The screen leaves")
        XCTAssertEqual(subject.locationRepository.observeCallCount, 1, "Closing the sheet did not record on")
        XCTAssertTrue(recorder.events.isEmpty, "The View leaves at its own call, got \(recorder.events)")
    }

    // MARK: - Helpers

    private func assertNoAnswerChangesTheSession(
        _ subject: TrackingSubject,
        store: FakeTrackingSessionStore,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let viewModel = subject.viewModel
        let before = viewModel.trackingState
        XCTAssertTrue(viewModel.isStopSheetBusy, file: file, line: line)

        viewModel.onSaveClicked(requestPicture: { XCTFail("A second picture", file: file, line: line) }, onSaved: {})
        viewModel.onResumeClicked()
        viewModel.onStopSheetClosed()
        XCTAssertFalse(viewModel.onDiscardClicked(), file: file, line: line)
        await Task.yield()

        XCTAssertTrue(viewModel.isStopSheetOpen, file: file, line: line)
        XCTAssertEqual(
            subject.trackingSessionManager.currentState.value as? TrackingStatePaused,
            before as? TrackingStatePaused,
            file: file, line: line
        )
        XCTAssertEqual(subject.locationRepository.observeCallCount, 1, file: file, line: line)
        XCTAssertEqual(store.clearCount, 0, file: file, line: line)
    }

    /// A Paused session of `distanceMeters`, restored as after a launch.
    private func makeRestoredSubject(distanceMeters: Double) async throws -> TrackingSubject {
        let metrics = TrackingMetrics(
            elapsedMillis: 60_000,
            lastUpdateElapsedRealtimeMillis: 60_000,
            distanceMeters: distanceMeters,
            path: TrackingFixtures.movingPath,
            currentSpeedMetersPerSecond: nil,
            awaitingFirstFixAfterResume: false,
            pathSegmentStarts: []
        )
        let stored = TrackingFixtures.storedSession(TrackingStatePaused(metrics: metrics))
        let subject = makeSubject(
            profile: UserProfile(weightKg: Self.weightKg),
            sessionStore: FakeTrackingSessionStore(stored: stored)
        )
        _ = try await subject.trackingSessionManager.restore()
        await waitUntil { subject.viewModel.canResume && subject.viewModel.calories != nil }
        return subject
    }

    private func makePictureFile() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).png")
        try Data([1]).write(to: url)
        addTeardownBlock {
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        }
        return url
    }
}

/// Whether the finish card was offered at any change of the ViewModel, not only at the end.
@MainActor
private final class StateRecorder {
    private(set) var sawFinishCard = false
    private var observation: AnyCancellable?

    init(_ viewModel: TrackingViewModel) {
        observation = viewModel.$trackingState.sink { [weak self, weak viewModel] state in
            // Sent before the property changes: the card is what `canFinish` makes of the new state.
            guard let viewModel, state is TrackingStateFinished, !viewModel.isDiscarding else { return }
            self?.sawFinishCard = true
        }
    }
}
