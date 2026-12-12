//
//  DetailsMapView.swift
//  History
//

import DesignSystem
import GoogleMaps
import SharedKit
import SwiftUI

/// A static, non-interactive counterpart to `Tracking`'s `TrackingMapView`: the same
/// dual-polyline idea (planned route vs. actual/traveled path), but rendered once for a
/// completed activity rather than updated live — no current-location marker, no
/// snapshot-request plumbing, just a single start/finish marker and a camera fit to the
/// recorded path's bounds. Only the theme can change while it is shown.
struct DetailsMapView: UIViewRepresentable {
    private static let defaultZoom: Float = 15
    private static let boundsPadding: CGFloat = 48

    let plan: DetailsMapPlan
    /// The app's effective theme, which can differ from the system's.
    @Environment(\.colorScheme) private var colorScheme

    func makeUIView(context: Context) -> GMSMapView {
        let boundsPoints = plan.boundsPoints
        let initialCoordinate = boundsPoints.first?.locationCoordinate ?? kCLLocationCoordinate2DInvalid

        let options = GMSMapViewOptions()
        options.frame = .zero
        options.camera = GMSCameraPosition.camera(
            withTarget: initialCoordinate,
            zoom: Self.defaultZoom
        )
        let mapView = GMSMapView(options: options)

        if !plan.plannedLine.isEmpty {
            let path = GMSMutablePath()
            for point in plan.plannedLine {
                path.add(point.locationCoordinate)
            }
            let polyline = GMSPolyline(path: path)
            polyline.strokeWidth = 4
            polyline.map = mapView
            context.coordinator.plannedLine = polyline
        }

        // One line per segment: nothing is drawn across a Pause.
        for line in plan.recordedLines {
            let path = GMSMutablePath()
            for point in line {
                path.add(point.locationCoordinate)
            }
            let polyline = GMSPolyline(path: path)
            polyline.strokeWidth = 4
            polyline.map = mapView
            context.coordinator.recordedLines.append(polyline)
        }

        if let startCoordinate = plan.startPoint {
            let marker = GMSMarker(position: startCoordinate.locationCoordinate)
            marker.title = String(localized: "Start / Finish", bundle: .module)
            marker.map = mapView
            context.coordinator.startMarker = marker
        }

        // Deferred to the next run loop turn: `mapView`'s frame is still `.zero` here,
        // before SwiftUI's own layout pass has sized it to the `.frame(height:)` applied
        // where this view is embedded — fitting bounds against a zero-sized view produces
        // a degenerate camera. Same "wait out the current update pass" idiom already used
        // for the snapshot-reset in `TrackingMapView.updateUIView`.
        if boundsPoints.count > 1 {
            DispatchQueue.main.async {
                var bounds = GMSCoordinateBounds()
                for point in boundsPoints {
                    bounds = bounds.includingCoordinate(point.locationCoordinate)
                }
                mapView.moveCamera(.fit(bounds, withPadding: Self.boundsPadding))
            }
        }

        return mapView
    }

    /// Runs right after `makeUIView` too, which leaves the colors to it.
    func updateUIView(_ mapView: GMSMapView, context: Context) {
        let coordinator = context.coordinator
        guard coordinator.shownColorScheme != colorScheme else { return }
        coordinator.shownColorScheme = colorScheme
        mapView.overrideUserInterfaceStyle = UIUserInterfaceStyle(colorScheme)
        coordinator.recolor(with: DetailsMapColors(colorScheme: colorScheme))
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    @MainActor
    final class Coordinator {
        var shownColorScheme: ColorScheme?
        var plannedLine: GMSPolyline?
        var recordedLines: [GMSPolyline] = []
        var startMarker: GMSMarker?

        /// `pinImage` is a parameter for the package tests: the SDK's needs the app's Maps resource bundle.
        func recolor(
            with colors: DetailsMapColors,
            pinImage: (UIColor) -> UIImage? = { GMSMarker.markerImage(with: $0) }
        ) {
            plannedLine?.strokeColor = colors.plannedLine
            for line in recordedLines {
                line.strokeColor = colors.recordedLine
            }
            startMarker?.icon = pinImage(colors.startPin)
        }
    }
}

private extension Coordinates {
    var locationCoordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}
