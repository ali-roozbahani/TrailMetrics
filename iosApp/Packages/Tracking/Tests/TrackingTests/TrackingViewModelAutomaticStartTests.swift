//
//  TrackingViewModelAutomaticStartTests.swift
//  TrackingTests
//
//  Recording starts when the screen opens, once per screen (design/tracking/spec.md, tracking.waiting), and what the
//  screen offers when it could not (tracking.not-started).
//

import SharedKit
import TestSupport
@testable import Tracking
import XCTest

@MainActor
final class TrackingViewModelAutomaticStartTests: TrackingTestCase {

    // MARK: - Once per screen

    func test_aViewThatIsRebuilt_startsNoSecondSession() async {
        let subject = await makeRecordingSubject()

        subject.viewModel.onScreenShown()

        XCTAssertEqual(subject.serviceLauncher.startCount, 1)
        XCTAssertEqual(subject.viewModel.currentPath, TrackingFixtures.movingPath)
        XCTAssertEqual(subject.liveActivityClient.requested.count, 1)
    }

    func test_aViewThatIsRebuilt_afterItsSessionIsGone_startsNoSecondSession() async {
        let subject = await makeFinishedSubject()
        subject.viewModel.onDiscardFinishedClicked()
        await waitUntil { subject.viewModel.canStart }

        subject.viewModel.onScreenShown()

        XCTAssertTrue(subject.trackingSessionManager.currentState.value is TrackingStateIdle)
        XCTAssertEqual(subject.serviceLauncher.startCount, 1)
    }

    /// The session came from the store while the screen was open; when it is gone, the screen does not start one late.
    func test_overASessionThatIsHeld_nothingStarts_alsoNotLater() async throws {
        let paused = TrackingStatePaused(metrics: TrackingFixtures.metrics(path: TrackingFixtures.movingPath))
        let store = FakeTrackingSessionStore(stored: TrackingFixtures.storedSession(paused))
        let subject = makeSubject(sessionStore: store)
        _ = try await subject.trackingSessionManager.restore()

        // At once: the observation may not have brought the restored state yet.
        subject.viewModel.onScreenShown()

        XCTAssertTrue(subject.trackingSessionManager.currentState.value is TrackingStatePaused)
        try await subject.trackingSessionManager.discard()
        // Read, not waited for: a Paused session that is gone before the observation looked again is no new value to it.
        subject.viewModel.syncWithManager()
        XCTAssertTrue(subject.viewModel.canStart, "Only the used-up start keeps the screen from recording")
        subject.viewModel.onScreenShown()
        XCTAssertTrue(subject.trackingSessionManager.currentState.value is TrackingStateIdle)
        XCTAssertEqual(subject.serviceLauncher.startCount, 0)
    }

    func test_aScreenOpenedForAnOfferedSession_startsNothing() {
        let subject = makeSubject(opensRestoredSession: true)
        XCTAssertTrue(subject.viewModel.canStart, "Nothing else keeps it from recording")

        subject.viewModel.onScreenShown()

        XCTAssertTrue(subject.trackingSessionManager.currentState.value is TrackingStateIdle)
        XCTAssertEqual(subject.serviceLauncher.startCount, 0)
    }

    // MARK: - Waiting for the first fix

    func test_whileWaiting_theNumbersAreZeros_andOnlyStopCanBeUsed() {
        let viewModel = makeSubject(profile: UserProfile(weightKg: Self.weightKg)).viewModel

        viewModel.onScreenShown()

        XCTAssertTrue(viewModel.isWaitingForFirstFix)
        XCTAssertEqual(viewModel.currentMetrics?.distanceMeters, 0)
        XCTAssertEqual(viewModel.displayedElapsedMillis, 0)
        XCTAssertEqual(viewModel.shownSpeed, ShownSpeed(kind: .current, metersPerSecond: 0))
        XCTAssertEqual(viewModel.shownCalories, 0)
        XCTAssertTrue(viewModel.isPauseShown)
        XCTAssertFalse(viewModel.canPause)
        XCTAssertTrue(viewModel.canStop)

        viewModel.onStopClicked()

        XCTAssertTrue(viewModel.isStopSheetOpen)
        XCTAssertFalse(viewModel.canSaveStoppedSession, "The short sheet")
        XCTAssertEqual(viewModel.currentMetrics?.distanceMeters, 0)
        XCTAssertFalse(viewModel.isWaitingForFirstFix, "Paused waits for nothing")
    }

