//
//  TrackingViewModelShownSpeedTests.swift
//  TrackingTests
//
//  The speed the metrics panel shows is `domain`'s `shownSpeed()` (its cases are tested in `domain`'s
//  ShownSpeedTest): the current speed while Tracking, the session's average while Paused and Finished.
//

import SharedKit
import TestSupport
import Tracking
import XCTest

@MainActor
final class TrackingViewModelShownSpeedTests: TrackingTestCase {

    func test_idle_showsNoSpeed() {
        XCTAssertNil(makeSubject().viewModel.shownSpeed)
    }

    func test_tracking_showsTheCurrentSpeed() async {
        let viewModel = makeSubject(updates: TrackingFixtures.movingUpdates).viewModel
        viewModel.onStartClicked()
        await waitUntil { viewModel.trackingState is TrackingStateTracking }

        XCTAssertEqual(viewModel.shownSpeed?.kind, .current)
    }

    func test_aRestoredPausedSession_showsItsAverageSpeed() async throws {
        // 220 m in 60 s.
        let paused = TrackingStatePaused(metrics: TrackingFixtures.metrics(path: TrackingFixtures.movingPath))
        let subject = makeSubject(
            sessionStore: FakeTrackingSessionStore(stored: TrackingFixtures.storedSession(paused))
        )
        _ = try await subject.trackingSessionManager.restore()
        await waitUntil { subject.viewModel.canResume }

        XCTAssertEqual(subject.viewModel.shownSpeed?.kind, .average)
        XCTAssertEqual(subject.viewModel.shownSpeed?.metersPerSecond?.floatValue ?? 0, 220 / 60, accuracy: 0.001)
    }

    func test_aRestoredFinishedSession_showsItsAverageSpeed() async throws {
        let finished = TrackingStateFinished(metrics: TrackingFixtures.metrics(path: TrackingFixtures.movingPath))
        let subject = makeSubject(
            sessionStore: FakeTrackingSessionStore(stored: TrackingFixtures.storedSession(finished))
        )
        _ = try await subject.trackingSessionManager.restore()
        await waitUntil { subject.viewModel.canFinish }

        XCTAssertEqual(subject.viewModel.shownSpeed?.kind, .average)
        XCTAssertEqual(subject.viewModel.shownSpeed?.metersPerSecond?.floatValue ?? 0, 220 / 60, accuracy: 0.001)
    }
}
