//
//  TrackingViewModel+ShownSpeed.swift
//  Tracking
//

import SharedKit

extension TrackingViewModel {

    /// The speed the metrics panel shows, by `domain`'s rule (the same one Android asks): the last fix's while
    /// Tracking, the session's average (recorded distance over recorded time) while Paused and Finished; nil while
    /// Idle. Its value is nil while unknown, which the panel shows as "--".
    public var shownSpeed: ShownSpeed? { trackingState.shownSpeed() }
}
