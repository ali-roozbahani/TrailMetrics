//
//  TrackingViewModel+StopElsewhere.swift
//  Tracking
//
//  The session ends outside the View's own buttons: the Live Activity's Stop. The screen leaves, as after the
//  in-app Stop.
//

import SharedKit

extension TrackingViewModel {

    /// Tracking or Paused: a live session, recording or able to resume (a Finished one is over).
    var holdsLiveSession: Bool {
        switch onEnum(of: trackingState) {
        case .tracking, .paused: return true
        case .idle, .finished: return false
        }
    }

    /// The session was discarded outside this screen, by the Live Activity's Stop (the app target's
    /// `StopTrackingIntent`, `TrackingSessionManager.discardLiveOrStored()`, which also ends every Live Activity):
    /// a Tracking or Paused session went straight to Idle, or a screen opened for an offered session first saw
    /// Idle (the discard came before its first look, `opensRestoredSession`). Every end this screen makes passes
    /// through Finished (Stop, the route's end, then Finish or the finish card's Discard), so it never lands here.
    func leaveAfterDiscardElsewhere() {
        guard !isDiscarding else { return }
        markLeaving()
    }

    /// The old Stop path's Darwin notification (a leftover until ios-stop-darwin-notification-removal; the app
    /// target's StopTrackingIntent now does the stop) behaves like the in-app Stop.
    func handleStopNotification() {
        guard canStop else { return }
        onDiscardClicked()
        markLeaving()
    }
}
