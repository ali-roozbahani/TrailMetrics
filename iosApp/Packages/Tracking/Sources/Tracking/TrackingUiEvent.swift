//
//  TrackingUiEvent.swift
//  Tracking
//

import SharedKit

/// Mirrors Android's `TrackingUiEvent`, minus `RequestLocationPermission`: on iOS,
/// `IosLocationRepositoryImpl.observeLocationUpdates()` already asks for and awaits
/// permission internally before starting updates, so there's no separate Swift-side
/// permission-retry event to drive (same reasoning `Route`'s iOS `RouteUiEvent` already
/// applied — Android's equivalent permission-request event has no iOS counterpart there).
public enum TrackingUiEvent {
    case showError(any RouteUiError)

    /// Saving the in-progress session failed: the recording may not be saved. Once per session.
    case sessionNotSaved

    // Emitted only when the session ends from outside the View itself: the
    // Live Activity's Stop, which the app target's StopTrackingIntent runs as a
    // discard (TrackingViewModel.leaveAfterDiscardElsewhere()). The answers given on
    // this screen (Save and Discard in the stop sheet, Finish and Discard on the finish card)
    // call `dismiss()` directly at their call site and never emit this.
    case dismissed
}
