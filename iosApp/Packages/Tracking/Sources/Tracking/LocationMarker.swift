//
//  LocationMarker.swift
//  Tracking
//

import GoogleMaps
import SharedKit

/// The arrow on the map. In 2D it lies on the map and the SDK turns it; in 3D it faces the screen and its image is
/// drawn for the turn it has on the map. The size of both follows the zoom (`ArrowScale`).
@MainActor
final class LocationMarker {
    /// Nil while there is no location to show.
    private(set) var marker: GMSMarker?

    private enum Look: Equatable {
        case flat(ArrowScale)
        /// `turn` is the number of `degreesPerImage` steps.
        case tilted(turn: Int, ArrowScale)

        /// Different for every look.
        var key: NSNumber {
            switch self {
            case .flat(let scale): return NSNumber(value: scale.step)
            case .tilted(let turn, let scale): return NSNumber(value: (turn + 1) * 1000 + scale.step)
            }
        }
    }

    /// Fine enough for a map that is turned under the arrow, and a turning phone needs no new image in every frame.
    private static let degreesPerImage = 2
    /// For the next `show`.
    var colors = TrackingMapColors(colorScheme: .light)
    private var look: Look?
    private var drawnColors: TrackingMapColors?
    /// Only as many as a turn by hand goes to and fro between: an image is up to about 0.15 MB.
    private let images: NSCache<NSNumber, UIImage> = {
        let images = NSCache<NSNumber, UIImage>()
        images.countLimit = 24
        return images
    }()

    /// `direction` is in degrees clockwise from north. `camera` is the map's: its bearing is the direction that is up.
    func show(
        at coordinates: Coordinates, direction: Double, mode: MapViewMode, camera: TrackingCameraPosition,
        on mapView: GMSMapView?
    ) {
        let marker = marker ?? makeMarker(on: mapView)
        let position = coordinates.locationCoordinate
        if marker.position.latitude != position.latitude || marker.position.longitude != position.longitude {
            marker.position = position
        }
        let rotation = mode == .twoD ? normalizedDegrees(direction) : 0
        if marker.rotation != rotation { marker.rotation = rotation }
        let scale = ArrowScale(zoom: camera.zoom)
        let turn = Self.imageStep(of: direction - camera.bearing)
        show(mode == .twoD ? .flat(scale) : .tilted(turn: turn, scale), on: marker)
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
        if colors != drawnColors { images.removeAllObjects() }
        look = new
        drawnColors = colors
        marker.icon = image(of: new)
        switch new {
        case .flat:
            marker.groundAnchor = flatArrowAnchor
            marker.isFlat = true
        case .tilted:
            marker.groundAnchor = tiltedArrowAnchor
            marker.isFlat = false
        }
    }

    private func image(of look: Look) -> UIImage {
        if let known = images.object(forKey: look.key) { return known }
        let image: UIImage
        switch look {
        case .flat(let scale):
            image = flatArrowImage(scale: scale, colors: colors)
        case .tilted(let turn, let scale):
            image = tiltedArrowImage(turn: Double(turn * Self.degreesPerImage), scale: scale, colors: colors)
        }
        images.setObject(image, forKey: look.key)
        return image
    }
}
