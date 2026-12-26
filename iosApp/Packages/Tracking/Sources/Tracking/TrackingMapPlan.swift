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

/// The heading along a recorded path (`domain`'s `nextHeading`), kept from one state to the next so that a fix costs
/// one step and not the whole path again.
struct PathHeading {
    private var heading: TravelHeading?
    private var lastPoint: Coordinates?
    private var pointCount = 0

    /// Degrees clockwise from north; nil before the first 5 m of movement.
    var degrees: Double? { heading?.degrees?.doubleValue }

    mutating func follow(_ path: [Coordinates]) {
        // Another session's path: from its beginning.
        if path.count < pointCount || (pointCount > 0 && path[pointCount - 1] != lastPoint) { self = PathHeading() }
        for point in path[pointCount...] {
            heading = nextHeading(previous: heading, location: point)
        }
        pointCount = path.count
        lastPoint = path.last
    }
}

/// The map's camera: `target` is in the middle of what the map's padding leaves free, `bearing` is the direction that
/// is up and `viewingAngle` the tilt, both in degrees.
struct TrackingCameraPosition: Equatable {
    var target: Coordinates
    var zoom: Float
    var bearing: Double
    var viewingAngle: Double
}

/// What the camera depends on, compared from one update of the map to the next.
struct TrackingCameraRequest: Equatable {
    static let defaultZoom: Float = 15
    private static let tiltedViewingAngle = 55.0

    var mode: MapViewMode
    /// False while `mode` only stands in for the stored choice.
    var isModeRead: Bool
    var heading: Double?
    var location: Coordinates
    /// False from a move by hand until Re-center.
    var isFollowing: Bool
    var isSaving: Bool
    /// What the card and the controls cover (`trackingMapPadding`).
    var padding: UIEdgeInsets
    var mapHeight: CGFloat

    /// The camera of the chosen view on `target`: 2D is north up, 3D is tilted and turned by the heading.
    func position(target: Coordinates, zoom: Float) -> TrackingCameraPosition {
        switch mode {
        case .twoD: return TrackingCameraPosition(target: target, zoom: zoom, bearing: 0, viewingAngle: 0)
        case .threeD: return TrackingCameraPosition(
            target: target, zoom: zoom, bearing: heading ?? 0, viewingAngle: Self.tiltedViewingAngle
        )
        }
    }

    /// The map's padding: a whole path is shown flat in either view, in the middle of the free part.
    func cameraPadding(isWholePathShown: Bool) -> UIEdgeInsets {
        mode == .threeD && !isWholePathShown ? tiltedMapPadding(padding, mapHeight: mapHeight) : padding
    }
}

enum TrackingCameraMove: Equatable {
    case none
    case showWholePath
    case follow(animated: Bool)
    /// The other view of the place the user moved the map to.
    case turn(animated: Bool)
    /// Back to where the user had left the map before the picture was taken.
    case restore
}

/// What the camera does from the update `old` (nil at the first one) to `new`; `plan` is `cameraPlan`'s.
/// `isWholePathShown` is true from a `.showWholePath` until the next move of another kind.
func trackingCameraMove(
    from old: TrackingCameraRequest?,
    to new: TrackingCameraRequest,
    plan: CameraPlan,
    isWholePathShown: Bool,
    reduceMotion: Bool
) -> TrackingCameraMove {
    // The picture's camera stays until the save failed.
    if new.isSaving { return .none }
    let isAfterPicture = old?.isSaving == true
    guard new.isFollowing else {
        if isAfterPicture { return .restore }
        return old.map { $0.mode != new.mode } == true ? .turn(animated: !reduceMotion) : .none
    }
    if plan == .fitPath { return .showWholePath }
    guard let old else { return .follow(animated: false) }
    if old == new { return .none }
    // Not the user's doing: another layout, and the stored view that was read only now.
    var laidOut = old
    laidOut.padding = new.padding
    laidOut.mapHeight = new.mapHeight
    if !old.isModeRead { (laidOut.mode, laidOut.isModeRead) = (new.mode, new.isModeRead) }
    if isAfterPicture || laidOut == new {
        return isWholePathShown ? .showWholePath : .follow(animated: false)
    }
    return .follow(animated: !reduceMotion)
}

