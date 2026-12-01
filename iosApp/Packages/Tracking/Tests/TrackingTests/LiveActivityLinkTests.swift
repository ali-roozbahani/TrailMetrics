//
//  LiveActivityLinkTests.swift
//  TrackingTests
//
//  Whether the Live Activity's link shows the Route tab: the decision for each session state and URL, and the
//  type that reads the state from an injected TrackingSessionManager.
//

import Foundation
import SharedKit
import TestSupport
@testable import Tracking
import XCTest

@MainActor
final class LiveActivityLinkTests: TrackingTestCase {

    private let link = TrackingLiveActivityConstants.deepLinkURL
    private let twoPoints = Array(TrackingFixtures.movingPath.prefix(2))

    // MARK: - Decision

    func test_link_whileTracking_showsTheTrackingTab() {
        let tracking = TrackingStateTracking(metrics: TrackingFixtures.metrics(path: twoPoints))
        XCTAssertTrue(liveActivityLinkShowsTrackingTab(url: link, state: tracking))
    }

    func test_link_whilePaused_showsTheTrackingTab() {
        let paused = TrackingStatePaused(metrics: TrackingFixtures.metrics(path: twoPoints))
        XCTAssertTrue(liveActivityLinkShowsTrackingTab(url: link, state: paused))
    }

    func test_link_whileIdle_keepsTheTab() {
        XCTAssertFalse(liveActivityLinkShowsTrackingTab(url: link, state: TrackingStateIdle.shared))
    }

    func test_link_whenFinished_keepsTheTab() {
        let finished = TrackingStateFinished(metrics: TrackingFixtures.metrics(path: twoPoints))
        XCTAssertFalse(liveActivityLinkShowsTrackingTab(url: link, state: finished))
    }

    func test_otherScheme_whileTracking_keepsTheTab() throws {
        let url = try XCTUnwrap(URL(string: "https://\(TrackingLiveActivityConstants.trackingHost)"))
        let tracking = TrackingStateTracking(metrics: TrackingFixtures.metrics(path: twoPoints))
        XCTAssertFalse(liveActivityLinkShowsTrackingTab(url: url, state: tracking))
    }

    func test_otherHost_whileTracking_keepsTheTab() throws {
        let url = try XCTUnwrap(URL(string: "\(TrackingLiveActivityConstants.urlScheme)://history"))
        let tracking = TrackingStateTracking(metrics: TrackingFixtures.metrics(path: twoPoints))
        XCTAssertFalse(liveActivityLinkShowsTrackingTab(url: url, state: tracking))
    }

    // MARK: - Injected manager

    func test_showsTrackingTab_readsTheInjectedManagersState() async throws {
        let paused = TrackingStatePaused(metrics: TrackingFixtures.metrics(path: TrackingFixtures.movingPath))
        let subject = makeSubject(sessionStore: FakeTrackingSessionStore(
            stored: TrackingFixtures.storedSession(paused)
        ))
        let liveActivityLink = LiveActivityLink(trackingSessionManager: subject.trackingSessionManager)
        XCTAssertFalse(liveActivityLink.showsTrackingTab(for: link), "Idle before the restore")

        _ = try await subject.trackingSessionManager.restore()

        XCTAssertTrue(liveActivityLink.showsTrackingTab(for: link), "Paused after the restore")
    }
}
