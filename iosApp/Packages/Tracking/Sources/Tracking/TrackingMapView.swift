//
//  TrackingMapView.swift
//  Tracking
//

import DesignSystem
import GoogleMaps
import SharedKit
import SwiftUI
import UIKit

/// A dedicated map view rather than reusing `Route`'s `RouteMapView`: that type is
/// internal to the `Route` package (not reusable across SPM package boundaries) and is
/// shaped around Route-specific concerns (waypoint tap handling, a single generated
/// route polyline) that don't apply here — Tracking instead needs three independent
/// polylines (planned, traveled, recorded) plus a moving current-location marker, with no tap
/// handling at all.
struct TrackingMapView: UIViewRepresentable {
    private static let defaultZoom: Float = 15

    let startPoint: Coordinates
    let plannedRoutePoints: [Coordinates]
    let traveledSegment: [Coordinates]
    /// The GPS points of the session: the camera fits or follows them.
    let recordedPath: [Coordinates]
    /// The lines drawn of `recordedPath` (`domain`'s `pathLines`), above the planned route and the traveled segment.
    let recordedLines: [PathLine]
    let currentLocation: Coordinates?
    /// What the card and the controls cover (`trackingMapPadding`).
    let padding: UIEdgeInsets
    /// From the tap on Save or Finish until the save failed: the map stays as the picture needs it (`showWholePath`).
    let isSaving: Bool

    // Inversion of control for the Finish-snapshot flow: TrackingView never holds a
    // raw GMSMapView. It requests a snapshot by writing a new UUID here; this view is
    // the only thing that ever touches the live GMSMapView (via the `mapView`
    // parameter `updateUIView` already receives on every call — no separate stored
    // reference needed), and reports the result back through `onSnapshotReady`. This
    // was previously a `@Binding var mapView: GMSMapView?` plus a `mapView = nil`
    // reset at three call sites in TrackingView — a second, independently-timed
    // strong reference to the map view that raced against SwiftUI's own single
    // UIViewRepresentable teardown pass and caused a GMSMapView dealloc crash.
    // Removing that second reference entirely (rather than timing it more carefully)
    // is the fix.
    @Binding var snapshotRequestID: UUID?
    let onSnapshotReady: (String?) -> Void
    /// The app's effective theme, which can differ from the system's.
    @Environment(\.colorScheme) private var colorScheme

    func makeUIView(context: Context) -> GMSMapView {
        let options = GMSMapViewOptions()
        options.frame = .zero
        options.camera = GMSCameraPosition.camera(
            withLatitude: startPoint.latitude,
            longitude: startPoint.longitude,
            zoom: Self.defaultZoom
        )
        let mapView = GMSMapView(options: options)
        mapView.delegate = context.coordinator
        // `padding` is measured from the map's own edges, so it holds the safe areas.
        mapView.paddingAdjustmentBehavior = .never
        // The layout has no place for it (design/tracking/spec.md, "Layout"); the SDK has no zoom buttons on iOS.
        mapView.settings.compassButton = false
        return mapView
    }

    func updateUIView(_ mapView: GMSMapView, context: Context) {
        let markerCoordinates = currentLocation ?? startPoint
        let content = TrackingMapContent(
            plannedRoutePoints: plannedRoutePoints,
            traveledSegment: traveledSegment,
            recordedLines: recordedLines,
            marker: markerCoordinates,
            colorScheme: colorScheme
        )
        let coordinator = context.coordinator
        if coordinator.shown?.colorScheme != colorScheme {
            mapView.overrideUserInterfaceStyle = UIUserInterfaceStyle(colorScheme)
        }
        apply(trackingMapChanges(from: coordinator.shown, to: content), of: content, on: mapView, coordinator)
        coordinator.shown = content

        let isPaddingChanged = !isSaving && mapView.padding != padding
        if isPaddingChanged { mapView.padding = padding }
        updateCamera(
            mapView, markerCoordinates: markerCoordinates, isPaddingChanged: isPaddingChanged, coordinator: coordinator
        )

        // The request handling (once per id, the write off the main actor, a dropped result for a request that is no
        // longer current, the reset after delivery) is `MapSnapshotRequestHandler`'s, so a package test drives it.
        let path = recordedPath
        let drawnWait = coordinator.drawnWait
        coordinator.snapshotRequests.handle(
            requestID: snapshotRequestID,
            // Neither closure keeps the map alive: the screen can close during the wait.
            prepare: { [weak mapView] in
                guard mapView.map({ Self.showWholePath(path, on: $0) }) == true else { return }
                await drawnWait.wait(atMost: FinishSnapshotCamera.drawLimit)
            },
            render: { [weak mapView] in mapView.map { renderMapSnapshot($0) } },
            resetRequest: { snapshotRequestID = nil },
            deliver: onSnapshotReady
        )
    }

