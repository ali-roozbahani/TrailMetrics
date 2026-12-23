//
//  RouteMapView.swift
//  Route
//

import CoreLocation
import DesignSystem
import GoogleMaps
import SharedKit
import SwiftUI
import UIKit

struct RouteMapView: UIViewRepresentable {
    private static let defaultZoom: Float = 15
    /// As on the tracking map.
    private static let fitPadding: CGFloat = 64

    let startPoint: Coordinates?
    let waypoints: [RoutePoint]
    let generatedRoute: Route?
    let onMapTapped: (Coordinates) -> Void
    let onWaypointTapped: (RoutePoint) -> Void
    /// `RouteViewModel.shownRepeatedRoute`.
    let shownRepeatedRoute: Int?
    /// Google Maps' own location dot, shown only with the permission: without it the SDK would ask the user.
    let showsCurrentLocation: Bool
    /// Keeps the SDK's logo and controls above the panel (`routeMapBottomPadding`).
    let bottomPadding: CGFloat
    @Binding var mapView: GMSMapView?
    /// Set once the map has rendered its tiles for the first time.
    @Binding var isMapLoaded: Bool
    /// The app's effective theme, which can differ from the system's.
    @Environment(\.colorScheme) private var colorScheme

    func makeUIView(context: Context) -> GMSMapView {
        let options = GMSMapViewOptions()
        options.frame = .zero
        options.camera = GMSCameraPosition.camera(withLatitude: 0, longitude: 0, zoom: Self.defaultZoom)
        let mapView = GMSMapView(options: options)
        mapView.delegate = context.coordinator
        // `bottomPadding` is measured from the map's own bottom edge, under the tab bar: it holds the safe area.
        mapView.paddingAdjustmentBehavior = .never

        DispatchQueue.main.async {
            self.mapView = mapView
        }

        return mapView
    }

    func updateUIView(_ mapView: GMSMapView, context: Context) {
        context.coordinator.parent = self

        let coordinator = context.coordinator

        let showsDot = showsCurrentLocation && coordinator.mayReadLocation
        if mapView.isMyLocationEnabled != showsDot {
            mapView.isMyLocationEnabled = showsDot
        }
        // Compared before the padding changes, which moves the camera too.
        let repeatedRouteFit = RepeatedRouteFit(
            fitted: coordinator.fittedRepeatedRoute,
            isPaddingChanged: mapView.padding.bottom != bottomPadding,
            isCameraWhereFitLeftIt: coordinator.fittedCamera == mapView.camera
        )
        if repeatedRouteFit.isPaddingChanged {
            mapView.padding = UIEdgeInsets(top: 0, left: 0, bottom: bottomPadding, right: 0)
        }
        if let shownRepeatedRoute {
            if repeatedRouteFit.isNeeded(for: shownRepeatedRoute) {
                fitRepeatedRoute(shownRepeatedRoute, on: mapView, coordinator: coordinator)
            }
        } else {
            coordinator.fittedRepeatedRoute = nil
            updateCamera(mapView, coordinator: coordinator)
        }

        let content = RouteMapContent(
            startPoint: startPoint,
            waypoints: waypoints,
            generatedRoute: generatedRoute,
            colorScheme: colorScheme
        )
        if coordinator.shown?.colorScheme != colorScheme {
            mapView.overrideUserInterfaceStyle = UIUserInterfaceStyle(colorScheme)
        }
        apply(routeMapChanges(from: coordinator.shown, to: content), of: content, on: mapView, coordinator: coordinator)
        coordinator.shown = content
    }

    /// Only what changed is touched: the markers and the line that stay are the same objects as before.
    private func apply(
        _ changes: RouteMapChanges,
        of content: RouteMapContent,
        on mapView: GMSMapView,
        coordinator: Coordinator
    ) {
        let colors = RouteMapColors(colorScheme: content.colorScheme)
        if changes.recolors {
            coordinator.recolor(with: colors)
        }

        if changes.replacesStartMarker {
            coordinator.startMarker?.map = nil
            coordinator.startMarker = content.startPoint.map { point in
                let marker = GMSMarker(position: point.locationCoordinate)
                marker.title = String(localized: "Start / Finish", bundle: .module)
                marker.icon = GMSMarker.markerImage(with: colors.startPin)
                marker.map = mapView
                return marker
            }
        }

        for point in changes.removedWaypoints {
            coordinator.waypointMarkers.removeValue(forKey: point)?.map = nil
        }
        for point in changes.addedWaypoints {
            let marker = GMSMarker(position: point.coordinates.locationCoordinate)
            marker.icon = waypointPinImage(number: waypointNumber(point), colors: colors)
            marker.userData = point
            marker.map = mapView
            coordinator.waypointMarkers[point] = marker
        }

        if coordinator.shown?.previewPath != content.previewPath {
            coordinator.previewLine?.map = nil
            coordinator.previewLine = nil
            if !content.previewPath.isEmpty {
                let polyline = GMSPolyline(path: Self.path(of: content.previewPath))
                polyline.strokeWidth = RouteMapLineWidth.preview
                polyline.spans = previewLineSpans(colors: colors)
                polyline.map = mapView
                coordinator.previewLine = polyline
            }
        }

        if changes.replacesRouteLine {
            coordinator.routeLine?.map = nil
            coordinator.routeLine = nil
            if !content.routePath.isEmpty {
                let polyline = GMSPolyline(path: Self.path(of: content.routePath))
                polyline.strokeWidth = RouteMapLineWidth.route
                polyline.strokeColor = colors.routeLine
                polyline.map = mapView
                coordinator.routeLine = polyline
            }
        }
    }

