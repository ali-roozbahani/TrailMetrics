//
//  LiveActivityStopOfferTests.swift
//  TrackingTests
//
//  The Tracking screen the Live Activity's Stop opens for its stop sheet. The launch's own read of the stored session
//  and the Stop's can come in any order: one Tracking screen is opened, whichever is first.
//

import SharedKit
import TestSupport
@testable import Tracking
import XCTest

@MainActor
final class LiveActivityStopOfferTests: TrackingTestCase {

    /// What the Route tab does with the offers: opens each one it is given.
    @MainActor
    private final class RouteTab {
        private let model: SavedSessionOfferModel
        private(set) var opened: [AppRouteTracking] = []

        init(_ model: SavedSessionOfferModel) {
            self.model = model
        }

        func look() {
            guard model.offer != nil, let route = model.takeOffer(isTrackingOpen: !opened.isEmpty) else { return }
            opened.append(route)
        }
    }

    private var observation: Task<Void, Never>?

    override func tearDown() async throws {
        observation?.cancel()
        observation = nil
        try await super.tearDown()
    }

    private func storedPaused() -> FakeTrackingSessionStore {
        let paused = TrackingStatePaused(metrics: TrackingFixtures.metrics(path: TrackingFixtures.movingPath))
        return FakeTrackingSessionStore(stored: TrackingFixtures.storedSession(paused, activityType: .walking))
    }

    /// The app's offer model, observing the Stop requests as `ContentView` does.
    private func observedModel(_ subject: TrackingSubject) -> SavedSessionOfferModel {
        let model = SavedSessionOfferModel(trackingSessionManager: subject.trackingSessionManager) {}
        observation = Task { await model.observeStopRequests() }
        return model
    }

    private func stop(_ subject: TrackingSubject) async throws {
        try await stopFromLiveActivity(
            trackingSessionManager: subject.trackingSessionManager,
            client: FakeLiveActivityClient()
        )
    }

    func test_stopBeforeTheLaunchsRead_opensOneScreen() async throws {
        let subject = makeSubject(sessionStore: storedPaused())
        let model = observedModel(subject)
        let routeTab = RouteTab(model)

        try await stop(subject)
        await waitUntil { model.offer != nil }
        routeTab.look()
        XCTAssertEqual(routeTab.opened.first?.selectedActivityType, .walking)

        await model.restoreOnce()
        XCTAssertNotNil(model.offer, "The launch offers the session too")
        routeTab.look()

        XCTAssertEqual(routeTab.opened.count, 1)
        XCTAssertNil(model.offer, "The second offer is dropped, not kept for later")
        XCTAssertNotNil(subject.trackingSessionManager.stopRequest.value)
    }

    func test_stopAfterTheLaunchsOffer_opensOneScreen() async throws {
        let subject = makeSubject(sessionStore: storedPaused())
        let model = observedModel(subject)
        let routeTab = RouteTab(model)
        await model.restoreOnce()
        routeTab.look()
        XCTAssertEqual(routeTab.opened.count, 1)

        try await stop(subject)
        await waitUntil { model.offer != nil }
        routeTab.look()

        XCTAssertEqual(routeTab.opened.count, 1)
        XCTAssertNil(model.offer)
        XCTAssertNotNil(subject.trackingSessionManager.stopRequest.value, "The open screen shows the sheet")
    }

    func test_stopDuringTheLaunchsRead_readsOnce_andOpensOneScreen() async throws {
        let store = storedPaused()
        store.holdLoad()
        let subject = makeSubject(sessionStore: store)
        let model = observedModel(subject)
        let routeTab = RouteTab(model)
        let restore = Task { await model.restoreOnce() }
        await waitUntil { store.heldLoadCount == 1 }
        let stop = Task { try await self.stop(subject) }

        store.releaseLoad()
        await restore.value
        try await stop.value
        await waitUntil {
            routeTab.look()
            return routeTab.opened.count == 1 && subject.trackingSessionManager.stopRequest.value != nil
        }
        await Task.yield()
        routeTab.look()

        XCTAssertEqual(routeTab.opened.count, 1)
        XCTAssertEqual(store.loadCount, 1, "The second read waits for the store's lock and finds the session")
        XCTAssertFalse(model.isRestoring)
    }

    func test_afterAFailedReadAtLaunch_theStopOpensTheScreenOnceTheAlertIsAnswered() async throws {
        let store = storedPaused()
        store.setLoadFailing(true)
        let subject = makeSubject(sessionStore: store)
        let model = observedModel(subject)
        await model.restoreOnce()
        XCTAssertTrue(model.restoreFailed)
        store.setLoadFailing(false)

        try await stop(subject)
        await waitUntil { !model.hasReadFailed }
        XCTAssertNil(model.offer, "Not under the alert that is up")

        model.restoreFailureAcknowledged()

        XCTAssertNotNil(model.takeOffer(isTrackingOpen: false))
    }

    func test_aFailedReadAtLaunch_withNoStop_offersNothingWhenItsAlertIsAnswered() async {
        let store = storedPaused()
        store.setLoadFailing(true)
        let model = observedModel(makeSubject(sessionStore: store))
        await model.restoreOnce()

        model.restoreFailureAcknowledged()

        XCTAssertNil(model.offer)
        XCTAssertTrue(model.hasReadFailed)
    }

    func test_aSessionDiscardedBeforeTheLaunchsRead_isNotOfferedAgain() async throws {
        let store = storedPaused()
        let subject = makeSubject(sessionStore: store)
        let model = observedModel(subject)
        try await stop(subject)
        await waitUntil { model.offer != nil }
        XCTAssertNotNil(model.takeOffer(isTrackingOpen: false))

        try await subject.trackingSessionManager.discard()
        await model.restoreOnce()

        XCTAssertNil(model.offer)
        XCTAssertNil(store.storedSession)
        XCTAssertFalse(model.isRestoring)
    }

    func test_aSessionAnsweredBeforeTheOfferIsTaken_opensNoScreen() async throws {
        let subject = makeSubject(sessionStore: storedPaused())
        let model = observedModel(subject)
        try await stop(subject)
        await waitUntil { model.offer != nil }

        try await subject.trackingSessionManager.discard()

        XCTAssertNil(model.takeOffer(isTrackingOpen: false))
    }
}
