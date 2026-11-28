//
//  TrackingUiEvent+Dismissed.swift
//  TrackingTests
//

import Tracking

extension TrackingUiEvent {
    /// The screen was asked to leave (`.dismissed`), for the tests that count it.
    var isDismissed: Bool {
        if case .dismissed = self { return true }
        return false
    }
}
