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

/// What the coordinator needs of the map. The SDK makes a map only in an app, as it finds its resources nowhere else,
/// so the package tests have one of their own.
@MainActor
protocol TrackingMap: AnyObject {
    var camera: GMSCameraPosition { get set }
    var padding: UIEdgeInsets { get set }
    var bounds: CGRect { get }
    var isUserInteractionEnabled: Bool { get set }
    var allowsScrollWhileZooming: Bool { get set }
    /// The zooms the map can show.
    var minZoom: Float { get }
    var maxZoom: Float { get }
    /// Where the map shows the camera's target.
    var shownCentre: CGPoint { get }
    /// The map that a marker is put on.
    var markerMap: GMSMapView? { get }

    func showAgain(_ camera: GMSCameraPosition)
    func applyPaddingAgain()
    func fit(_ bounds: GMSCoordinateBounds, coveredBottom: CGFloat)
}

extension GMSMapView: TrackingMap {
    var allowsScrollWhileZooming: Bool {
        get { settings.allowScrollGesturesDuringRotateOrZoom }
        set { settings.allowScrollGesturesDuringRotateOrZoom = newValue }
    }

    var shownCentre: CGPoint { projection.point(for: camera.target) }

    var markerMap: GMSMapView? { self }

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

    /// All of `bounds` in the part that the padding and the lowest `coveredBottom` points leave free.
    func fit(_ bounds: GMSCoordinateBounds, coveredBottom: CGFloat) {
        let insets = trackingFitInsets(mapSize: self.bounds.size, padding: padding, coveredBottom: coveredBottom)
        moveCamera(GMSCameraUpdate.fit(bounds, with: insets))
    }
}

extension TrackingMapView {
    /// Moves the camera so that all of `path` is in the free box. False when it did not move: there is no path or no
    /// size, or a Finish before this one moved it already.
    static func showWholePath(_ path: [Coordinates], on mapView: GMSMapView) -> Bool {
        let mapSize = mapView.bounds.size
        let box = FinishSnapshotCamera.freeBox(mapSize: mapSize)
        guard !path.isEmpty, box != .zero else { return false }
        // The box is around the picture's centre; with a padding, the camera's centre is another one.
        let hadPadding = mapView.padding != .zero
        mapView.padding = .zero
        let vertical = (mapSize.height - box.height) / 2
        let horizontal = (mapSize.width - box.width) / 2
        let insets = UIEdgeInsets(top: vertical, left: horizontal, bottom: vertical, right: horizontal)
        guard let fitted = mapView.camera(for: GMSCoordinateBounds(path), insets: insets) else { return false }
        let center = Coordinates(latitude: fitted.target.latitude, longitude: fitted.target.longitude)
        let camera = GMSCameraPosition(FinishSnapshotCamera.position(center: center, zoom: fitted.zoom))
        guard hadPadding || camera != mapView.camera else { return false }
        mapView.camera = camera
        return true
    }
}
