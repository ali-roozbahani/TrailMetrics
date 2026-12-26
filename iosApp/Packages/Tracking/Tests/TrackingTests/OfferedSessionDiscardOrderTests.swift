//
//  OfferedSessionDiscardOrderTests.swift
//  TrackingTests
//
//  A session discarded through the manager (`discardLiveOrStored()`) around the launch's restore and offer: whatever
//  the order, the user ends on the Route screen with nothing offered. An offer is neither published nor taken for a
//  discarded session, and a Tracking screen opened for an offered session leaves when that session is gone, also when
//  the discard came before its first look (device check of #416, case 2: an Idle Tracking screen was left on the Route
//  screen). The Live Activity's Stop did this until it asked with the stop sheet (`LiveActivityStopOfferTests`).
//

import SharedKit
import TestSupport
@testable import Tracking
import XCTest

@MainActor
final class OfferedSessionDiscardOrderTests: TrackingTestCase {

    private func storedPaused() -> FakeTrackingSessionStore {
        let paused = TrackingStatePaused(metrics: TrackingFixtures.metrics(path: TrackingFixtures.movingPath))
        return FakeTrackingSessionStore(stored: TrackingFixtures.storedSession(paused))
    }

    private func model(_ subject: TrackingSubject) -> SavedSessionOfferModel {
        SavedSessionOfferModel(trackingSessionManager: subject.trackingSessionManager) {}
    }

    // MARK: - The offer

    func test_discardBeforeTheLaunchsRestore_publishesNoOffer() async throws {
        let store = storedPaused()
        let subject = makeSubject(sessionStore: store)
        try await subject.trackingSessionManager.discardLiveOrStored()

        let model = model(subject)
        await model.restoreOnce()

        XCTAssertNil(model.offer)
        XCTAssertNil(model.takeOffer(isTrackingOpen: false))
        XCTAssertNil(store.storedSession)
    }

    func test_discardAfterTheOfferIsPublished_theOfferIsNotTaken() async throws {
        let subject = makeSubject(sessionStore: storedPaused())
        let model = model(subject)
        await model.restoreOnce()
        XCTAssertNotNil(model.offer, "Published for the restored Paused session")

        try await subject.trackingSessionManager.discardLiveOrStored()

        XCTAssertNil(
            model.takeOffer(isTrackingOpen: false),
            "The offered session was discarded: no Tracking screen is opened"
        )
        XCTAssertNil(model.offer)
    }

    func test_discardDuringTheLaunchsRead_noOfferIsTaken() async throws {
        let store = storedPaused()
        store.holdLoad()
        let subject = makeSubject(sessionStore: store)
        let model = model(subject)
        let restore = Task { await model.restoreOnce() }
        await waitUntil { store.heldLoadCount == 1 }
        let manager = subject.trackingSessionManager
        // The discard restores first too: it waits behind the held read (the manager reads under its store lock).
        let discard = Task { try await manager.discardLiveOrStored() }

        store.releaseLoad()
        await restore.value
        try await discard.value

        XCTAssertNil(
            model.takeOffer(isTrackingOpen: false),
            "Whichever read won, the session is discarded: nothing is opened"
        )
        XCTAssertNil(store.storedSession)
        XCTAssertFalse(model.isRestoring)
    }

    // MARK: - The Tracking screen

    func test_aScreenOpenedForAnOfferedSession_afterItWasDiscarded_leaves() async throws {
        let subject = makeSubject(sessionStore: storedPaused())
        _ = try await subject.trackingSessionManager.restore()
        try await subject.trackingSessionManager.discardLiveOrStored()

        let screen = makeScreen(on: subject, opensRestoredSession: true)
        let recorder = EventRecorder(screen.makeEventsStream())
        screen.onScreenShown()
        await waitUntil { screen.isDiscarding }
        await recorder.stopAndDrain()

        XCTAssertEqual(recorder.events.filter(\.isDismissed).count, 1)
        XCTAssertEqual(subject.serviceLauncher.startCount, 0, "Nothing is started in place of the session that is gone")
    }

    func test_aScreenOpenedForAnOfferedSession_beforeItWasDiscarded_leaves() async throws {
        let subject = makeSubject(sessionStore: storedPaused())
        _ = try await subject.trackingSessionManager.restore()
        let screen = makeScreen(on: subject, opensRestoredSession: true)
        let recorder = EventRecorder(screen.makeEventsStream())
        await waitUntil { screen.canResume }

        try await subject.trackingSessionManager.discardLiveOrStored()
        await waitUntil { screen.isDiscarding }
        await recorder.stopAndDrain()

        XCTAssertEqual(recorder.events.filter(\.isDismissed).count, 1)
    }

    func test_aScreenOpenedWithStart_staysAndRecords() async {
        let subject = makeSubject(updates: TrackingFixtures.movingUpdates)
        let screen = makeScreen(on: subject, opensRestoredSession: false)
        let recorder = EventRecorder(screen.makeEventsStream())

        screen.onScreenShown()
        await waitUntil { screen.canPause }
        await recorder.stopAndDrain()

        XCTAssertTrue(recorder.events.filter(\.isDismissed).isEmpty, "An Idle screen opened with Start stays")
        XCTAssertFalse(screen.isDiscarding)
    }

    func test_aScreenOpenedForAnOfferedFinishedSession_doesNotLeaveThisWayWhenFinishSavesIt() async throws {
        let finished = TrackingStateFinished(metrics: TrackingFixtures.metrics(path: TrackingFixtures.movingPath))
        let subject = makeSubject(
            profile: UserProfile(weightKg: Self.weightKg),
            sessionStore: FakeTrackingSessionStore(stored: TrackingFixtures.storedSession(finished))
        )
        _ = try await subject.trackingSessionManager.restore()
        let screen = makeScreen(on: subject, opensRestoredSession: true)
        let recorder = EventRecorder(screen.makeEventsStream())
        await waitUntil { screen.canFinish }

        var onSavedCallCount = 0
        screen.onFinishClicked(snapshotFilePath: nil) { onSavedCallCount += 1 }
        await waitUntil { onSavedCallCount == 1 && screen.trackingState is TrackingStateIdle }
        await recorder.stopAndDrain()

        XCTAssertTrue(recorder.events.filter(\.isDismissed).isEmpty, "Finish leaves through its own onSaved")
    }

    /// A Tracking screen on the subject's manager, made now: for an offer it is made when the Route tab takes the
    /// offer, which can be after the discard.
    private func makeScreen(on subject: TrackingSubject, opensRestoredSession: Bool) -> TrackingViewModel {
        let calorieCalculator = CalorieCalculator()
        return TrackingViewModel(
            activityType: .running,
            plannedRoutePoints: [],
            startPoint: TrackingFixtures.startPoint,
            storedSessionReadState: subject.savedSessionOffer,
            opensRestoredSession: opensRestoredSession,
            trackingSessionManager: subject.trackingSessionManager,
            userProfileRepository: subject.userProfileRepository,
            trackingMetricsUseCase: TrackingMetricsUseCase(calorieCalculator: calorieCalculator),
            saveActivityUseCase: SaveActivityUseCase(
                activityHistoryRepository: subject.activityHistoryRepository,
                calorieCalculator: calorieCalculator,
                clock: subject.clock
            ),
            getCurrentLocationUseCase: subject.getCurrentLocationUseCase,
            clock: subject.clock,
            liveActivityClient: FakeLiveActivityClient()
        )
    }
}
