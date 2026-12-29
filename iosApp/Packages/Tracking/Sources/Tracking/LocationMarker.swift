//
//  LocationMarker.swift
//  Tracking
//

import GoogleMaps
import SharedKit

/// The arrow on the map. In 2D it lies on the map and the SDK turns it; in 3D it faces the screen and its image is
/// drawn for the turn it has on the map.
@MainActor
final class LocationMarker {
    /// Nil while there is no location to show.
    private(set) var marker: GMSMarker?

    private enum Look: Equatable {
        case flat
        /// The number of `degreesPerImage` steps.
        case tilted(turn: Int)
    }

    /// Fine enough for a map that is turned under the arrow, and a turning phone needs no new image in every frame.
    private static let degreesPerImage = 2
    /// For the next `show`.
    var colors = TrackingMapColors(colorScheme: .light)
    private var look: Look?
    private var drawnColors: TrackingMapColors?
    /// Only as many as a turn by hand goes to and fro between: an image is about 0.4 MB.
    private let tiltedImages: NSCache<NSNumber, UIImage> = {
        let images = NSCache<NSNumber, UIImage>()
        images.countLimit = 24
        return images
    }()

    /// `direction` is in degrees clockwise from north, `bearing` the direction that is up on the map.
    func show(
        at coordinates: Coordinates, direction: Double, mode: MapViewMode, bearing: Double, on mapView: GMSMapView?
    ) {
        let marker = marker ?? makeMarker(on: mapView)
        let position = coordinates.locationCoordinate
        if marker.position.latitude != position.latitude || marker.position.longitude != position.longitude {
            marker.position = position
        }
        let rotation = mode == .twoD ? normalizedDegrees(direction) : 0
        if marker.rotation != rotation { marker.rotation = rotation }
        show(mode == .twoD ? .flat : .tilted(turn: Self.imageStep(of: direction - bearing)), on: marker)
    }

    func hide() {
        marker?.map = nil
        marker = nil
        look = nil
    }

    private func makeMarker(on mapView: GMSMapView?) -> GMSMarker {
        let new = GMSMarker()
        // A tap on a marker moves the camera to it, and this one has nothing to tell.
        new.isTappable = false
        new.zIndex = TrackingMapLayer.positionMarker
        new.map = mapView
        marker = new
        return new
    }

    private static func imageStep(of turn: Double) -> Int {
        let step = Int((normalizedDegrees(turn) / Double(degreesPerImage)).rounded())
        return step % (360 / degreesPerImage)
    }

    private func show(_ new: Look, on marker: GMSMarker) {
        guard new != look || colors != drawnColors else { return }
        if colors != drawnColors { tiltedImages.removeAllObjects() }
        look = new
        drawnColors = colors
        switch new {
        case .flat:
            marker.icon = flatArrowImage(colors: colors)
            marker.groundAnchor = flatArrowAnchor
            marker.isFlat = true
        case .tilted(let turn):
            marker.icon = tiltedImage(turn: turn)
            marker.groundAnchor = tiltedArrowAnchor
            marker.isFlat = false
        }
    }

    private func tiltedImage(turn: Int) -> UIImage {
        let key = NSNumber(value: turn)
        if let known = tiltedImages.object(forKey: key) { return known }
        let image = tiltedArrowImage(turn: Double(turn * Self.degreesPerImage), colors: colors)
        tiltedImages.setObject(image, forKey: key)
        return image
    }
}