/// Tells a move of the map by hand from the app's own moves, and a pinch zoom alone from a pan, a rotation or a tilt.
struct TrackingGestureWatch {
    /// The camera when the gesture began; nil while no gesture (or its fling) moves the map.
    private(set) var start: TrackingCameraPosition?

    var isActive: Bool { start != nil }

    /// The map says before each move whether a gesture makes it.
    mutating func cameraWillMove(byHand: Bool, from position: TrackingCameraPosition) {
        if byHand, start == nil { start = position }
    }

    /// The camera came to rest, or the app moves it itself from here on.
    mutating func end() { start = nil }

    func isZoomed(at now: TrackingCameraPosition) -> Bool {
        start.map { abs(now.zoom - $0.zoom) > 0.01 } ?? false
    }

    /// A pan stops the following at once. A gesture that zooms or turns the map is judged when it is at rest: a pinch
    /// can begin with a twist.
    func stopsFollowing(at now: TrackingCameraPosition, mapSize: CGSize, isAtRest: Bool) -> Bool {
        guard let start, isAtRest || (!isZoomed(at: now) && now.bearing == start.bearing) else { return false }
        return isMoreThanZoom(from: start, to: now, mapSize: mapSize)
    }
}

/// Whether the camera did more than zoom. A zoom by the factor f around a point d from the middle moves the target
/// by d * (1 - 1/f), and d is at most half the map's diagonal: a target that moved further was panned. A little of
/// each is allowed for fingers that are not exact, and more of a turn the more they zoom: a wide pinch twists.
func isMoreThanZoom(from start: TrackingCameraPosition, to now: TrackingCameraPosition, mapSize: CGSize) -> Bool {
    let allowedDegrees = 5.0
    let allowedTurn = min(30, allowedDegrees + 20 * abs(Double(now.zoom - start.zoom)))
    let allowedPoints = 16.0
    if abs((now.bearing - start.bearing).remainder(dividingBy: 360)) > allowedTurn { return true }
    let tilt = now.viewingAngle - start.viewingAngle
    // The SDK lowers the tilt itself as the map zooms out.
    let isLoweredByZoom = tilt < 0 && now.zoom < start.zoom - 0.1
    if abs(tilt) > allowedDegrees && !isLoweredByZoom { return true }

    let factor = pow(2, Double(now.zoom - start.zoom))
    // On a tilted map a point of the screen is further away on the ground.
    let reach = hypot(mapSize.width, mapSize.height) / 2 / cos(start.viewingAngle * .pi / 180)
    let moved = mapPoints(from: start.target, to: now.target, zoom: start.zoom)
    return moved > reach * abs(1 - 1 / factor) + allowedPoints
}

/// The distance on the map in points: the world is a Web Mercator square of 256 points at zoom 0.
private func mapPoints(from start: Coordinates, to end: Coordinates, zoom: Float) -> Double {
    func northing(_ latitude: Double) -> Double { asinh(tan(latitude * .pi / 180)) / (2 * .pi) }
    let east = (end.longitude - start.longitude).remainder(dividingBy: 360) / 360
    let north = northing(end.latitude) - northing(start.latitude)
    return hypot(east, north) * 256 * pow(2, Double(zoom))
}

