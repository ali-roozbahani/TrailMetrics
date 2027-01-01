//
//  SavedSessionOfferTests.swift
//  TrackingTests
//
//  The offer decision for each restored state, and the model that restores once per launch.
//

import SharedKit
import TestSupport
@testable import Tracking
import XCTest

@MainActor
final class SavedSessionOfferTests: TrackingTestCase {

    private let twoPoints = Array(TrackingFixtures.movingPath.prefix(2))

    // MARK: - Decision

    func test_offer_idle_isNil() {
        XCTAssertNil(savedSessionOffer(for: TrackingStateIdle.shared, activityType: .cycling))
    }

    /// Resumed from the Live Activity in a process launched for it: no screen shows it yet.
    func test_offer_tracking_isTheTrackingRouteFromTheFirstPoint() {
        let tracking = TrackingStateTracking(metrics: TrackingFixtures.metrics(path: twoPoints))
        let offer = savedSessionOffer(for: tracking, activityType: .cycling)
        XCTAssertEqual(offer?.startPoint, twoPoints.first)
        XCTAssertEqual(offer?.selectedActivityType, .cycling)
    }

    func test_offer_pausedWithPath_isTheTrackingRouteFromTheFirstPoint() {
        let paused = TrackingStatePaused(metrics: TrackingFixtures.metrics(path: TrackingFixtures.movingPath))

        let offer = savedSessionOffer(for: paused, activityType: .cycling)

        XCTAssertEqual(offer?.startPoint, TrackingFixtures.startPoint)
        XCTAssertEqual(offer?.plannedRoutePoints, [])
        XCTAssertEqual(offer?.selectedActivityType, .cycling)
    }

    func test_offer_pausedWithoutPath_isNil() {
        let paused = TrackingStatePaused(metrics: TrackingFixtures.metrics(path: []))
        XCTAssertNil(savedSessionOffer(for: paused, activityType: .cycling))
    }

    func test_offer_finishedWithPath_isOffered() {
        let finished = TrackingStateFinished(metrics: TrackingFixtures.metrics(path: twoPoints))
        XCTAssertNotNil(savedSessionOffer(for: finished, activityType: .walking))
    }

    func test_offer_finishedWithoutPath_isNil() {
        let finished = TrackingStateFinished(metrics: TrackingFixtures.metrics(path: []))
        XCTAssertNil(savedSessionOffer(for: finished, activityType: .walking))
    }

    func test_offer_sessionStoredWithoutType_usesTheRouteScreensDefault() {
        let paused = TrackingStatePaused(metrics: TrackingFixtures.metrics(path: twoPoints))
        XCTAssertEqual(savedSessionOffer(for: paused, activityType: nil)?.selectedActivityType, .running)
    }

    // MARK: - Model

    func test_restoreOnce_withStoredPausedSession_publishesTheOffer() async {
        let paused = TrackingStatePaused(metrics: TrackingFixtures.metrics(path: TrackingFixtures.movingPath))
        let subject = makeSubject(sessionStore: FakeTrackingSessionStore(
            stored: TrackingFixtures.storedSession(paused, activityType: .walking)
        ))
        let model = SavedSessionOfferModel(trackingSessionManager: subject.trackingSessionManager)

        await model.restoreOnce()

        XCTAssertEqual(model.offer?.startPoint, TrackingFixtures.startPoint)
        XCTAssertEqual(model.offer?.selectedActivityType, .walking)
        XCTAssertFalse(model.restoreFailed)
        XCTAssertNotNil(model.takeOffer(isTrackingOpen: false))
        XCTAssertNil(model.offer)
    }

    func test_restoreOnce_withAStoredSessionOnAPlan_offersTheTrackingRouteWithThePlan() async {
        let paused = TrackingStatePaused(metrics: TrackingFixtures.metrics(path: TrackingFixtures.movingPath))
        let subject = makeSubject(sessionStore: FakeTrackingSessionStore(
            stored: TrackingFixtures.storedSession(paused, plannedRoute: TrackingFixtures.plannedRoutePoints)
        ))
        let model = SavedSessionOfferModel(trackingSessionManager: subject.trackingSessionManager)

        await model.restoreOnce()

        XCTAssertEqual(model.offer?.plannedRoutePoints, TrackingFixtures.plannedRoutePoints)
    }

