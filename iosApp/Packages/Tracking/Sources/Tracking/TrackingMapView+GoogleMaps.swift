//
//  TrackingMapView+GoogleMaps.swift
//  Tracking
//
//  Between the types of the map's decisions and those of the Maps SDK.
//

import GoogleMaps
import SharedKit

extension GMSCoordinateBounds {
    convenience init(_ path: [Coordinates]) {
        let line = GMSMutablePath()
        path.forEach { line.add($0.locationCoordinate) }
        self.init(path: line)
    }
}

extension GMSCameraPosition {
    convenience init(_ position: TrackingCameraPosition) {
        self.init(
            target: position.target.locationCoordinate, zoom: position.zoom,
            bearing: position.bearing, viewingAngle: position.viewingAngle
        )
    }
}

extension TrackingCameraPosition {
    init(_ camera: GMSCameraPosition) {
        self.init(
            target: Coordinates(latitude: camera.target.latitude, longitude: camera.target.longitude),
            zoom: camera.zoom, bearing: camera.bearing, viewingAngle: camera.viewingAngle
        )
    }
}

extension Coordinates {
    var locationCoordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

extension GMSMapView {
    func show(_ camera: GMSCameraPosition, animated: Bool) {
        if animated { animate(to: camera) } else { self.camera = camera }
    }

    /// For a camera and a padding the map already has: the SDK does nothing for equal values, also when the location
    /// is not where they put it.
    func showAgain(_ camera: GMSCameraPosition) {
        applyPaddingAgain()
        moveCamera(GMSCameraUpdate.setCamera(camera))
    }

    /// The camera's target stays the same and goes to the middle of what the padding leaves free.
    func applyPaddingAgain() {
        let current = padding
        padding = .zero
        padding = current
    }
}

extension TrackingMapView {
    /// Draws `points` with `line`: updated in place, new when there is none, removed when there are no points.
    func update(
        _ line: inout GMSPolyline?,
        to points: [Coordinates],
        color: UIColor,
        layer: Int32,
        on mapView: GMSMapView
    ) {
        guard !points.isEmpty else {
            line?.map = nil
            line = nil
            return
        }
        let path = GMSMutablePath()
        for point in points {
            path.add(point.locationCoordinate)
        }
        if let line {
            line.path = path
        } else {
            let polyline = GMSPolyline(path: path)
            polyline.strokeWidth = 4
            polyline.strokeColor = color
            polyline.zIndex = layer
            polyline.map = mapView
            line = polyline
        }
    }
}