    func test_theFirstFix_endsTheWaiting() async {
        let viewModel = await makeRecordingSubject().viewModel

        XCTAssertFalse(viewModel.isWaitingForFirstFix)
        XCTAssertTrue(viewModel.canPause)
        XCTAssertEqual(viewModel.shownCalories, viewModel.calories)
        XCTAssertEqual(viewModel.shownSpeed, viewModel.trackingState.shownSpeed())
    }

    // MARK: - Could not start

    func test_anUnavailableLocationWhileWaiting_endsTheEmptySession_andTheScreenStaysAndOffersStart() async {
        let (subject, locationRepository) = makeSubjectWithoutLocation()
        let viewModel = subject.viewModel
        let recorder = EventRecorder(viewModel.makeEventsStream())
        viewModel.onScreenShown()

        await reportLocationUnavailable(from: locationRepository, to: subject) { viewModel.startFailure != nil }

        XCTAssertTrue(viewModel.startFailure is RouteUiErrorLocationUnavailable)
        XCTAssertFalse(viewModel.canStop, "Back leaves without a sheet")
        await expectNotStarted(subject)
        await recorder.stopAndDrain()
        XCTAssertTrue(recorder.events.isEmpty, "Neither an alert nor a leave, got \(recorder.events)")
        XCTAssertFalse(viewModel.isDiscarding)

        viewModel.onScreenShown()
        XCTAssertTrue(viewModel.trackingState is TrackingStateIdle, "A rebuilt view does not try again")

        locationRepository.setUpdates(TrackingFixtures.movingUpdates)
        viewModel.onStartClicked()

        XCTAssertNil(viewModel.startFailure)
        await waitUntil { viewModel.currentPath == TrackingFixtures.movingPath }
        XCTAssertTrue(viewModel.canPause)
        XCTAssertEqual(subject.liveActivityClient.requested.count, 2, "The new session has a Live Activity again")
    }

    /// The updates report the refusal once, so `locationIssues` stays silent.
    func test_aRefusedPermission_endsTheEmptySession_andStartTriesAgain() async {
        let (subject, locationRepository) = makeSubjectWithoutLocation()
        let viewModel = subject.viewModel
        let refusal = RouteError.MissingLocationPermission()
        locationRepository.setUpdates([LocationUpdateUnavailable(reason: refusal)])
        locationRepository.setCurrentLocationFailure(refusal)

        viewModel.onScreenShown()

        await waitUntil { viewModel.startFailure != nil }
        XCTAssertTrue(viewModel.startFailure is RouteUiErrorMissingLocationPermission)
        XCTAssertEqual(viewModel.startFailure?.startFailureMessage, "Location permission is off.")
        await expectNotStarted(subject)

        viewModel.onStartClicked()
        XCTAssertNil(viewModel.startFailure)
        await waitUntil { viewModel.startFailure != nil }
        await expectNotStarted(subject, endedSessions: 2)

        locationRepository.setCurrentLocationFailure(nil)
        locationRepository.setUpdates(TrackingFixtures.movingUpdates)
        viewModel.onStartClicked()
        await waitUntil { viewModel.currentPath == TrackingFixtures.movingPath }
        XCTAssertNil(viewModel.startFailure)
    }

