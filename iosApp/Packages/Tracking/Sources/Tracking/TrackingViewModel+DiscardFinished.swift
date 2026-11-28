//
//  TrackingViewModel+DiscardFinished.swift
//  Tracking
//
//  Discard of a Finished session from the finish card: deleted without saving, and the screen leaves, as after Stop.
//

import SharedKit

extension TrackingViewModel {

    /// A Finished session can also be deleted without saving it (`domain`'s `canDiscard`). Not while a Finish
    /// saves it, while its discard runs, or while the screen leaves through Stop (`isDiscarding`).
    public var canDiscardFinished: Bool {
        controls.canDiscard && !isSessionSaved && !isDiscardingFinished && !isDiscarding
    }

    /// The user confirmed deleting the Finished session instead of saving it: the manager's `discard()` clears the
    /// stored session (non-cancellable, so it finishes after the screen is gone) and returns the state to Idle.
    /// Returns whether the discard runs; the View then leaves for the previous screen, as after Stop (owner decision
    /// of 2026-11-28; it used to stay, Idle with Start offered), with `dismiss()` at the call site as Stop does.
    @discardableResult
    public func onDiscardFinishedClicked() -> Bool {
        guard canDiscardFinished else { return false }
        markDiscardingFinished(true)
        Task {
            await clearStoredSession()
            markDiscardingFinished(false)
        }
        return true
    }
}
