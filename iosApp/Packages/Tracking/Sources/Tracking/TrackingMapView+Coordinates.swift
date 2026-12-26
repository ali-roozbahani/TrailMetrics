//
//  TrackingMapView+Coordinates.swift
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
        let current = padding
        padding = .zero
        padding = current
        moveCamera(GMSCameraUpdate.setCamera(camera))
    }
}