    /// One failed read of the current location is not a refusal: the session waits on.
    func test_anotherFailureOfTheCurrentLocation_keepsWaiting() async {
        let (subject, locationRepository) = makeSubjectWithoutLocation()
        locationRepository.setCurrentLocationFailure(RouteError.LocationUnavailable(ex: nil))

        subject.viewModel.onScreenShown()
        await subject.viewModel.refusedPermissionWatch?.value

        XCTAssertNil(subject.viewModel.startFailure)
        XCTAssertTrue(subject.viewModel.isWaitingForFirstFix)
    }

    // MARK: - After the first fix

    func test_anUnavailableLocationAfterTheFirstFix_isAnErrorMessage_andTheRecordingGoesOn() async {
        await expectAnErrorMessageWhileRecording(for: RouteError.LocationUnavailable(ex: nil)) {
            $0 is RouteUiErrorLocationUnavailable
        }
    }

    func test_thePermissionRemovedWhileRecording_isAnErrorMessage_andTheRecordingGoesOn() async {
        await expectAnErrorMessageWhileRecording(for: RouteError.MissingLocationPermission()) {
            $0 is RouteUiErrorMissingLocationPermission
        }
    }

    // MARK: - Helpers

    private func makeSubjectWithoutLocation() -> (TrackingSubject, ChangingLocationRepository) {
        let locationRepository = ChangingLocationRepository(location: TrackingFixtures.startPoint, updates: [])
        return (makeSubject(changingLocationRepository: locationRepository), locationRepository)
    }

    /// Nothing recorded, nothing stored, the Live Activity ended once per session, and Start offered.
    private func expectNotStarted(
        _ subject: TrackingSubject,
        endedSessions: Int = 1,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let viewModel = subject.viewModel
        await waitUntil(file: file, line: line) { viewModel.canStart }
        await waitUntil(file: file, line: line) { subject.liveActivityClient.endCalls.count == endedSessions }
        XCTAssertTrue(viewModel.trackingState is TrackingStateIdle, file: file, line: line)
        XCTAssertTrue(
            subject.trackingSessionManager.currentState.value is TrackingStateIdle, file: file, line: line
        )
        XCTAssertNil(subject.sessionStore.storedSession, file: file, line: line)
        XCTAssertNil(viewModel.currentMetrics, file: file, line: line)
        XCTAssertFalse(viewModel.canStop, file: file, line: line)
        XCTAssertFalse(viewModel.canFinish, file: file, line: line)
        XCTAssertFalse(viewModel.isPauseShown, file: file, line: line)
        XCTAssertNotNil(viewModel.startFailure, file: file, line: line)
    }

    private func expectAnErrorMessageWhileRecording(
        for reason: RouteError,
        isExpected: (RouteUiError) -> Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let locationRepository = ChangingLocationRepository(
            location: TrackingFixtures.startPoint,
            updates: TrackingFixtures.movingUpdates
        )
        let subject = makeSubject(changingLocationRepository: locationRepository)
        let viewModel = subject.viewModel
        let recorder = EventRecorder(viewModel.makeEventsStream())
        defer { recorder.stop() }
        viewModel.onScreenShown()
        await waitUntil(file: file, line: line) { viewModel.currentPath == TrackingFixtures.movingPath }

        await reportLocationUnavailable(reason, from: locationRepository, to: subject, file: file, line: line) {
            !recorder.events.isEmpty
        }

        guard case .showError(let error) = recorder.events.first else {
            return XCTFail("Expected showError, got \(recorder.events)", file: file, line: line)
        }
        XCTAssertTrue(isExpected(error), "got \(error)", file: file, line: line)
        XCTAssertNil(viewModel.startFailure, file: file, line: line)
        XCTAssertTrue(viewModel.trackingState is TrackingStateTracking, file: file, line: line)
        XCTAssertEqual(viewModel.currentPath, TrackingFixtures.movingPath, file: file, line: line)
        XCTAssertTrue(viewModel.canPause, file: file, line: line)
        XCTAssertTrue(subject.liveActivityClient.endCalls.isEmpty, file: file, line: line)
    }
}