    /// Only what changed is touched: a line is updated in place (or removed when it is empty now) and the
    /// marker is moved, instead of clearing the map and drawing everything again.
    private func apply(
        _ changes: TrackingMapChanges,
        of content: TrackingMapContent,
        on mapView: GMSMapView,
        _ coordinator: Coordinator
    ) {
        let colors = TrackingMapColors(colorScheme: content.colorScheme)
        if changes.recolors {
            coordinator.recolor(with: colors)
        }
        if changes.redrawsPlannedRoute {
            update(&coordinator.plannedLine, to: content.plannedRoute, color: colors.plannedLine,
                   layer: TrackingMapLayer.plannedRoute, on: mapView)
        }
        if changes.redrawsTraveledSegment {
            update(&coordinator.traveledLine, to: content.traveledSegment, color: colors.travelLine,
                   layer: TrackingMapLayer.traveledSegment, on: mapView)
        }
        if let removedFrom = changes.removesRecordedLinesFrom {
            coordinator.recordedLines[removedFrom...].forEach { $0.map = nil }
            coordinator.recordedLines.removeSubrange(removedFrom...)
        }
        for index in changes.redrawsRecordedLines {
            var line: GMSPolyline? = index < coordinator.recordedLines.count ? coordinator.recordedLines[index] : nil
            update(&line, to: content.recordedLines[index].points, color: colors.travelLine,
                   layer: TrackingMapLayer.recordedLine, on: mapView)
            if let line {
                if index < coordinator.recordedLines.count {
                    coordinator.recordedLines[index] = line
                } else {
                    coordinator.recordedLines.append(line)
                }
            }
        }
        if changes.movesMarker {
            if let marker = coordinator.marker {
                marker.position = content.marker.locationCoordinate
            } else {
                let marker = GMSMarker(position: content.marker.locationCoordinate)
                marker.icon = locationDotImage(colors: colors)
                marker.groundAnchor = CGPoint(x: 0.5, y: 0.5)
                marker.zIndex = TrackingMapLayer.positionMarker
                marker.map = mapView
                coordinator.marker = marker
            }
        }
    }

    private func update(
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

    private func updateCamera(
        _ mapView: GMSMapView, markerCoordinates: Coordinates, isPaddingChanged: Bool, coordinator: Coordinator
    ) {
        let plan = cameraPlan(for: recordedPath, pathAlreadySeen: coordinator.pathAlreadySeen)
        if !recordedPath.isEmpty { coordinator.pathAlreadySeen = true }
        let location = markerCoordinates.locationCoordinate
        if plan == .fitPath {
            fitRecordedPath(on: mapView)
            coordinator.isShowingWholePath = true
            coordinator.lastCameraCoordinates = markerCoordinates
        } else if coordinator.lastCameraCoordinates != markerCoordinates {
            if UIAccessibility.isReduceMotionEnabled {
                mapView.moveCamera(GMSCameraUpdate.setTarget(location))
            } else {
                mapView.animate(toLocation: location)
            }
            coordinator.isShowingWholePath = false
            coordinator.lastCameraCoordinates = markerCoordinates
        } else if isPaddingChanged {
            // The free part of the map is another one: what was in its middle goes there again.
            if coordinator.isShowingWholePath {
                fitRecordedPath(on: mapView)
            } else {
                mapView.moveCamera(GMSCameraUpdate.setTarget(location))
            }
        }
    }

    /// A restored session: all of its path in view. The map has no size before its first layout, so the fit runs on
    /// the next main-actor turn.
    private func fitRecordedPath(on mapView: GMSMapView) {
        var bounds = GMSCoordinateBounds()
        for point in recordedPath {
            bounds = bounds.includingCoordinate(point.locationCoordinate)
        }
        Task { @MainActor [weak mapView] in
            guard let mapView else { return }
            let margin = trackingFitMargin(mapSize: mapView.bounds.size, padding: mapView.padding)
            mapView.moveCamera(GMSCameraUpdate.fit(bounds, withPadding: margin))
        }
    }

    /// Moves the camera so that all of `path` is in the free box. False when it did not move: there is no path or no
    /// size, or a Finish before this one moved it already.
    private static func showWholePath(_ path: [Coordinates], on mapView: GMSMapView) -> Bool {
        let mapSize = mapView.bounds.size
        let box = FinishSnapshotCamera.freeBox(mapSize: mapSize)
        guard !path.isEmpty, box != .zero else { return false }
        // The box is around the picture's centre; with a padding, the camera's centre is another one.
        let hadPadding = mapView.padding != .zero
        mapView.padding = .zero
        var bounds = GMSCoordinateBounds()
        for point in path {
            bounds = bounds.includingCoordinate(point.locationCoordinate)
        }
        let vertical = (mapSize.height - box.height) / 2
        let horizontal = (mapSize.width - box.width) / 2
        let insets = UIEdgeInsets(top: vertical, left: horizontal, bottom: vertical, right: horizontal)
        guard let fitted = mapView.camera(for: bounds, insets: insets) else { return false }
        let camera = GMSCameraPosition(target: fitted.target, zoom: min(fitted.zoom, FinishSnapshotCamera.maxZoom))
        guard hadPadding || camera != mapView.camera else { return false }
        mapView.camera = camera
        return true
    }

    static func dismantleUIView(_ mapView: GMSMapView, coordinator: Coordinator) {
        coordinator.snapshotRequests.cancel()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    @MainActor
    final class Coordinator: NSObject, @preconcurrency GMSMapViewDelegate {
        var lastCameraCoordinates: Coordinates?
        /// True once a non-empty recorded path was handled (`cameraPlan(for:pathAlreadySeen:)`).
        var pathAlreadySeen = false
        /// The last camera move fitted a restored path; the first move to a location ends it.
        var isShowingWholePath = false
        /// What the map shows now and the objects that draw it, so an update touches only what changed.
        var shown: TrackingMapContent?
        var plannedLine: GMSPolyline?
        var traveledLine: GMSPolyline?
        /// One line per drawn segment, in segment order.
        var recordedLines: [GMSPolyline] = []
        var marker: GMSMarker?
        let snapshotRequests = MapSnapshotRequestHandler()
        let drawnWait = MapDrawnWait()

        func mapViewSnapshotReady(_ mapView: GMSMapView) {
            drawnWait.mapWasDrawn()
        }

        func recolor(with colors: TrackingMapColors) {
            plannedLine?.strokeColor = colors.plannedLine
            traveledLine?.strokeColor = colors.travelLine
            for line in recordedLines {
                line.strokeColor = colors.travelLine
            }
            marker?.icon = locationDotImage(colors: colors)
        }
    }
}

private extension Coordinates {
    var locationCoordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}
