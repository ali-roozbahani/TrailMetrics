//
//  TrackingMapPlan.swift
//  Tracking
//
//  The map decisions that need no map: which lines are drawn, what changes between two updates and what the camera
//  does. The recorded lines are `domain`'s `pathSegmentsToDraw`, as Android's `recordedSegmentsToDraw`; the camera
//  follows the same rule as Android's `cameraPlanFor` (TrackingViewModel.kt).
//

import SharedKit

/// A restored path of this many points or more is fitted into view once.
private let minimumPointsForLine = 2

/// The traveled segment of the planned route is drawn only while no recorded line is. Once one is, the recorded
/// lines alone show the way travelled and the planned route stays gray under them: drawing both gave a doubled ring,
/// as the two lines differ a little.
func traveledSegmentToDraw(_ traveledSegment: [Coordinates], recordedLines: [[Coordinates]]) -> [Coordinates] {
    recordedLines.isEmpty ? traveledSegment : []
}

/// What the camera does when the recorded path changes.
enum CameraPlan: Equatable {
    case none
    case fitPath
    case followLastPoint
}

/// Decides the camera for `path`. `pathAlreadySeen` is true once a non-empty path has been handled.
/// A restored session arrives with a path of two or more points as its first non-empty path: fit it once.
/// A live session starts with one point, so it is never fitted and follows the last point, as does every
/// later change.
func cameraPlan(for path: [Coordinates], pathAlreadySeen: Bool) -> CameraPlan {
    if path.isEmpty { return .none }
    if !pathAlreadySeen && path.count >= minimumPointsForLine { return .fitPath }
    return .followLastPoint
}

/// What the tracking map shows: the planned route, its traveled segment, one recorded line per segment of the path
/// (nothing is drawn between two segments, so a Pause leaves a gap) and the current location marker.
struct TrackingMapContent: Equatable {
    var plannedRoute: [Coordinates]
    var traveledSegment: [Coordinates]
    var recordedLines: [[Coordinates]]
    var marker: Coordinates

    /// `recordedLines` are `domain`'s `pathSegmentsToDraw`: a segment of fewer than two points is already left out.
    init(
        plannedRoutePoints: [Coordinates],
        traveledSegment: [Coordinates],
        recordedLines: [[Coordinates]],
        marker: Coordinates
    ) {
        self.plannedRoute = plannedRoutePoints
        self.traveledSegment = traveledSegmentToDraw(traveledSegment, recordedLines: recordedLines)
        self.recordedLines = recordedLines
        self.marker = marker
    }
}

/// What the map has to change to go from the content it shows to the new one: a line whose points differ is
/// redrawn (or removed when it is empty now), a recorded line is redrawn only when its own segment changed, and the
/// marker moves when the location differs.
struct TrackingMapChanges: Equatable {
    var redrawsPlannedRoute: Bool
    var redrawsTraveledSegment: Bool
    /// The indexes of the recorded lines to draw again or add: a fix changes only the last one, a Resume adds one.
    var redrawsRecordedLines: [Int]
    /// The recorded lines from this index on are removed (a new session with fewer segments); nil removes none.
    var removesRecordedLinesFrom: Int?
    var movesMarker: Bool

    // Read only by TrackingMapChangesTests (SwiftLint's analyzer saw no production reader on 2026-11-19); kept as the
    // test's one question "is anything redrawn".
    var isEmpty: Bool {
        !redrawsPlannedRoute && !redrawsTraveledSegment && redrawsRecordedLines.isEmpty
            && removesRecordedLinesFrom == nil && !movesMarker
    }
}

/// `old` is nil before the map shows anything. The map is never cleared as a whole: only what differs.
func trackingMapChanges(from old: TrackingMapContent?, to new: TrackingMapContent) -> TrackingMapChanges {
    let oldLines = old?.recordedLines ?? []
    let newLines = new.recordedLines
    return TrackingMapChanges(
        redrawsPlannedRoute: (old?.plannedRoute ?? []) != new.plannedRoute,
        redrawsTraveledSegment: (old?.traveledSegment ?? []) != new.traveledSegment,
        redrawsRecordedLines: newLines.indices.filter { $0 >= oldLines.count || oldLines[$0] != newLines[$0] },
        removesRecordedLinesFrom: oldLines.count > newLines.count ? newLines.count : nil,
        movesMarker: old?.marker != new.marker
    )
}

/// The drawing order of the map's overlays, lowest first (`zIndex`). The lines are no longer all created in
/// one fixed order on every update, so the order is stated: a planned route that arrives after the recorded
/// line (a restored session) must not be drawn over it, and the position dot stays on top of every line.
enum TrackingMapLayer {
    static let plannedRoute: Int32 = 0
    static let traveledSegment: Int32 = 1
    static let recordedLine: Int32 = 2
    static let positionMarker: Int32 = 3
}
