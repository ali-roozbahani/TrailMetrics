//
//  DetailsMapView.swift
//  History
//

import DesignSystem
import GoogleMaps
import SharedKit
import SwiftUI

/// A static counterpart to `Tracking`'s `TrackingMapView`: the same dual-polyline idea
/// (planned route vs. actual/traveled path), but drawn once for a completed activity rather
/// than updated live: no current-location marker, no snapshot-request plumbing, just a single
/// start/finish marker and a camera that fits the recorded path and the plan. Only the theme and
/// the insets can change while it is shown.
struct DetailsMapView: UIViewRepresentable {
    private static let defaultZoom: Float = 15
    /// Around the fitted points, inside the insets: the start pin, about 40 pt tall, stays clear of the buttons.
    private static let boundsPadding = TrailSpacing.space7
    // design/history/index.html.
    private static let recordedLineWidth: CGFloat = 6
    private static let plannedLineWidth: CGFloat = 5

    let plan: DetailsMapPlan
    /// What covers the map's edges; nil until it is measured, and then the camera is not fitted yet.
    let insets: DetailsMapInsets?
    /// Set once the map has rendered its tiles for the first time.
    @Binding var isMapLoaded: Bool
    /// The app's effective theme, which can differ from the system's.
    @Environment(\.colorScheme) private var colorScheme

    func makeUIView(context: Context) -> GMSMapView {
        let initialCoordinate = plan.startPoint?.locationCoordinate ?? kCLLocationCoordinate2DInvalid

        let options = GMSMapViewOptions()
        options.frame = .zero
        options.camera = GMSCameraPosition.camera(
            withTarget: initialCoordinate,
            zoom: Self.defaultZoom
        )
        let mapView = GMSMapView(options: options)
        mapView.delegate = context.coordinator
        // The insets are measured from the map's own edges, under the bars: they hold the safe area.
        mapView.paddingAdjustmentBehavior = .never

        if !plan.plannedLine.isEmpty {
            let path = GMSMutablePath()
            for point in plan.plannedLine {
                path.add(point.locationCoordinate)
            }
            let polyline = GMSPolyline(path: path)
            polyline.strokeWidth = Self.plannedLineWidth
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
            polyline.strokeWidth = Self.recordedLineWidth
            polyline.zIndex = 1
            polyline.map = mapView
            context.coordinator.recordedLines.append(polyline)
        }

        if let startCoordinate = plan.startPoint {
            let marker = GMSMarker(position: startCoordinate.locationCoordinate)
            marker.title = String(localized: "Start / Finish", bundle: .module)
            marker.map = mapView
            context.coordinator.startMarker = marker
        }

        return mapView
    }

    /// Runs right after `makeUIView` too, which leaves the colors and the camera to it.
    func updateUIView(_ mapView: GMSMapView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onTilesRendered = { if !isMapLoaded { isMapLoaded = true } }
        if coordinator.shownColorScheme != colorScheme {
            coordinator.shownColorScheme = colorScheme
            mapView.overrideUserInterfaceStyle = UIUserInterfaceStyle(colorScheme)
            coordinator.recolor(with: DetailsMapColors(colorScheme: colorScheme))
        }
        if let insets, coordinator.shownInsets != insets {
            coordinator.shownInsets = insets
            fitCamera(of: mapView, in: insets)
        }
    }

    private func fitCamera(of mapView: GMSMapView, in insets: DetailsMapInsets) {
        mapView.padding = UIEdgeInsets(top: insets.top, left: 0, bottom: insets.bottom, right: 0)
        guard plan.fitsCamera else { return }
        var bounds = GMSCoordinateBounds()
        for point in plan.boundsPoints {
            bounds = bounds.includingCoordinate(point.locationCoordinate)
        }
        // On the next main-actor turn: the map may not have its size yet in this update pass, and fitting
        // bounds against a zero-sized view gives a degenerate camera (as `RouteMapView`).
        Task { @MainActor [weak mapView] in
            mapView?.moveCamera(.fit(bounds, withPadding: Self.boundsPadding))
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    @MainActor
    final class Coordinator: NSObject, @preconcurrency GMSMapViewDelegate {
        var shownColorScheme: ColorScheme?
        var shownInsets: DetailsMapInsets?
        var onTilesRendered: () -> Void = {}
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

        func mapViewDidFinishTileRendering(_ mapView: GMSMapView) {
            onTilesRendered()
        }
    }
}

private extension Coordinates {
    var locationCoordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}
