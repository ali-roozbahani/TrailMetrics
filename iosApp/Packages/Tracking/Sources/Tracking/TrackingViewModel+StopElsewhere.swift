//
//  TrackingViewModel+StopElsewhere.swift
//  Tracking
//
//  The session ends outside the View's own buttons: the Live Activity's Stop. The screen leaves, as after
//  Discard in the stop sheet.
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
    /// Idle (the discard came before its first look, `opensRestoredSession`). A session this screen itself
    /// saves or discards also goes to Idle: those leave through their own answer, not through here. One that ended
    /// because no location came (`startFailure`) does not leave at all: the screen offers Start.
    func leaveAfterDiscardElsewhere() {
        guard !isDiscarding, !isSessionSaved, startFailure == nil else { return }
        markLeaving()
    }
}