    func test_restoreOnce_withAStoredSessionOnNoPlan_offersNoPlan() async {
        let paused = TrackingStatePaused(metrics: TrackingFixtures.metrics(path: TrackingFixtures.movingPath))
        let subject = makeSubject(sessionStore: FakeTrackingSessionStore(
            stored: TrackingFixtures.storedSession(paused)
        ))
        let model = SavedSessionOfferModel(trackingSessionManager: subject.trackingSessionManager)

        await model.restoreOnce()

        XCTAssertEqual(model.offer?.plannedRoutePoints, [])
    }

    func test_restoreOnce_withNothingStored_offersNothing() async {
        let subject = makeSubject()
        let model = SavedSessionOfferModel(trackingSessionManager: subject.trackingSessionManager)

        await model.restoreOnce()

        XCTAssertNil(model.offer)
        XCTAssertFalse(model.restoreFailed)
    }

    func test_restoreOnce_whenTheStoreFails_offersNothingAndKeepsTheSessionStored() async {
        let paused = TrackingStatePaused(metrics: TrackingFixtures.metrics(path: TrackingFixtures.movingPath))
        let store = FakeTrackingSessionStore(stored: TrackingFixtures.storedSession(paused))
        store.setLoadFailing(true)
        let subject = makeSubject(sessionStore: store)
        let model = SavedSessionOfferModel(trackingSessionManager: subject.trackingSessionManager)

        await model.restoreOnce()

        XCTAssertNil(model.offer)
        XCTAssertTrue(model.restoreFailed)
        XCTAssertNotNil(store.storedSession)
        XCTAssertEqual(store.clearCount, 0)
        model.restoreFailureAcknowledged()
        XCTAssertFalse(model.restoreFailed)
    }

    func test_restoreOnce_whileTheStoreLoadIsHeld_startIsNotOfferedAndDoesNothing() async {
        let paused = TrackingStatePaused(metrics: TrackingFixtures.metrics(path: TrackingFixtures.movingPath))
        let store = FakeTrackingSessionStore(stored: TrackingFixtures.storedSession(paused))
        store.holdLoad()
        let subject = makeSubject(sessionStore: store, isRestoring: true)
        let viewModel = subject.viewModel
        let model = subject.savedSessionOffer
        XCTAssertTrue(model.isRestoring, "Restoring from the launch, before the read starts")

        let restore = Task { await model.restoreOnce() }
        await waitUntil { store.heldLoadCount == 1 }

        XCTAssertTrue(model.isRestoring)
        XCTAssertFalse(viewModel.canStart)
        viewModel.onScreenShown()
        viewModel.onStartClicked()
        XCTAssertTrue(subject.trackingSessionManager.currentState.value is TrackingStateIdle)
        XCTAssertEqual(subject.serviceLauncher.startCount, 0)

        store.releaseLoad()
        await restore.value

        XCTAssertFalse(model.isRestoring)
        XCTAssertNotNil(model.offer, "The stored session was restored, not replaced by a started one")
        XCTAssertTrue(subject.trackingSessionManager.currentState.value is TrackingStatePaused)
        await waitUntil { viewModel.trackingState is TrackingStatePaused }
        viewModel.onScreenShown()
        XCTAssertFalse(viewModel.canStart, "A restored Paused session is not started over")
        XCTAssertTrue(subject.trackingSessionManager.currentState.value is TrackingStatePaused)
        XCTAssertEqual(subject.serviceLauncher.startCount, 0)
    }

    func test_restoreOnce_withNothingStored_theScreenRecordsOnceTheReadReturns() async {
        let store = FakeTrackingSessionStore()
        let subject = makeSubject(sessionStore: store, isRestoring: true)
        let model = subject.savedSessionOffer
        subject.viewModel.onScreenShown()
        XCTAssertFalse(subject.viewModel.canStart)
        XCTAssertEqual(subject.serviceLauncher.startCount, 0)

        await model.restoreOnce()

        XCTAssertFalse(model.isRestoring)
        XCTAssertTrue(subject.viewModel.canStart)
        subject.viewModel.onScreenShown()
        XCTAssertTrue(subject.viewModel.trackingState is TrackingStateTracking)
        XCTAssertEqual(subject.serviceLauncher.startCount, 1)
    }

