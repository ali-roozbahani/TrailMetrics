//
//  TrackingViewModel+ShownSpeed.swift
//  Tracking
//

import SharedKit

extension TrackingViewModel {

    /// The speed the metrics panel shows, by `domain`'s rule (the same one Android asks): the last fix's while
    /// Tracking, the session's average (recorded distance over recorded time) while Paused and Finished; nil while
    /// Idle. Its value is nil while unknown, which the panel shows as "--". While the first fix is waited for every
    /// number is a zero (design/tracking/spec.md, tracking.waiting), so an unknown speed is one too.
    public var shownSpeed: ShownSpeed? {
        isWaitingForFirstFix ? ShownSpeed(kind: .current, metersPerSecond: 0) : trackingState.shownSpeed()
    }

    /// As `calories`, but a zero while the first fix is waited for.
    public var shownCalories: Double? { isWaitingForFirstFix ? 0 : calories }
}
