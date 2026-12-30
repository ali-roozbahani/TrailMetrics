//
//  RouteMapPlan.swift
//  Route
//
//  What the route map's camera does with a restored plan. The same rule as Android's `isPlanFitNeeded`
//  and `RouteState.planPoints` (feature-route), and as the tracking map's
//  `cameraPlan(for:pathAlreadySeen:isRecording:)`.
//

import DesignSystem
import GoogleMaps
import SharedKit
import SwiftUI

/// A plan whose first waypoints arrive two or more at a time is a restored one.
private let minimumWaypointsToFit = 2

/// Whether the camera fits the whole plan. `planAlreadySeen` is true once non-empty `waypoints` have been
/// handled. A restored plan arrives with two or more waypoints as its first non-empty ones: fit it once.
/// Waypoints the user taps arrive one at a time, so the camera stays where the user moved it.
func isPlanFitNeeded(waypoints: [RoutePoint], planAlreadySeen: Bool) -> Bool {
    !planAlreadySeen && waypoints.count >= minimumWaypointsToFit
}

/// When the camera fits a repeated route (design/repeat-route/spec.md, "Behaviour"): once when it opens, and again when
/// the panel's height changes the area above it, until the user moves the map.
struct RepeatedRouteFit {
    let fitted: Int?
    let isPaddingChanged: Bool
    let isCameraWhereFitLeftIt: Bool

    func isNeeded(for shown: Int) -> Bool {
        fitted != shown || (isPaddingChanged && isCameraWhereFitLeftIt)
    }
}

func planPoints(startPoint: Coordinates?, waypoints: [RoutePoint], generatedRoute: Route?) -> [Coordinates] {
    (startPoint.map { [$0] } ?? []) + waypoints.map(\.coordinates) + (generatedRoute?.points.map(\.coordinates) ?? [])
}

/// From this many points the preview closes back to the start pin (`route.ready`).
private let pointsToClosePreview = 3

/// The dashed preview's line: the start pin, then the points in order, and back to the start pin from three points.
/// Empty once a route is shown (the solid line replaces it) and when there are fewer than two points to join. Without a
/// start pin (no location) it joins the points alone.
func dashedPreviewPath(startPoint: Coordinates?, waypoints: [RoutePoint], generatedRoute: Route?) -> [Coordinates] {
    guard generatedRoute == nil else { return [] }
    let points = waypoints.map(\.coordinates)
    guard let startPoint else { return points.count >= 2 ? points : [] }
    guard !points.isEmpty else { return [] }
    let closing = points.count >= pointsToClosePreview ? [startPoint] : []
    return [startPoint] + points + closing
}

/// The number a waypoint's pin shows. The view model keeps `order` as the point's place in the plan from 0, also
/// after a point is removed, so a pin whose number changes is a new `RoutePoint` and a new marker.
func waypointNumber(_ point: RoutePoint) -> Int {
    Int(point.order) + 1
}

/// What the route map shows: the start marker, one marker per waypoint and the generated route's line, in the colors
/// of `colorScheme`.
struct RouteMapContent: Equatable {
    var startPoint: Coordinates?
    var waypoints: [RoutePoint]
    var routePath: [Coordinates]
    var previewPath: [Coordinates]
    var colorScheme: ColorScheme
    /// False for the pin of a repeated route, whose taps do nothing.
    var isStartPinTappable: Bool

    init(
        startPoint: Coordinates?,
        waypoints: [RoutePoint],
        generatedRoute: Route?,
        colorScheme: ColorScheme,
        isStartPinTappable: Bool = true
    ) {
        self.startPoint = startPoint
        self.waypoints = waypoints
        self.routePath = generatedRoute?.points.map(\.coordinates) ?? []
        self.previewPath = dashedPreviewPath(
            startPoint: startPoint, waypoints: waypoints, generatedRoute: generatedRoute
        )
        self.colorScheme = colorScheme
        self.isStartPinTappable = isStartPinTappable
    }
}

/// The colors of the map's objects, resolved for one theme: the Maps SDK draws a marker image and a line once, in the
/// color it is given, and does not resolve a dynamic color again.
struct RouteMapColors: Equatable {
    let startPin: UIColor
    let waypointPin: UIColor
    let routeLine: UIColor
    let previewLine: UIColor
    let waypointPinOutline: UIColor

    init(colorScheme: ColorScheme) {
        let traits = UITraitCollection(userInterfaceStyle: UIUserInterfaceStyle(colorScheme))
        startPin = TrailColorRole.primary.uiColor.resolvedColor(with: traits)
        waypointPin = TrailColorRole.waypoint.uiColor.resolvedColor(with: traits)
        routeLine = TrailColorRole.primary.uiColor.resolvedColor(with: traits)
        previewLine = TrailColorRole.onSurfaceVariant.uiColor.resolvedColor(with: traits)
        waypointPinOutline = UIColor(TrailColor.mapOutlineWhite)
    }
}