    /// A session may still be stored: recording by itself would replace it, so the user decides with Start.
    func test_restoreOnce_whenTheStoreFails_nothingRecordsByItself_andTheScreenOffersStart() async {
        let paused = TrackingStatePaused(metrics: TrackingFixtures.metrics(path: TrackingFixtures.movingPath))
        let store = FakeTrackingSessionStore(stored: TrackingFixtures.storedSession(paused))
        store.setLoadFailing(true)
        let subject = makeSubject(sessionStore: store, isRestoring: true)
        let viewModel = subject.viewModel
        await subject.savedSessionOffer.restoreOnce()
        // The app's alert about it is answered before a Tracking screen can be opened.
        subject.savedSessionOffer.restoreFailureAcknowledged()

        viewModel.onScreenShown()

        XCTAssertTrue(subject.trackingSessionManager.currentState.value is TrackingStateIdle)
        XCTAssertEqual(subject.serviceLauncher.startCount, 0)
        XCTAssertNotNil(store.storedSession)
        XCTAssertTrue(viewModel.startFailure is RouteUiErrorGeneral)
        XCTAssertTrue(viewModel.canStart)

        viewModel.onStartClicked()

        XCTAssertTrue(viewModel.trackingState is TrackingStateTracking)
        XCTAssertNil(viewModel.startFailure)
    }

    func test_restoreOnce_whenTheStoreFails_isNoLongerRestoring() async {
        let store = FakeTrackingSessionStore()
        store.setLoadFailing(true)
        let subject = makeSubject(sessionStore: store)
        let model = SavedSessionOfferModel(trackingSessionManager: subject.trackingSessionManager)

        await model.restoreOnce()

        XCTAssertTrue(model.restoreFailed)
        XCTAssertFalse(model.isRestoring, "A failed read must not block Start for good")
    }

    func test_restoreOnce_calledTwice_readsTheStoreOnce() async {
        let paused = TrackingStatePaused(metrics: TrackingFixtures.metrics(path: TrackingFixtures.movingPath))
        let store = FakeTrackingSessionStore(stored: TrackingFixtures.storedSession(paused))
        let subject = makeSubject(sessionStore: store)
        let model = SavedSessionOfferModel(trackingSessionManager: subject.trackingSessionManager)

        await model.restoreOnce()
        _ = model.takeOffer(isTrackingOpen: false)
        await model.restoreOnce()

        XCTAssertEqual(store.loadCount, 1)
        XCTAssertNil(model.offer, "A consumed offer is not offered a second time")
    }

    // MARK: - The Live Activities of the ended process

    func test_restoreOnce_withAPausedSession_keepsItsLiveActivity() async {
        let paused = TrackingStatePaused(metrics: TrackingFixtures.metrics(path: TrackingFixtures.movingPath))
        let store = FakeTrackingSessionStore(stored: TrackingFixtures.storedSession(paused))
        var endCount = 0
        let model = SavedSessionOfferModel(
            trackingSessionManager: makeSubject(sessionStore: store).trackingSessionManager
        ) { endCount += 1 }

        await model.restoreOnce()

        XCTAssertEqual(endCount, 0, "The Tracking screen takes it over")
        XCTAssertNotNil(model.offer)
    }

    func test_restoreOnce_withNoPausedSession_endsTheLiveActivitiesOnce_beforeAnythingCanStart() async {
        let finished = TrackingStateFinished(metrics: TrackingFixtures.metrics(path: TrackingFixtures.movingPath))
        let failing = FakeTrackingSessionStore()
        failing.setLoadFailing(true)
        let stores = [
            "nothing stored": FakeTrackingSessionStore(),
            "a finished session": FakeTrackingSessionStore(stored: TrackingFixtures.storedSession(finished)),
            "a failed read": failing
        ]
        for (name, store) in stores {
            var endCount = 0
            var wasRestoringAtTheEnd: Bool?
            var offerAtTheEnd: AppRouteTracking?
            var model: SavedSessionOfferModel?
            model = SavedSessionOfferModel(
                trackingSessionManager: makeSubject(sessionStore: store).trackingSessionManager
            ) {
                endCount += 1
                wasRestoringAtTheEnd = model?.isRestoring
                offerAtTheEnd = model?.offer
            }

            await model?.restoreOnce()
            await model?.restoreOnce()

            XCTAssertEqual(endCount, 1, name)
            XCTAssertEqual(wasRestoringAtTheEnd, true, "\(name): a session started later has a Live Activity to keep")
            XCTAssertNil(offerAtTheEnd, name)
            XCTAssertEqual(model?.isRestoring, false, name)
        }
    }
}
