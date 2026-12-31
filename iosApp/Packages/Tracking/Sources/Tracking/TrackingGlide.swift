//
//  TrackingGlide.swift
//  Tracking
//
//  How the arrow and the camera get to a new place or direction: the arithmetic of Android's `TrackingFollowing.kt`.
//  `TrackingFollowing` gives it the frames.
//

import Foundation
import SharedKit
import UIKit

/// A value on its way to `end` as a critically damped spring: it slows down towards the end without passing it, and
/// keeps its speed when the end changes. After `4 / stiffness` seconds 9 tenths of the way are done.
struct GlidingValue: Equatable {
    private(set) var value: Double
    var end: Double
    private var speed = 0.0
    private let stiffness: Double

    init(_ value: Double, stiffness: Double) {
        self.value = value
        self.end = value
        self.stiffness = stiffness
    }

    var isAtRest: Bool { value == end && speed == 0 }

    /// Within `tolerance` of the end, and as slow, it is there.
    mutating func advance(seconds: Double, tolerance: Double) {
        let distance = value - end
        let change = speed + stiffness * distance
        let left = exp(-stiffness * seconds)
        value = end + (distance + change * seconds) * left
        speed = (speed - stiffness * change * seconds) * left
        if abs(value - end) < tolerance && abs(speed) < tolerance * stiffness { finish() }
    }

    /// For a direction in degrees: the end is `degrees`, the shorter way round.
    mutating func turn(to degrees: Double) {
        end = value + (degrees - value).remainder(dividingBy: 360)
    }

    mutating func finish() {
        value = end
        speed = 0
    }

    mutating func stop() {
        end = value
        speed = 0
    }
}

/// The glides' stiffness, per second.
private enum Stiffness {
    /// A fix a second later finds the map still moving.
    static let place = 4.0
    /// A turn is there in about a quarter of a second, so the map keeps up with the phone.
    static let turn = 12.0
}

/// Less than anyone sees.
private enum Rest {
    static let points = 0.1
    static let degrees = 0.05
    static let zoom = 0.001
}

/// A place on its way to another, straight on the map.
struct GlidingPlace: Equatable {
    private var east: GlidingValue
    private var south: GlidingValue
    /// Nil once it was stopped on the way.
    private var target: Coordinates?

    init(_ coordinates: Coordinates) {
        let point = MapWorldPoint(coordinates)
        east = GlidingValue(point.east, stiffness: Stiffness.place)
        south = GlidingValue(point.south, stiffness: Stiffness.place)
        target = coordinates
    }

    var isAtRest: Bool { east.isAtRest && south.isAtRest }

    /// At the end the target itself, not one computed back from the map's point.
    var coordinates: Coordinates {
        if isAtRest, let target { return target }
        return MapWorldPoint(east: east.value, south: south.value).coordinates
    }

    /// Where it is going, or is once it is at rest.
    var end: Coordinates { target ?? coordinates }

    /// The shorter way round the world.
    mutating func move(to coordinates: Coordinates) {
        let point = MapWorldPoint(coordinates)
        target = coordinates
        east.end = east.value + (point.east - east.value).remainder(dividingBy: 1)
        south.end = point.south
    }

    mutating func advance(seconds: Double, zoom: Double) {
        let tolerance = Rest.points / (MapWorldPoint.worldSize * pow(2, zoom))
        east.advance(seconds: seconds, tolerance: tolerance)
        south.advance(seconds: seconds, tolerance: tolerance)
    }

    mutating func finish() {
        east.finish()
        south.finish()
    }

    mutating func stop() {
        if !isAtRest { target = nil }
        east.stop()
        south.stop()
    }
}

/// The camera on its way, with the map's padding: its top differs between the two views, and the target is in the
/// middle of what the padding leaves free.
struct GlidingCamera: Equatable {
    fileprivate(set) var place: GlidingPlace
    fileprivate(set) var bearing: GlidingValue
    private(set) var zoom: GlidingValue
    private var tilt: GlidingValue
    private var paddingTop: GlidingValue
    private var paddingAtEnd: UIEdgeInsets

    init(at position: TrackingCameraPosition, padding: UIEdgeInsets) {
        place = GlidingPlace(position.target)
        bearing = GlidingValue(position.bearing, stiffness: Stiffness.turn)
        zoom = GlidingValue(Double(position.zoom), stiffness: Stiffness.place)
        tilt = GlidingValue(position.viewingAngle, stiffness: Stiffness.place)
        paddingTop = GlidingValue(padding.top, stiffness: Stiffness.place)
        paddingAtEnd = padding
    }

    var isAtRest: Bool {
        place.isAtRest && bearing.isAtRest && zoom.isAtRest && tilt.isAtRest && paddingTop.isAtRest
    }

    var isPaddingAtRest: Bool { paddingTop.isAtRest }

    var position: TrackingCameraPosition {
        TrackingCameraPosition(
            target: place.coordinates, zoom: Float(zoom.value),
            bearing: normalizedDegrees(bearing.value), viewingAngle: max(0, tilt.value)
        )
    }

    var end: TrackingCameraPosition {
        TrackingCameraPosition(
            target: place.end, zoom: Float(zoom.end), bearing: normalizedDegrees(bearing.end), viewingAngle: tilt.end
        )
    }

    var padding: UIEdgeInsets {
        var padding = paddingAtEnd
        padding.top = paddingTop.value
        return padding
    }

    mutating func move(to end: TrackingCameraPosition, padding: UIEdgeInsets) {
        place.move(to: end.target)
        bearing.turn(to: end.bearing)
        zoom.end = Double(end.zoom)
        tilt.end = end.viewingAngle
        paddingAtEnd = padding
        paddingTop.end = padding.top
    }

