//
//  TrackingMapPlan.swift
//  Tracking
//
//  The map decisions that need no map: which lines are drawn, what changes between two updates and what the camera
//  does. The recorded lines are `domain`'s `pathLines`, as Android's `recordedLines`; the camera
//  follows the same rule as Android's `cameraPlanFor` (TrackingViewModel.kt).
//

import DesignSystem
import SharedKit
import SwiftUI

/// A restored path of this many points or more is fitted into view once.
private let minimumPointsForLine = 2

/// The traveled segment of the planned route is drawn only while no recorded line is. Once one is, the recorded
/// lines alone show the way travelled and the planned route stays gray under them: drawing both gave a doubled ring,
/// as the two lines differ a little.
func traveledSegmentToDraw(_ traveledSegment: [Coordinates], recordedLines: [PathLine]) -> [Coordinates] {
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

/// The part of the map that nothing covers, as the map's padding (`GMSMapView.padding`): the SDK draws its logo inside
/// it and shows the location and a fitted path in its middle. `mapEdges` (top and bottom), `topMaxY` (the end of the
/// card and the Back row) and `controlsMinY` are measured in one coordinate space; zero until the screen is laid out.
func trackingMapPadding(mapEdges: ClosedRange<CGFloat>, topMaxY: CGFloat, controlsMinY: CGFloat) -> UIEdgeInsets {
    guard controlsMinY > mapEdges.lowerBound, controlsMinY <= mapEdges.upperBound else { return .zero }
    return UIEdgeInsets(
        top: max(0, min(topMaxY, controlsMinY) - mapEdges.lowerBound),
        left: 0,
        bottom: mapEdges.upperBound - controlsMinY + TrailSpacing.space2,
        right: 0
    )
}

/// The margin around a path fitted into the part of the map inside `padding`: 64, less where large text leaves little.
func trackingFitMargin(mapSize: CGSize, padding: UIEdgeInsets) -> CGFloat {
    let free = min(mapSize.width - padding.left - padding.right, mapSize.height - padding.top - padding.bottom)
    return max(0, min(64, free / 4))
}

/// What the tracking map shows: the planned route, its traveled segment, the recorded lines of the path (one or more
/// per segment; nothing is drawn between two segments, so a Pause leaves a gap) and the current location marker, in the
/// colors of `colorScheme`.
struct TrackingMapContent: Equatable {
    var plannedRoute: [Coordinates]
    var traveledSegment: [Coordinates]
    var recordedLines: [PathLine]
    var marker: Coordinates
    var colorScheme: ColorScheme

    /// `recordedLines` are `domain`'s `pathLines`: a segment of fewer than two points is already left out, and two
    /// lines are equal only when they are the same instance (a `PathLine` compares by identity).
    init(
        plannedRoutePoints: [Coordinates],
        traveledSegment: [Coordinates],
        recordedLines: [PathLine],
        marker: Coordinates,
        colorScheme: ColorScheme
    ) {
        self.plannedRoute = plannedRoutePoints
        self.traveledSegment = traveledSegmentToDraw(traveledSegment, recordedLines: recordedLines)
        self.recordedLines = recordedLines
        self.marker = marker
        self.colorScheme = colorScheme
    }
}

/// The colors of the map's objects, resolved for one theme: the Maps SDK draws a marker image and a line once, in the
/// color it is given, and does not resolve a dynamic color again.
struct TrackingMapColors: Equatable {
    let plannedLine: UIColor
    let travelLine: UIColor
    let locationDot: UIColor
    let locationDotOutline = UIColor(TrailColor.mapOutlineWhite)

    init(colorScheme: ColorScheme) {
        let traits = UITraitCollection(userInterfaceStyle: UIUserInterfaceStyle(colorScheme))
        plannedLine = TrailColorRole.outline.uiColor.resolvedColor(with: traits)
        travelLine = TrailColorRole.primary.uiColor.resolvedColor(with: traits)
        locationDot = TrailColorRole.location.uiColor.resolvedColor(with: traits)
    }
}

/// A plain circular dot, as Android's `CurrentLocationMarker` (20 wide with a border of 3), rather than the SDK's pin,
/// which reads as a place and not as a live position.
func locationDotImage(colors: TrackingMapColors) -> UIImage {
    let size = CGSize(width: 20, height: 20)
    let borderWidth: CGFloat = 3
    return UIGraphicsImageRenderer(size: size).image { context in
        let outerRect = CGRect(origin: .zero, size: size)
        colors.locationDotOutline.setFill()
        context.cgContext.fillEllipse(in: outerRect)
        colors.locationDot.setFill()
        context.cgContext.fillEllipse(in: outerRect.insetBy(dx: borderWidth, dy: borderWidth))
    }
}

/// What the map has to change to go from the content it shows to the new one: a line whose points differ is
/// redrawn (or removed when it is empty now), a recorded line is redrawn only when it is not the same `PathLine` as
/// before (a check per line that reads no point), and the marker moves when the location differs.
struct TrackingMapChanges: Equatable {
    var redrawsPlannedRoute: Bool
    var redrawsTraveledSegment: Bool
    /// The indexes of the recorded lines to draw again or add: a fix changes only the last one, a new segment or a
    /// full line adds one.
    var redrawsRecordedLines: [Int]
    /// The recorded lines from this index on are removed (a new session with fewer segments); nil removes none.
    var removesRecordedLinesFrom: Int?
    var movesMarker: Bool
    /// The theme changed: every line and the marker that stay get their new color.
    var recolors = false

    // Read only by TrackingMapChangesTests (SwiftLint's analyzer saw no production reader on 2026-11-19); kept as the
    // test's one question "is anything redrawn".
    var isEmpty: Bool {
        !redrawsPlannedRoute && !redrawsTraveledSegment && redrawsRecordedLines.isEmpty
            && removesRecordedLinesFrom == nil && !movesMarker && !recolors
    }
}

/// `old` is nil before the map shows anything. The map is never cleared as a whole: only what differs.
func trackingMapChanges(from old: TrackingMapContent?, to new: TrackingMapContent) -> TrackingMapChanges {
    let oldLines = old?.recordedLines ?? []
    let newLines = new.recordedLines
    return TrackingMapChanges(
        redrawsPlannedRoute: (old?.plannedRoute ?? []) != new.plannedRoute,
        redrawsTraveledSegment: (old?.traveledSegment ?? []) != new.traveledSegment,
        redrawsRecordedLines: newLines.indices.filter { $0 >= oldLines.count || oldLines[$0] !== newLines[$0] },
        removesRecordedLinesFrom: oldLines.count > newLines.count ? newLines.count : nil,
        movesMarker: old?.marker != new.marker,
        recolors: old.map { $0.colorScheme != new.colorScheme } ?? false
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