/// The waypoint pin of `design/route/index.html` (36 by 44, the number in the head), drawn in a 44 by 44 image: the
/// SDK takes a marker's image as its hit area, which must be at least 44 pt. The tip is at the bottom centre, where the
/// marker's default ground anchor puts the point.
func waypointPinImage(number: Int, colors: RouteMapColors) -> UIImage {
    let size = CGSize(width: 44, height: 44)
    let headCenter = CGPoint(x: 22, y: 17)
    let headRadius: CGFloat = 14
    return UIGraphicsImageRenderer(size: size).image { _ in
        let pin = UIBezierPath()
        pin.move(to: CGPoint(x: 22, y: 42))
        pin.addCurve(
            to: CGPoint(x: 8, y: 17), controlPoint1: CGPoint(x: 22, y: 42), controlPoint2: CGPoint(x: 8, y: 27)
        )
        pin.addArc(withCenter: headCenter, radius: headRadius, startAngle: .pi, endAngle: 0, clockwise: true)
        pin.addCurve(
            to: CGPoint(x: 22, y: 42), controlPoint1: CGPoint(x: 36, y: 27), controlPoint2: CGPoint(x: 22, y: 42)
        )
        pin.close()
        pin.lineWidth = 2
        pin.lineJoinStyle = .round
        colors.waypointPin.setFill()
        pin.fill()
        colors.waypointPinOutline.setStroke()
        pin.stroke()

        let label = NSAttributedString(string: number.formatted(), attributes: [
            .font: UIFont.systemFont(ofSize: 13, weight: .bold),
            .foregroundColor: colors.waypointPinOutline
        ])
        let labelSize = label.size()
        label.draw(at: CGPoint(x: headCenter.x - labelSize.width / 2, y: headCenter.y - labelSize.height / 2))
    }
}

/// One period of the preview's dashes, 3 wide: 7 pt of `previewLine`, then 7 pt clear. The SDK repeats a stamp image
/// along the line, scaled to the line's width.
func previewDashImage(colors: RouteMapColors) -> UIImage {
    let dash: CGFloat = 7
    let width = RouteMapLineWidth.preview
    return UIGraphicsImageRenderer(size: CGSize(width: width, height: dash * 2)).image { context in
        colors.previewLine.setFill()
        context.fill(CGRect(x: 0, y: 0, width: width, height: dash))
    }
}

/// The preview's style: the dash image stamped on a transparent stroke. A dash length of the SDK's span lengths would
/// be in meters, and the design's 7 on 7 off is in points at every zoom.
func previewLineSpans(colors: RouteMapColors) -> [GMSStyleSpan] {
    let stamp = GMSTextureStyle(image: previewDashImage(colors: colors))
    return [GMSStyleSpan(style: GMSStrokeStyle.transparentStroke(withStamp: stamp))]
}

enum RouteMapPadding {
    /// Between the panel's top and the SDK's logo: the bottom stack's row of the logo and the zoom buttons.
    static let gapAbovePanel = TrailSpacing.space2
}

/// The map's bottom padding (`GMSMapView.padding`): the SDK draws its logo and controls inside the padded area, so they
/// sit above the panel instead of under it (design/route/spec.md, "Layout (both platforms)": the panel never covers the
/// logo). Both values are in one coordinate space; zero until the panel is laid out over the map.
func routeMapBottomPadding(mapMaxY: CGFloat, panelMinY: CGFloat) -> CGFloat {
    guard panelMinY < mapMaxY else { return 0 }
    return mapMaxY - panelMinY + RouteMapPadding.gapAbovePanel
}

/// The widths of the route map's lines in points (`design/route/spec.md`, "Layout (both platforms)", map overlays).
enum RouteMapLineWidth {
    static let route = TrailMapLine.width
    static let preview: CGFloat = 3
}

/// What the map has to change to go from the content it shows to the new one.
struct RouteMapChanges: Equatable {
    /// The start marker is replaced (removed, and added again when there is a start point).
    var replacesStartMarker: Bool
    /// The start marker stays and gets another position: only a repeated route's, which follows the user.
    var movesStartMarker = false
    var removedWaypoints: [RoutePoint]
    var addedWaypoints: [RoutePoint]
    /// The route line is replaced (removed, and drawn again when the path is not empty).
    var replacesRouteLine: Bool
    /// The theme changed: every marker and the line that stay get their new color.
    var recolors = false

    // Read only by RouteMapChangesTests (SwiftLint's analyzer saw no production reader on 2026-11-19); kept as the
    // test's one question "is anything redrawn".
    var isEmpty: Bool {
        !replacesStartMarker && !movesStartMarker && removedWaypoints.isEmpty && addedWaypoints.isEmpty
            && !replacesRouteLine && !recolors
    }
}

/// `old` is nil before the map shows anything. The map is never cleared as a whole: only what differs.
func routeMapChanges(from old: RouteMapContent?, to new: RouteMapContent) -> RouteMapChanges {
    let oldWaypoints = old?.waypoints ?? []
    let isStartChanged = old?.startPoint != new.startPoint
    let isTappableChanged = new.startPoint != nil && (old?.isStartPinTappable ?? true) != new.isStartPinTappable
    let staysAsRepeatedPin = old?.startPoint != nil && new.startPoint != nil
        && old?.isStartPinTappable == false && !new.isStartPinTappable
    return RouteMapChanges(
        replacesStartMarker: !staysAsRepeatedPin && (isStartChanged || isTappableChanged),
        movesStartMarker: staysAsRepeatedPin && isStartChanged,
        removedWaypoints: oldWaypoints.filter { !new.waypoints.contains($0) },
        addedWaypoints: new.waypoints.filter { !oldWaypoints.contains($0) },
        replacesRouteLine: (old?.routePath ?? []) != new.routePath,
        recolors: old.map { $0.colorScheme != new.colorScheme } ?? false
    )
}
