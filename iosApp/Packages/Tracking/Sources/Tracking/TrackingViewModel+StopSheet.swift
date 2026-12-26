//
//  TrackingViewModel+StopSheet.swift
//  Tracking
//
//  Stop and Back open the stop sheet (design/tracking/spec.md, tracking.stop-sheet) through the manager's stop
//  request, which pauses the session. Its answers: Save (`TrackingViewModel+Save.swift`), Resume
//  (`onResumeClicked`), Discard and closing it.
//

import SharedKit

extension TrackingViewModel {

    public var isStopSheetOpen: Bool { stopRequest != nil }

    /// Whether the sheet offers Save (`domain`'s rule); without it the sheet says how far the session has to be.
    public var canSaveStoppedSession: Bool { trackingState.canBeSaved() }

    /// A save or a discard runs: the sheet stays as it is and its other answers do nothing.
    public var isStopSheetBusy: Bool { isSaveRunning || isDiscarding }

    /// Stop, and Back while a session is live.
    public func onStopClicked() {
        trackingSessionManager.requestStop()
        syncWithManager()
    }

    /// The sheet was closed without an answer (swipe down, tap outside): the session is as before Stop.
    public func onStopSheetClosed() {
        guard isStopSheetOpen, !isStopSheetBusy else { return }
        dropPictureForRetry()
        trackingSessionManager.closeStopRequest()
        syncWithManager()
    }

    /// The user confirmed Discard in the sheet: the session ends unsaved and its stored copy is removed. Returns
    /// whether the discard runs; the View then leaves the screen. The manager logs a failed clear and discards the
    /// session in memory anyway, so there is nothing more to handle here.
    @discardableResult
    public func onDiscardClicked() -> Bool {
        guard !isStopSheetBusy else { return false }
        isDiscarding = true
        // Before the discard: its Idle state has no totals.
        endLiveActivity()
        Task { await clearStoredSession() }
        return true
    }
}
