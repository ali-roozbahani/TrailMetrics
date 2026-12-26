//
//  TrackingViewModelNotificationTests.swift
//  TrackingTests
//
//  When the app asks for the notification permission: at the start of a planned session, once, never otherwise.
//

import SharedKit
import TestSupport
@testable import Tracking
import XCTest

@MainActor
final class TrackingViewModelNotificationTests: TrackingTestCase {

    func test_plannedStart_requestsAuthorizationOnce() async {
        let center = FakeNotificationCenterClient()
        let subject = makeSubject(updates: TrackingFixtures.movingUpdates, notificationCenter: center)
        let viewModel = subject.viewModel
        XCTAssertEqual(center.authorizationRequestCount, 0, "Nothing is asked before the session starts")

        viewModel.onScreenShown()
        await waitUntil { center.authorizationRequestCount == 1 }
        viewModel.onPauseClicked()
        await waitUntil { viewModel.trackingState is TrackingStatePaused }
        viewModel.onResumeClicked()
        await waitUntil { viewModel.trackingState is TrackingStateTracking }
        await Task.yield()

        XCTAssertEqual(center.authorizationRequestCount, 1)
    }

    func test_plannedStart_afterTheUserDecided_doesNotAskAgain() async {
        let deniedCenter = FakeNotificationCenterClient(status: .denied)
        let denied = makeSubject(updates: TrackingFixtures.movingUpdates, notificationCenter: deniedCenter)
        let allowedCenter = FakeNotificationCenterClient(status: .authorized)
        let allowed = makeSubject(updates: TrackingFixtures.movingUpdates, notificationCenter: allowedCenter)

        denied.viewModel.onScreenShown()
        allowed.viewModel.onScreenShown()

        await waitUntil { denied.viewModel.canPause }
        await waitUntil { allowed.viewModel.canPause }
        await Task.yield()
        XCTAssertEqual(deniedCenter.authorizationRequestCount, 0)
        XCTAssertEqual(allowedCenter.authorizationRequestCount, 0)
        XCTAssertTrue(denied.viewModel.canPause, "Denied changes nothing else")
    }

    func test_planlessStart_doesNotRequestAuthorization() async {
        let center = FakeNotificationCenterClient()
        let subject = makeSubject(
            updates: TrackingFixtures.movingUpdates,
            notificationCenter: center,
            plannedRoutePoints: []
        )

        subject.viewModel.onScreenShown()

        await waitUntil { subject.viewModel.canPause }
        await Task.yield()
        XCTAssertEqual(center.authorizationRequestCount, 0)
    }
}
