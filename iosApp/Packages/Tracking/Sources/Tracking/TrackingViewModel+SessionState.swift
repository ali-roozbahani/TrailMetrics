//
//  TrackingViewModel+SessionState.swift
//  Tracking
//

import SharedKit

extension TrackingViewModel {

    var isPaused: Bool {
        if case .paused = onEnum(of: trackingState) { return true }
        return false
    }

    var isRecording: Bool {
        if case .tracking = onEnum(of: trackingState) { return true }
        return false
    }

    public var canResume: Bool { controls.canResume }

    /// Not while a start that came to nothing ends its empty session: Back then leaves without the stop sheet.
    public var canStop: Bool { controls.canStop && startFailure == nil }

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
}