    private static func path(of points: [Coordinates]) -> GMSMutablePath {
        let path = GMSMutablePath()
        for coordinates in points {
            path.add(coordinates.locationCoordinate)
        }
        return path
    }

    private func fitRepeatedRoute(_ shown: Int, on mapView: GMSMapView, coordinator: Coordinator) {
        coordinator.fittedRepeatedRoute = shown
        // Reset goes to the current location, also when the camera was there before the repeated route.
        coordinator.lastCameraCoordinates = nil
        let points = planPoints(startPoint: nil, waypoints: [], generatedRoute: generatedRoute)
        fit(points, on: mapView) { [weak coordinator] camera in coordinator?.fittedCamera = camera }
    }

    /// On the next main-actor turn: the map has no size before its first layout, as on the tracking map.
    private func fit(
        _ points: [Coordinates],
        on mapView: GMSMapView,
        completion: @escaping @MainActor (GMSCameraPosition) -> Void = { _ in }
    ) {
        var bounds = GMSCoordinateBounds()
        for point in points {
            bounds = bounds.includingCoordinate(point.locationCoordinate)
        }
        Task { @MainActor [weak mapView] in
            guard let mapView else { return }
            mapView.moveCamera(GMSCameraUpdate.fit(bounds, withPadding: Self.fitPadding))
            completion(mapView.camera)
        }
    }

    private func updateCamera(_ mapView: GMSMapView, coordinator: Coordinator) {
        let isFitNeeded = isPlanFitNeeded(waypoints: waypoints, planAlreadySeen: coordinator.planAlreadySeen)
        if !waypoints.isEmpty { coordinator.planAlreadySeen = true }
        if isFitNeeded {
            // A restored plan: all of it in view, once.
            fit(planPoints(startPoint: startPoint, waypoints: waypoints, generatedRoute: generatedRoute), on: mapView)
            coordinator.lastCameraCoordinates = startPoint
        } else if let startPoint, coordinator.lastCameraCoordinates != startPoint {
            mapView.showLocation(startPoint.locationCoordinate, zoom: Self.defaultZoom)
            coordinator.lastCameraCoordinates = startPoint
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    final class Coordinator: NSObject, GMSMapViewDelegate {
        var parent: RouteMapView
        var lastCameraCoordinates: Coordinates?
        /// True once non-empty waypoints were handled (`isPlanFitNeeded(waypoints:planAlreadySeen:)`). Not
        /// kept across launches: after process death the restored plan is fitted.
        var planAlreadySeen = false
        /// The repeated route the camera was fitted to last, and where that left the camera.
        var fittedRepeatedRoute: Int?
        var fittedCamera: GMSCameraPosition?
        /// What the map shows now, and the objects that draw it, so an update touches only what changed.
        var shown: RouteMapContent?
        var startMarker: GMSMarker?
        var waypointMarkers: [RoutePoint: GMSMarker] = [:]
        var routeLine: GMSPolyline?
        var previewLine: GMSPolyline?
        private let locationManager = CLLocationManager()

        /// The system's answer now; reading it never asks.
        var mayReadLocation: Bool {
            [.authorizedWhenInUse, .authorizedAlways].contains(locationManager.authorizationStatus)
        }

        init(parent: RouteMapView) {
            self.parent = parent
        }

        /// The images and the spans are parameters for the package tests: the SDK's pin needs the app's Maps resource
        /// bundle.
        func recolor(
            with colors: RouteMapColors,
            pinImage: (UIColor) -> UIImage? = { GMSMarker.markerImage(with: $0) },
            numberedPinImage: (Int, RouteMapColors) -> UIImage = { waypointPinImage(number: $0, colors: $1) },
            previewSpans: (RouteMapColors) -> [GMSStyleSpan] = { previewLineSpans(colors: $0) }
        ) {
            startMarker?.icon = pinImage(colors.startPin)
            for (point, marker) in waypointMarkers {
                marker.icon = numberedPinImage(waypointNumber(point), colors)
            }
            routeLine?.strokeColor = colors.routeLine
            previewLine?.spans = previewSpans(colors)
        }

        /// The first tile rendering ends `first_map_frame_ms` and marks the map loaded (the SDK calls it on the main
        /// thread).
        func mapViewDidFinishTileRendering(_ mapView: GMSMapView) {
            guard !parent.isMapLoaded else { return }
            FirstMapFrameSignpost.end()
            parent.isMapLoaded = true
        }

        func mapView(_ mapView: GMSMapView, didTap marker: GMSMarker) -> Bool {
            guard let point = marker.userData as? RoutePoint else { return false }
            parent.onWaypointTapped(point)
            return true
        }

        /// A tap adds a point (O1); a tap on a pin goes to `didTap marker` instead, and a long press adds nothing.
        func mapView(_ mapView: GMSMapView, didTapAt coordinate: CLLocationCoordinate2D) {
            guard parent.shownRepeatedRoute == nil else { return }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            parent.onMapTapped(Coordinates(latitude: coordinate.latitude, longitude: coordinate.longitude))
        }
    }
}

private extension Coordinates {
    var locationCoordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}
