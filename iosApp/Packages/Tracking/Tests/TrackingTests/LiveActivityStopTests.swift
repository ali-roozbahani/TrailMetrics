//
//  LiveActivityStopTests.swift
//  TrackingTests
//
//  The Live Activity's Stop (`stopFromLiveActivity`, what the app target's StopTrackingIntent runs): the
//  discard, then the end of every Live Activity, and what a failure leaves (owner decision of 2026-11-29).
//

import SharedKit
import TestSupport
@testable import Tracking
import XCTest

@MainActor
final class LiveActivityStopTests: TrackingTestCase {

    private static let existingActivities = ["own", "orphan"]

    func test_aLiveSession_isDiscarded_andEveryLiveActivityEnds() async throws {
        let store = FakeTrackingSessionStore()
        let subject = await makeTrackingSubject(store: store)
        let client = FakeLiveActivityClient(existingIDs: Self.existingActivities)

        try await stopFromLiveActivity(trackingSessionManager: subject.trackingSessionManager, client: client)

        XCTAssertTrue(subject.trackingSessionManager.currentState.value is TrackingStateIdle)
        XCTAssertNil(store.storedSession)
        XCTAssertEqual(client.endCalls.map(\.id), Self.existingActivities)
    }

    func test_aFailedDiscardOfALiveSession_keepsTheLiveActivity_andThrows() async {
        let store = FakeTrackingSessionStore()
        let subject = await makeTrackingSubject(store: store)
        store.setClearFailing(true)
        let client = FakeLiveActivityClient(existingIDs: Self.existingActivities)

        await assertThrows {
            try await stopFromLiveActivity(trackingSessionManager: subject.trackingSessionManager, client: client)
        }

        XCTAssertTrue(
            subject.trackingSessionManager.currentState.value is TrackingStateTracking,
            "The session still records in this process"
        )
        XCTAssertNotNil(store.storedSession)
        XCTAssertTrue(client.endCalls.isEmpty, "Nothing would start a new Live Activity for the recording session")
    }

    func test_aFailedDiscardOfAStoredSession_endsEveryLiveActivity_andThrows() async {
        // A process the system launched for the intent: nothing in memory, the session in the store.
        let paused = TrackingStatePaused(metrics: TrackingFixtures.metrics(path: TrackingFixtures.movingPath))
        let store = FakeTrackingSessionStore(stored: TrackingFixtures.storedSession(paused))
        store.setClearFailing(true)
        let subject = makeSubject(sessionStore: store)
        let client = FakeLiveActivityClient(existingIDs: Self.existingActivities)

        await assertThrows {
            try await stopFromLiveActivity(trackingSessionManager: subject.trackingSessionManager, client: client)
        }

        XCTAssertNotNil(store.storedSession, "The next launch offers the session")
        XCTAssertEqual(client.endCalls.map(\.id), Self.existingActivities)
    }

    func test_aFailedRestore_endsEveryLiveActivity_andThrows() async {
        let paused = TrackingStatePaused(metrics: TrackingFixtures.metrics(path: TrackingFixtures.movingPath))
        let store = FakeTrackingSessionStore(stored: TrackingFixtures.storedSession(paused))
        store.setLoadFailing(true)
        let subject = makeSubject(sessionStore: store)
        let client = FakeLiveActivityClient(existingIDs: Self.existingActivities)

        await assertThrows {
            try await stopFromLiveActivity(trackingSessionManager: subject.trackingSessionManager, client: client)
        }

        XCTAssertTrue(subject.trackingSessionManager.currentState.value is TrackingStateIdle)
        XCTAssertNotNil(store.storedSession)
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

    private func makeTrackingSubject(store: FakeTrackingSessionStore) async -> TrackingSubject {
        let subject = makeSubject(updates: TrackingFixtures.movingUpdates, sessionStore: store)
        let viewModel = subject.viewModel
        viewModel.onStartClicked()
        await waitUntil {
            viewModel.currentPath.count == TrackingFixtures.movingPath.count && store.storedSession != nil
        }
        return subject
    }

    private func assertThrows(_ body: () async throws -> Void, line: UInt = #line) async {
        do {
            try await body()
            XCTFail("Expected the Stop to throw", line: line)
        } catch {
            // expected: the failed discard reaches the system
        }
    }
}
