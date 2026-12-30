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
    let startPoint: Coordinates
    let plannedRoutePoints: [Coordinates]
    let traveledSegment: [Coordinates]
    /// The GPS points of the session: the camera fits or follows them.
    let recordedPath: [Coordinates]
    /// The lines drawn of `recordedPath` (`domain`'s `DrawnPath`), above the planned route and the traveled segment.
    let recordedLines: [PathLine]
    /// The location and what the camera makes of it. While it says `isSaving`, from the tap on Save or Finish until the
    /// save failed, the map stays as the picture needs it (`showWholePath`).
    let camera: TrackingCameraRequest
    /// Turns the 3D view between two updates of this one.
    let compass: CompassHeading
    let zoomControl: MapZoomControl
    let onMovedByHand: () -> Void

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
            zoom: TrackingZoom()[.twoD]
        )
        let mapView = GMSMapView(options: options)
        // `padding` is measured from the map's own edges, so it holds the safe areas.
        mapView.paddingAdjustmentBehavior = .never
        // The layout has no place for it (design/tracking/spec.md, "Layout"). The zoom buttons are the screen's: the
        // SDK has none on iOS.
        mapView.settings.compassButton = false
        // The SDK's default, which 3D depends on. Not switched with the view: a change loads all tiles again.
        mapView.isBuildingsEnabled = true
        let coordinator = context.coordinator
        coordinator.attach(to: mapView)
        _ = ResizeReporter(in: mapView) { [weak coordinator, weak mapView] in
            if let mapView { coordinator?.mapWasResized(mapView) }
        }
        return mapView
    }

    func updateUIView(_ mapView: GMSMapView, context: Context) {
        let content = TrackingMapContent(
            plannedRoutePoints: plannedRoutePoints,
            traveledSegment: traveledSegment,
            recordedLines: recordedLines,
            colorScheme: colorScheme
        )
        let coordinator = context.coordinator
        if coordinator.shown?.colorScheme != colorScheme {
            mapView.overrideUserInterfaceStyle = UIUserInterfaceStyle(colorScheme)
        }
        let colors = TrackingMapColors(colorScheme: colorScheme)
        coordinator.lines.apply(
            trackingMapChanges(from: coordinator.shown, to: content), of: content, colors: colors, on: mapView
        )
        coordinator.shown = content
        coordinator.arrow.colors = colors

        coordinator.onMovedByHand = onMovedByHand
        coordinator.updateCamera(of: mapView, to: camera, path: recordedPath)
        coordinator.showArrow(on: mapView)

        // The request handling (once per id, the write off the main actor, a dropped result for a request that is no
        // longer current, the reset after delivery) is `MapSnapshotRequestHandler`'s, so a package test drives it.
        let path = recordedPath
        let drawnWait = coordinator.drawnWait
        coordinator.snapshotRequests.handle(
            requestID: snapshotRequestID,
            // Neither closure keeps the map alive: the screen can close during the wait.
            prepare: { [weak mapView, weak coordinator] in
                guard let map = mapView, Self.showWholePath(path, on: map) else { return }
                // At the size of the picture's zoom, before the map is drawn for it.
                coordinator?.showArrow(on: map)
                await drawnWait.wait(atMost: FinishSnapshotCamera.drawLimit)
            },
            render: { [weak mapView] in mapView.map { renderMapSnapshot($0) } },
            resetRequest: { snapshotRequestID = nil },
            deliver: onSnapshotReady
        )
    }

    static func dismantleUIView(_ mapView: GMSMapView, coordinator: Coordinator) {
        coordinator.stop()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(startPoint: startPoint, compass: compass, zoomControl: zoomControl)
    }
}
