//
//  TrackingViewModel+SessionState.swift
//  Tracking
//
//  What the screen reads of the session's state: whether it is paused, its recorded path and the lines drawn of it.
//

import SharedKit

extension TrackingViewModel {

    var isPaused: Bool {
        if case .paused = onEnum(of: trackingState) { return true }
        return false
    }

    public var currentPath: [Coordinates] {
        switch onEnum(of: trackingState) {
        case .tracking(let data): return data.metrics.path
        case .paused(let data): return data.metrics.path
        case .finished, .idle: return []
        }
    }

    /// The GPS points of the session in every state that has them, Finished included (`currentPath` stops at
    /// Tracking and Paused): the map draws it, and the snapshot Finish saves is taken in Finished.
    public var recordedPath: [Coordinates] {
        switch onEnum(of: trackingState) {
        case .tracking(let data): return data.metrics.path
        case .paused(let data): return data.metrics.path
        case .finished(let data): return data.metrics.path
        case .idle: return []
        }
    }

    /// The lines the map draws, one per segment of `recordedPath`: nothing between two segments, so a Pause leaves a
    /// gap, and a segment of fewer than two points draws nothing (`domain`'s `pathSegmentsToDraw`).
    public var recordedSegmentsToDraw: [[Coordinates]] {
        switch onEnum(of: trackingState) {
        case .tracking(let data): return data.metrics.pathSegmentsToDraw
        case .paused(let data): return data.metrics.pathSegmentsToDraw
        case .finished(let data): return data.metrics.pathSegmentsToDraw
        case .idle: return []
        }
    }
}
