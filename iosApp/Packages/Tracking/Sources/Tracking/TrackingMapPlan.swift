//
//  TrackingMapPlan.swift
//  Tracking
//
//  The map decisions that need no map: which lines are drawn, what changes between two updates and what the camera
//  does. The recorded lines and the location are `domain`'s `DrawnPath`; the camera follows the same rule as
//  Android's `cameraPlanFor` (TrackingCameraPlan.kt).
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
/// A restored session does not record when its path is first seen: a path of two or more points is fitted once.
/// One that records is followed from its first path on, however many points that has (the first fix can come before
/// the view's first update), as is every later change.
func cameraPlan(for path: [Coordinates], pathAlreadySeen: Bool, isRecording: Bool) -> CameraPlan {
    if path.isEmpty { return .none }
    if !pathAlreadySeen && !isRecording && path.count >= minimumPointsForLine { return .fitPath }
    return .followLastPoint
}

/// Where the session is drawn, and what is known of its direction (`domain`'s `DrawnPath`).
struct DrawnLocation: Equatable {
    /// Where the session was started, until its first fix.
    var coordinates: Coordinates
    /// False before the first fix: there is no arrow then.
    var isKnown: Bool
    /// Degrees clockwise from north; nil before one is known.
    var pathDirection: Double?
    var travelDirection: Double?

    /// 2D points along the path, whatever the phone does; 3D where the phone points, as far as `compass` knows it.
    func direction(in mode: MapViewMode, compass: Double?) -> Double {
        switch mode {
        case .twoD: return pathDirection ?? 0
        case .threeD: return compass ?? travelDirection ?? 0
        }
    }
}

extension DrawnLocation {
    init(_ path: DrawnPath, startPoint: Coordinates) {
        self.init(
            coordinates: path.location ?? startPoint, isKnown: path.location != nil,
            pathDirection: path.pathDirection?.doubleValue, travelDirection: path.travelDirection?.doubleValue
        )
    }
}

/// The zoom each view is followed at. Only the user's zoom, by hand or with the buttons,
/// changes it, and only that of the view it is made in.
struct TrackingZoom: Equatable {
    private var twoD: Float = 15
    /// Closer, so that the tilt and the buildings show.
    private var threeD: Float = 17.5

