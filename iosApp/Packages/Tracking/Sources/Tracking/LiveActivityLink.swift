//
//  LiveActivityLink.swift
//  Tracking
//
//  What the app does with the link the Live Activity opens it with.
//

import Foundation
import SharedKit

/// Whether the app, opened with `url` while the session is in `state`, shows the tab whose navigation stack holds
/// the Tracking screen: only for the Live Activity's link (`TrackingLiveActivityConstants.deepLinkURL`) and a
/// session that still records (Tracking or Paused). Idle has no Tracking screen to show, and a Finished session
/// is no longer live.
func liveActivityLinkShowsTrackingTab(url: URL, state: TrackingState) -> Bool {
    guard url.scheme == TrackingLiveActivityConstants.urlScheme,
          url.host == TrackingLiveActivityConstants.trackingHost else { return false }
    switch onEnum(of: state) {
    case .tracking, .paused: return true
    case .idle, .finished: return false
    }
}

/// The app's handling of the Live Activity's link, reading the session from the injected manager. A cold launch is
/// `SavedSessionOfferModel`'s (it offers the stored session); this covers a process that is already alive, where a
/// live session's Tracking screen is already the top of the Route tab's stack, so the one thing to do is to show
/// that tab.
///
/// Not isolated to an actor: it holds no UI state and only reads the manager's `StateFlow.value`, which does not block.
/// `ContentView` builds it in a default argument, which the app target evaluates in a nonisolated context, so a
/// `@MainActor` initializer does not compile there.
public struct LiveActivityLink {
    private let trackingSessionManager: TrackingSessionManager

    public init(trackingSessionManager: TrackingSessionManager = KoinHelper().trackingSessionManager()) {
        self.trackingSessionManager = trackingSessionManager
    }

    /// True when the app, opened with `url`, shows the Route tab (`liveActivityLinkShowsTrackingTab`).
    public func showsTrackingTab(for url: URL) -> Bool {
        liveActivityLinkShowsTrackingTab(url: url, state: trackingSessionManager.currentState.value)
    }
}
