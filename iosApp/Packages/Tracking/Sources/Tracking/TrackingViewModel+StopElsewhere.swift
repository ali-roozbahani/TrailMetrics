//
//  TrackingViewModel+StopElsewhere.swift
//  Tracking
//
//  The session is discarded through the manager, outside the View's own buttons (`discardLiveOrStored()`). The screen
//  leaves, as after Discard in the stop sheet. The Live Activity's Stop did this before it asked with the stop sheet;
//  nothing in the app does now.
//

import SharedKit

extension TrackingViewModel {

    var holdsLiveSession: Bool { trackingState.isLive }

    /// The session was discarded outside this screen (`TrackingSessionManager.discardLiveOrStored()`):
    /// a Tracking or Paused session went straight to Idle, or a screen opened for an offered session first saw
    /// Idle (the discard came before its first look, `opensRestoredSession`). A session this screen itself
    /// saves or discards also goes to Idle: those leave through their own answer, not through here. One that ended
    /// because no location came (`startFailure`) does not leave at all: the screen offers Start.
    func leaveAfterDiscardElsewhere() {
        guard !isDiscarding, !isSessionSaved, startFailure == nil else { return }
        markLeaving()
    }
}