    subscript(mode: MapViewMode) -> Float {
        get {
            switch mode {
            case .twoD: return twoD
            case .threeD: return threeD
            }
        }
        set {
            switch mode {
            case .twoD: twoD = newValue
            case .threeD: threeD = newValue
            }
        }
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
    private static let tiltedViewingAngle = 60.0

    var mode: MapViewMode
    /// False while `mode` only stands in for the stored choice.
    var isModeRead: Bool
    var location: DrawnLocation
    /// False from a move by hand until Re-center.
    var isFollowing: Bool
    var isSaving: Bool
    var isRecording: Bool
    /// What the card and the controls cover (`trackingMapPadding`, `landscapeMapPadding`).
    var padding: UIEdgeInsets
    var mapHeight: CGFloat
    /// The part at the map's bottom that a whole path keeps clear of (`trackingFitInsets`).
    var coveredBottom: CGFloat

    /// The view the arrow is drawn for. The picture is flat and the same in both views.
    var arrowMode: MapViewMode { isSaving ? .twoD : mode }

    func arrowDirection(compass: Double?) -> Double { location.direction(in: arrowMode, compass: compass) }

    /// The camera of the chosen view on `target`: 2D is north up, 3D is tilted and turned with the arrow.
    func position(target: Coordinates, zoom: TrackingZoom, compass: Double?) -> TrackingCameraPosition {
        switch mode {
        case .twoD: return TrackingCameraPosition(target: target, zoom: zoom[mode], bearing: 0, viewingAngle: 0)
        case .threeD: return TrackingCameraPosition(
            target: target, zoom: zoom[mode], bearing: location.direction(in: mode, compass: compass),
            viewingAngle: Self.tiltedViewingAngle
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

    /// Whether a change of the view that comes with this move glides as the camera does; `isNear` is the location's.
    func isViewAnimated(isNear: Bool) -> Bool {
        switch self {
        case .follow(let animated): return animated && isNear
        case .turn(let animated): return animated
        // The map stays, and so does the way to its view.
        case .none: return true
        case .showWholePath, .restore: return false
        }
    }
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
    // A restored session is followed from Resume on, not only from the next fix on.
    if isWholePathShown && !old.isRecording && new.isRecording { return .follow(animated: !reduceMotion) }
    var laidOut = old
    laidOut.isRecording = new.isRecording
    if laidOut == new { return .none }
    // Not the user's doing: another layout (a turn of the phone too), and the stored view that was read only now.
    laidOut.padding = new.padding
    laidOut.mapHeight = new.mapHeight
    laidOut.coveredBottom = new.coveredBottom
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

/// The move once a gesture came to rest. After a zoom alone the location goes back to its place, at the new zoom; a
/// touch that changed nothing leaves a whole path in view.
func cameraMoveAfterGesture(
    isFollowing: Bool, isZoomed: Bool, isWholePathShown: Bool, reduceMotion: Bool
) -> TrackingCameraMove {
    guard isFollowing, isZoomed || !isWholePathShown else { return .none }
    return .follow(animated: !reduceMotion)
}

/// What the tracking map shows: the planned route, its traveled segment, the recorded lines of the path (one or more
/// per segment; nothing is drawn between two segments, so a Pause leaves a gap), in the colors of `colorScheme`.
struct TrackingMapContent: Equatable {
    var plannedRoute: [Coordinates]
    var traveledSegment: [Coordinates]
    var recordedLines: [PathLine]
    var colorScheme: ColorScheme

    /// `recordedLines` are those of `domain`'s `DrawnPath`: a segment of fewer than two points is already left out.
    init(
        plannedRoutePoints: [Coordinates],
        traveledSegment: [Coordinates],
        recordedLines: [PathLine],
        colorScheme: ColorScheme
    ) {
        self.plannedRoute = plannedRoutePoints
        self.traveledSegment = traveledSegmentToDraw(traveledSegment, recordedLines: recordedLines)
        self.recordedLines = recordedLines
        self.colorScheme = colorScheme
    }
}

/// The colors of the map's objects, resolved for one theme: the Maps SDK draws a marker image and a line once, in the
/// color it is given, and does not resolve a dynamic color again.
struct TrackingMapColors: Equatable {
    let plannedLine: UIColor
    let travelLine: UIColor
    let location: UIColor
    /// The sides of the 3D arrow, in its shade.
    let locationWall: UIColor
    let locationOutline = UIColor(TrailColor.mapOutlineWhite)

    init(colorScheme: ColorScheme) {
        let traits = UITraitCollection(userInterfaceStyle: UIUserInterfaceStyle(colorScheme))
        plannedLine = TrailColorRole.outline.uiColor.resolvedColor(with: traits)
        travelLine = TrailColorRole.primary.uiColor.resolvedColor(with: traits)
        location = TrailColorRole.location.uiColor.resolvedColor(with: traits)
        locationWall = location.darkened(to: 0.6)
    }
}

private extension UIColor {
    func darkened(to brightness: CGFloat) -> UIColor {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return UIColor(red: red * brightness, green: green * brightness, blue: blue * brightness, alpha: alpha)
    }
}

/// What the map has to change to go from the content it shows to the new one: a line whose points differ is
/// redrawn (or removed when it is empty now), a recorded line is redrawn only when it is not the same as before
/// (`isSameLine`).
struct TrackingMapChanges: Equatable {
    var redrawsPlannedRoute: Bool
    var redrawsTraveledSegment: Bool
    /// The indexes of the recorded lines to draw again or add: a fix changes only the last one, a new segment or a
    /// full line adds one.
    var redrawsRecordedLines: [Int]
    /// The recorded lines from this index on are removed (a new session with fewer segments); nil removes none.
    var removesRecordedLinesFrom: Int?
    /// The theme changed: every line that stays gets its new color.
    var recolors = false

    // Read only by TrackingMapChangesTests (SwiftLint's analyzer saw no production reader on 2026-11-19); kept as the
    // test's one question "is anything redrawn".
    var isEmpty: Bool {
        !redrawsPlannedRoute && !redrawsTraveledSegment && redrawsRecordedLines.isEmpty
            && removesRecordedLinesFrom == nil && !recolors
    }
}

/// `old` is nil before the map shows anything. The map is never cleared as a whole: only what differs.
func trackingMapChanges(from old: TrackingMapContent?, to new: TrackingMapContent) -> TrackingMapChanges {
    let oldLines = old?.recordedLines ?? []
    let newLines = new.recordedLines
    return TrackingMapChanges(
        redrawsPlannedRoute: (old?.plannedRoute ?? []) != new.plannedRoute,
        redrawsTraveledSegment: (old?.traveledSegment ?? []) != new.traveledSegment,
        redrawsRecordedLines: newLines.indices.filter {
            $0 >= oldLines.count || !isSameLine(oldLines[$0], newLines[$0])
        },
        removesRecordedLinesFrom: oldLines.count > newLines.count ? newLines.count : nil,
        recolors: old.map { $0.colorScheme != new.colorScheme } ?? false
    )
}

/// A line that ends with its segment is another instance with the same points. The points are read only of a line that
/// is another instance, so of one or two for a fix.
private func isSameLine(_ old: PathLine, _ new: PathLine) -> Bool {
    old === new || old.points == new.points
}

/// The drawing order of the map's overlays, lowest first (`zIndex`). The lines are no longer all created in
/// one fixed order on every update, so the order is stated: a planned route that arrives after the recorded
/// line (a restored session) must not be drawn over it, and the arrow stays on top of every line.
enum TrackingMapLayer {
    static let plannedRoute: Int32 = 0
    static let traveledSegment: Int32 = 1
    static let recordedLine: Int32 = 2
    static let positionMarker: Int32 = 3
}