/// The move once a gesture came to rest. After a zoom alone the location goes back to its place, at the new zoom; a
/// touch that changed nothing leaves a whole path in view.
func cameraMoveAfterGesture(
    isFollowing: Bool, isZoomed: Bool, isWholePathShown: Bool, reduceMotion: Bool
) -> TrackingCameraMove {
    guard isFollowing, isZoomed || !isWholePathShown else { return .none }
    return .follow(animated: !reduceMotion)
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

/// The part of the screen's height above the location in 3D, from design/tracking/index.html: in its lower third.
private let tiltedLocationHeight: CGFloat = 0.68
/// Between the location in 3D and what covers the bottom of the map, where large text makes the controls tall.
private let tiltedLocationMargin: CGFloat = 40

/// `padding` for the 3D view: the camera shows its target in the middle of what the padding leaves free, so a larger
/// top puts the location into the lower third. The logo stays where it is.
func tiltedMapPadding(_ padding: UIEdgeInsets, mapHeight: CGFloat) -> UIEdgeInsets {
    guard padding != .zero else { return .zero }
    let freeMaxY = mapHeight - padding.bottom
    let locationY = min(mapHeight * tiltedLocationHeight, freeMaxY - tiltedLocationMargin)
    var tilted = padding
    tilted.top = max(padding.top, 2 * locationY - freeMaxY)
    return tilted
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
    /// A dot in 2D, an arrow along `heading` in 3D.
    var markerMode: MapViewMode
    /// Degrees clockwise from north; nil before one is known.
    var heading: Double?
    var colorScheme: ColorScheme

    /// `recordedLines` are `domain`'s `pathLines`: a segment of fewer than two points is already left out, and two
    /// lines are equal only when they are the same instance (a `PathLine` compares by identity).
    init(
        plannedRoutePoints: [Coordinates],
        traveledSegment: [Coordinates],
        recordedLines: [PathLine],
        marker: Coordinates,
        markerMode: MapViewMode,
        heading: Double?,
        colorScheme: ColorScheme
    ) {
        self.plannedRoute = plannedRoutePoints
        self.traveledSegment = traveledSegmentToDraw(traveledSegment, recordedLines: recordedLines)
        self.recordedLines = recordedLines
        self.marker = marker
        self.markerMode = markerMode
        self.heading = heading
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

/// The arrow of the 3D view, pointing up (north, until the marker is turned): the path of design/tracking/index.html.
/// The location is at `locationArrowAnchor` of it.
func locationArrowImage(colors: TrackingMapColors) -> UIImage {
    UIGraphicsImageRenderer(size: locationArrowSize).image { context in
        context.cgContext.translateBy(x: locationArrowOrigin.x, y: locationArrowOrigin.y)
        let arrow = UIBezierPath()
        arrow.move(to: CGPoint(x: 0, y: -22))
        arrow.addLine(to: CGPoint(x: 15, y: 16))
        arrow.addLine(to: CGPoint(x: 0, y: 8))
        arrow.addLine(to: CGPoint(x: -15, y: 16))
        arrow.close()
        arrow.lineWidth = 3
        arrow.lineJoinStyle = .round
        colors.locationDot.setFill()
        arrow.fill()
        colors.locationDotOutline.setStroke()
        arrow.stroke()
    }
}

private let locationArrowSize = CGSize(width: 36, height: 44)
private let locationArrowOrigin = CGPoint(x: 18, y: 25)
let locationArrowAnchor = CGPoint(
    x: locationArrowOrigin.x / locationArrowSize.width, y: locationArrowOrigin.y / locationArrowSize.height
)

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
    /// The marker becomes a dot or an arrow, or the arrow points another way.
    var turnsMarker = false
    /// The theme changed: every line and the marker that stay get their new color.
    var recolors = false

    // Read only by TrackingMapChangesTests (SwiftLint's analyzer saw no production reader on 2026-11-19); kept as the
    // test's one question "is anything redrawn".
    var isEmpty: Bool {
        !redrawsPlannedRoute && !redrawsTraveledSegment && redrawsRecordedLines.isEmpty
            && removesRecordedLinesFrom == nil && !movesMarker && !turnsMarker && !recolors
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
        turnsMarker: old.map { $0.markerMode != new.markerMode || $0.heading != new.heading } ?? false,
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
