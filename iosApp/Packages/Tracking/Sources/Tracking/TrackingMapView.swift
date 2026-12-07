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
    private static let travelColor = UIColor(Color.trailGreen)
    private static let fitPadding: CGFloat = 64

    /// A plain circular dot, matching Android's `CurrentLocationMarker` (20dp circle,
    /// trailGreen fill, 3dp white border, centered on the coordinate) — rather than
    /// GMSMarker's default pin-shaped image, which reads as a place marker, not a
    /// live position indicator.
    private static let currentLocationMarkerImage: UIImage = {
        let diameter: CGFloat = 20
        let borderWidth: CGFloat = 3
        let size = CGSize(width: diameter, height: diameter)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { context in
            let outerRect = CGRect(origin: .zero, size: size)
            UIColor.white.setFill()
            context.cgContext.fillEllipse(in: outerRect)

            let innerRect = outerRect.insetBy(dx: borderWidth, dy: borderWidth)
            UIColor(Color.trailGreen).setFill()
            context.cgContext.fillEllipse(in: innerRect)
        }
    }()

    let startPoint: Coordinates
    let plannedRoutePoints: [Coordinates]
    let traveledSegment: [Coordinates]
    /// The GPS points of the session: the camera fits or follows them.
    let recordedPath: [Coordinates]
    /// The lines drawn of `recordedPath` (`domain`'s `pathLines`), above the planned route and the traveled segment.
    let recordedLines: [PathLine]
    let currentLocation: Coordinates?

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

    func makeUIView(context: Context) -> GMSMapView {
        let options = GMSMapViewOptions()
        options.frame = .zero
        options.camera = GMSCameraPosition.camera(
            withLatitude: startPoint.latitude,
            longitude: startPoint.longitude,
            zoom: Self.defaultZoom
        )
        return GMSMapView(options: options)
    }

    func updateUIView(_ mapView: GMSMapView, context: Context) {
        let markerCoordinates = currentLocation ?? startPoint
        let content = TrackingMapContent(
            plannedRoutePoints: plannedRoutePoints,
            traveledSegment: traveledSegment,
            recordedLines: recordedLines,
            marker: markerCoordinates
        )
        let coordinator = context.coordinator
        apply(trackingMapChanges(from: coordinator.shown, to: content), of: content, on: mapView, coordinator)
        coordinator.shown = content

        updateCamera(mapView, markerCoordinates: markerCoordinates, coordinator: context.coordinator)

        if let requestID = snapshotRequestID, requestID != context.coordinator.handledSnapshotRequestID {
            context.coordinator.handledSnapshotRequestID = requestID
            // The render needs the main thread; the PNG encoding and the write run off it.
            let image = renderMapSnapshot(mapView)
            let coordinator = context.coordinator
            coordinator.snapshotTask?.cancel()
            coordinator.snapshotTask = Task {
                let path: String?
                if let directory = snapshotDirectory() {
                    // Explicit hop: the encoding and the write must not run on the main actor.
                    path = await Task.detached { writeMapSnapshot(image, to: directory) }.value
                } else {
                    path = nil
                }
                // A result for a request that was cancelled (the map view went away) or replaced
                // is dropped, and its file removed.
                guard !Task.isCancelled, coordinator.handledSnapshotRequestID == requestID else {
                    // File access: off the main actor, like the write.
                    Task.detached { discardSnapshotFile(atPath: path) }
                    return
                }
                // The binding is reset only now, so the Finish tap guard
                // (`TrackingView.finishTracking`) holds until the path is delivered.
                snapshotRequestID = nil
                onSnapshotReady(path)
            }
        }
    }

    /// Only what changed is touched: a line is updated in place (or removed when it is empty now) and the
    /// marker is moved, instead of clearing the map and drawing everything again.
    private func apply(
        _ changes: TrackingMapChanges,
        of content: TrackingMapContent,
        on mapView: GMSMapView,
        _ coordinator: Coordinator
    ) {
        if changes.redrawsPlannedRoute {
            update(&coordinator.plannedLine, to: content.plannedRoute, color: .systemGray,
                   layer: TrackingMapLayer.plannedRoute, on: mapView)
        }
        if changes.redrawsTraveledSegment {
            update(&coordinator.traveledLine, to: content.traveledSegment, color: Self.travelColor,
                   layer: TrackingMapLayer.traveledSegment, on: mapView)
        }
        if let removedFrom = changes.removesRecordedLinesFrom {
            coordinator.recordedLines[removedFrom...].forEach { $0.map = nil }
            coordinator.recordedLines.removeSubrange(removedFrom...)
        }
        for index in changes.redrawsRecordedLines {
            var line: GMSPolyline? = index < coordinator.recordedLines.count ? coordinator.recordedLines[index] : nil
            update(&line, to: content.recordedLines[index].points, color: Self.travelColor,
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
                marker.icon = Self.currentLocationMarkerImage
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

    private func updateCamera(_ mapView: GMSMapView, markerCoordinates: Coordinates, coordinator: Coordinator) {
        let plan = cameraPlan(for: recordedPath, pathAlreadySeen: coordinator.pathAlreadySeen)
        if !recordedPath.isEmpty { coordinator.pathAlreadySeen = true }
        if plan == .fitPath {
            // A restored session: all of its path in view, once. The map has no size before its first
            // layout, so the fit runs on the next main-actor turn.
            var bounds = GMSCoordinateBounds()
            for point in recordedPath {
                bounds = bounds.includingCoordinate(point.locationCoordinate)
            }
            Task { @MainActor [weak mapView] in
                mapView?.moveCamera(GMSCameraUpdate.fit(bounds, withPadding: Self.fitPadding))
            }
            coordinator.lastCameraCoordinates = markerCoordinates
        } else if coordinator.lastCameraCoordinates != markerCoordinates {
            let location = markerCoordinates.locationCoordinate
            if UIAccessibility.isReduceMotionEnabled {
                mapView.moveCamera(GMSCameraUpdate.setTarget(location))
            } else {
                mapView.animate(toLocation: location)
            }
            coordinator.lastCameraCoordinates = markerCoordinates
        }
    }

    static func dismantleUIView(_ mapView: GMSMapView, coordinator: Coordinator) {
        coordinator.snapshotTask?.cancel()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator {
        var lastCameraCoordinates: Coordinates?
        /// True once a non-empty recorded path was handled (`cameraPlan(for:pathAlreadySeen:)`).
        var pathAlreadySeen = false
        /// What the map shows now and the objects that draw it, so an update touches only what changed.
        var shown: TrackingMapContent?
        var plannedLine: GMSPolyline?
        var traveledLine: GMSPolyline?
        /// One line per drawn segment, in segment order.
        var recordedLines: [GMSPolyline] = []
        var marker: GMSMarker?
        var handledSnapshotRequestID: UUID?
        var snapshotTask: Task<Void, Never>?
    }
}

private extension Coordinates {
    var locationCoordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}