    mutating func advance(seconds: Double) {
        place.advance(seconds: seconds, zoom: zoom.value)
        bearing.advance(seconds: seconds, tolerance: Rest.degrees)
        zoom.advance(seconds: seconds, tolerance: Rest.zoom)
        tilt.advance(seconds: seconds, tolerance: Rest.degrees)
        paddingTop.advance(seconds: seconds, tolerance: Rest.points)
    }
}

/// The arrow and, while the app moves it, the camera. Both take the same steps in the same frames, so the arrow stays
/// in its place on the screen: the SDK's own camera animation has a course of its own, which a marker cannot keep to.
/// Each part has its own glide, so a new direction does not touch the way to a new place.
struct TrackingGlide: Equatable {
    private(set) var location: GlidingPlace
    private(set) var direction = GlidingValue(0, stiffness: Stiffness.turn)
    /// Nil while the app leaves the map where it is.
    private(set) var camera: GlidingCamera?
    /// The opening zoom of the view, on its way from one view's to the other's with the camera's zoom, so that the
    /// arrow and the lines keep their size while the view changes. Nil before the first view.
    private(set) var openingZoom: GlidingValue?

    init(location: Coordinates) {
        self.location = GlidingPlace(location)
    }

    var isAtRest: Bool {
        location.isAtRest && direction.isAtRest && camera?.isAtRest != false && openingZoom?.isAtRest != false
    }

    mutating func moveOpeningZoom(to zoom: Float, isAnimated: Bool) {
        var moved = openingZoom ?? GlidingValue(Double(zoom), stiffness: Stiffness.place)
        moved.end = Double(zoom)
        if !isAnimated { moved.finish() }
        openingZoom = moved
    }

    /// `zoom` is the map's.
    func sizeFactor(atZoom zoom: Float) -> MapSizeFactor {
        openingZoom.map { MapSizeFactor(zoom: zoom, openingZoom: Float($0.value)) } ?? .one
    }

    mutating func moveLocation(to coordinates: Coordinates, direction degrees: Double, isAnimated: Bool) {
        location.move(to: coordinates)
        direction.turn(to: degrees)
        guard !isAnimated else { return }
        location.finish()
        direction.finish()
    }

    /// `turnsCamera` is true while the map follows the arrow's direction.
    mutating func turn(to degrees: Double, turnsCamera: Bool, isAnimated: Bool) {
        direction.turn(to: degrees)
        if turnsCamera { camera?.bearing.turn(to: degrees) }
        guard !isAnimated else { return }
        direction.finish()
        if turnsCamera { camera?.bearing.finish() }
    }

    /// From where the camera is on its way, or else from what the map shows: `now` under `nowPadding`.
    mutating func moveCamera(
        to end: TrackingCameraPosition, padding: UIEdgeInsets,
        from now: TrackingCameraPosition, nowPadding: UIEdgeInsets
    ) {
        var moved = camera ?? GlidingCamera(at: now, padding: nowPadding)
        moved.move(to: end, padding: padding)
        camera = moved
    }

    /// At once on `end`; one that follows the location (`isWithLocation`) goes along where that is still on its way,
    /// and one that `turns` with the arrow does the same with the direction.
    mutating func setCamera(
        to end: TrackingCameraPosition, padding: UIEdgeInsets, isWithLocation: Bool, turns: Bool
    ) {
        var set = GlidingCamera(at: end, padding: padding)
        if isWithLocation { set.place = location }
        if isWithLocation && turns { set.bearing = direction }
        camera = set
    }

    /// Leaves the map where it is, and the arrow on its way.
    mutating func releaseCamera() {
        camera = nil
    }

    /// Leaves both where they are. The view does not stay between two.
    mutating func hold() {
        location.stop()
        direction.stop()
        openingZoom?.finish()
        camera = nil
    }

    mutating func advance(seconds: Double) {
        location.advance(seconds: seconds, zoom: camera?.zoom.value ?? Double(TrackingZoom()[.threeD]))
        direction.advance(seconds: seconds, tolerance: Rest.degrees)
        camera?.advance(seconds: seconds)
        openingZoom?.advance(seconds: seconds, tolerance: Rest.zoom)
    }
}

/// `degrees` in [0, 360).
func normalizedDegrees(_ degrees: Double) -> Double {
    let rest = degrees.truncatingRemainder(dividingBy: 360)
    return rest < 0 ? rest + 360 : rest
}

/// A point of the world's Web Mercator square, whose side is 1; `south` grows downwards from the top.
struct MapWorldPoint: Equatable {
    /// The square's side in points at zoom 0.
    static let worldSize = 256.0

    var east: Double
    var south: Double

    init(east: Double, south: Double) {
        self.east = east
        self.south = south
    }

    init(_ coordinates: Coordinates) {
        east = coordinates.longitude / 360 + 0.5
        south = 0.5 - asinh(tan(coordinates.latitude * .pi / 180)) / (2 * .pi)
    }

    var coordinates: Coordinates {
        Coordinates(
            latitude: atan(sinh((0.5 - south) * 2 * .pi)) * 180 / .pi,
            longitude: ((east - 0.5) * 360).remainder(dividingBy: 360)
        )
    }
}

/// The distance on the map in points.
func mapPoints(from start: Coordinates, to end: Coordinates, zoom: Float) -> Double {
    let (first, last) = (MapWorldPoint(start), MapWorldPoint(end))
    return hypot((last.east - first.east).remainder(dividingBy: 1), last.south - first.south)
        * MapWorldPoint.worldSize * pow(2, Double(zoom))
}
