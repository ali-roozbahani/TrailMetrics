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
    /// The lines drawn of `recordedPath` (`domain`'s `pathLines`), above the planned route and the traveled segment.
    let recordedLines: [PathLine]
    /// `trackingMarkerLocation`.
    let marker: Coordinates?
    /// The location and what the camera makes of it. While it says `isSaving`, from the tap on Save or Finish until the
    /// save failed, the map stays as the picture needs it (`showWholePath`).
    let camera: TrackingCameraRequest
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

    func makeUIView(context: Context) -> ResizeReportingView<GMSMapView> {
        let options = GMSMapViewOptions()
        options.frame = .zero
        options.camera = GMSCameraPosition.camera(
            withLatitude: startPoint.latitude,
            longitude: startPoint.longitude,
            zoom: TrackingCameraRequest.defaultZoom
        )
        let mapView = GMSMapView(options: options)
        mapView.delegate = context.coordinator
        // `padding` is measured from the map's own edges, so it holds the safe areas.
        mapView.paddingAdjustmentBehavior = .never
        // The layout has no place for it (design/tracking/spec.md, "Layout"); the SDK has no zoom buttons on iOS.
        mapView.settings.compassButton = false
        let coordinator = context.coordinator
        return ResizeReportingView(content: mapView) { [weak coordinator] in coordinator?.mapWasResized($0) }
    }

    func updateUIView(_ container: ResizeReportingView<GMSMapView>, context: Context) {
        let mapView = container.content
        let content = TrackingMapContent(
            plannedRoutePoints: plannedRoutePoints,
            traveledSegment: traveledSegment,
            recordedLines: recordedLines,
            marker: marker,
            // The picture is flat and the same in both views.
            markerMode: camera.isSaving ? .twoD : camera.mode,
            heading: camera.heading,
            colorScheme: colorScheme
        )
        let coordinator = context.coordinator
        if coordinator.shown?.colorScheme != colorScheme {
            mapView.overrideUserInterfaceStyle = UIUserInterfaceStyle(colorScheme)
        }
        apply(trackingMapChanges(from: coordinator.shown, to: content), of: content, on: mapView, coordinator)
        coordinator.shown = content

        coordinator.onMovedByHand = onMovedByHand
        coordinator.updateCamera(of: mapView, to: camera, path: recordedPath)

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
        coordinator.markerMode = content.markerMode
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
        let isMarkerNew = coordinator.marker == nil
        if changes.movesMarker {
            if content.marker == nil { coordinator.removeMarker() }
            if let position = content.marker?.locationCoordinate, let marker = coordinator.marker {
                marker.position = position
            } else if let position = content.marker?.locationCoordinate {
                let marker = GMSMarker(position: position)
                // A tap on a marker moves the camera to it, and this one has nothing to tell.
                marker.isTappable = false
                marker.zIndex = TrackingMapLayer.positionMarker
                marker.map = mapView
                coordinator.marker = marker
            }
        }
        if isMarkerNew || changes.turnsMarker {
            coordinator.showMarkerIcon(colors: colors)
            // Flat: the arrow lies on the tilted map and points along the heading however the map is turned.
            coordinator.marker?.isFlat = content.markerMode == .threeD
            coordinator.marker?.rotation = content.markerMode == .threeD ? content.heading ?? 0 : 0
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

    static func dismantleUIView(_ container: ResizeReportingView<GMSMapView>, coordinator: Coordinator) {
        coordinator.snapshotRequests.cancel()
        coordinator.centreWatch?.cancel()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    @MainActor
    final class Coordinator: NSObject, @preconcurrency GMSMapViewDelegate {
        /// The camera's last request, `isFollowing` ahead of the view's by one update after a move by hand.
        private var request: TrackingCameraRequest?
        /// True once a non-empty recorded path was handled (`cameraPlan`).
        private var pathAlreadySeen = false
        /// The last camera move fitted a restored path; the first move to a location ends it.
        private var isShowingWholePath = false
        private var path: [Coordinates] = []
        var centreWatch: Task<Void, Never>?
        /// The zoom to follow at: only the user changes it, no camera of a whole path or of a picture does.
        private var zoom = TrackingCameraRequest.defaultZoom
        /// A camera set before the map came to rest for the first time can be lost: the SDK goes back to its first one.
        private var hasBeenAtRest = false
        private var cameraBeforePicture: GMSCameraPosition?
        private var gesture = TrackingGestureWatch()
        var onMovedByHand: () -> Void = {}
        /// What the map shows now and the objects that draw it, so an update touches only what changed.
        var shown: TrackingMapContent?
        var plannedLine: GMSPolyline?
        var traveledLine: GMSPolyline?
        /// One line per drawn segment, in segment order.
        var recordedLines: [GMSPolyline] = []
        var marker: GMSMarker?
        var markerMode = MapViewMode.twoD
        let snapshotRequests = MapSnapshotRequestHandler()
        let drawnWait = MapDrawnWait()

        func mapViewSnapshotReady(_ mapView: GMSMapView) {
            drawnWait.mapWasDrawn()
        }

        func removeMarker() {
            marker?.map = nil
            marker = nil
        }

        func recolor(with colors: TrackingMapColors) {
            plannedLine?.strokeColor = colors.plannedLine
            traveledLine?.strokeColor = colors.travelLine
            for line in recordedLines {
                line.strokeColor = colors.travelLine
            }
            showMarkerIcon(colors: colors)
        }

        func showMarkerIcon(colors: TrackingMapColors) {
            let isArrow = markerMode == .threeD
            marker?.icon = isArrow ? locationArrowImage(colors: colors) : locationDotImage(colors: colors)
            marker?.groundAnchor = isArrow ? locationArrowAnchor : CGPoint(x: 0.5, y: 0.5)
        }

        // MARK: - Camera

        func updateCamera(of mapView: GMSMapView, to new: TrackingCameraRequest, path: [Coordinates]) {
            let old = request
            let move = trackingCameraMove(
                from: old, to: new,
                plan: cameraPlan(for: path, pathAlreadySeen: pathAlreadySeen, isRecording: new.isRecording),
                isWholePathShown: isShowingWholePath,
                reduceMotion: UIAccessibility.isReduceMotionEnabled
            )
            if !path.isEmpty { pathAlreadySeen = true }
            request = new
            self.path = path
            // Nobody moves the map away under the picture.
            mapView.isUserInteractionEnabled = !new.isSaving
            // While following, a pinch zooms around the location instead of moving it away.
            mapView.settings.allowScrollGesturesDuringRotateOrZoom = !new.isFollowing
            if new.isSaving {
                gesture.end()
                if old?.isSaving != true { cameraBeforePicture = mapView.camera }
                return
            }
            // A location that comes during a gesture waits for its end; a button of the screen does not.
            let isLocationOnly = old?.isFollowing == new.isFollowing && old?.mode == new.mode
            if gesture.isActive && isLocationOnly && move != .showWholePath { return }
            perform(move, on: mapView)
        }

        func mapWasResized(_ mapView: GMSMapView) {
            if isShowingWholePath, request?.isSaving == false { fit(path, on: mapView) }
            watchCentre(of: mapView)
        }

        private func perform(_ move: TrackingCameraMove, on mapView: GMSMapView) {
            guard let request else { return }
            let target = mapView.camera.target
            if move != .none { gesture.end() }
            switch move {
            case .none, .turn, .restore: break
            case .showWholePath: isShowingWholePath = true
            case .follow: isShowingWholePath = false
            }
            setPadding(request.cameraPadding(isWholePathShown: isShowingWholePath), on: mapView, for: move)
            switch move {
            case .none: break
            case .showWholePath: fit(path, on: mapView)
            case .follow(let animated):
                let camera = request.position(target: request.location, zoom: zoom)
                mapView.show(GMSCameraPosition(camera), animated: animated)
            case .turn(let animated):
                let center = Coordinates(latitude: target.latitude, longitude: target.longitude)
                let camera = request.position(target: center, zoom: mapView.camera.zoom)
                mapView.show(GMSCameraPosition(camera), animated: animated)
            case .restore:
                if let cameraBeforePicture { mapView.camera = cameraBeforePicture }
            }
        }

        private func setPadding(_ padding: UIEdgeInsets, on mapView: GMSMapView, for move: TrackingCameraMove) {
            guard mapView.padding != padding else { return }
            if move == .follow(animated: true) || move == .turn(animated: true) {
                // `idleAt` checks the centre once the map is there.
                centreWatch?.cancel()
                UIView.animate(withDuration: 0.3) { mapView.padding = padding }
            } else {
                mapView.padding = padding
                watchCentre(of: mapView)
            }
        }

        /// When the padding and the map's size change close together, the SDK now and then keeps the old padding's
        /// centre, also for a padding that is set at the new size, and only another padding frees it. No callback
        /// tells, so the map is asked in the first second after each change where its centre is.
        private func watchCentre(of mapView: GMSMapView) {
            centreWatch?.cancel()
            centreWatch = Task { [weak self, weak mapView] in
                for _ in 0..<20 {
                    do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
                    guard let self, let mapView else { return }
                    self.correctCentre(of: mapView)
                }
            }
        }

        private func correctCentre(of mapView: GMSMapView) {
            guard hasBeenAtRest, request?.isSaving == false, !gesture.isActive else { return }
            let centre = mapView.projection.point(for: mapView.camera.target)
            if !isCentre(centre, ofMap: mapView.bounds.size, padding: mapView.padding) { mapView.applyPaddingAgain() }
        }

        /// A whole path is not shown again here: `fit` does it.
        private func showAgain(_ mapView: GMSMapView) {
            guard let request, !request.isSaving, !isShowingWholePath, !gesture.isActive else { return }
            let followed = GMSCameraPosition(request.position(target: request.location, zoom: zoom))
            mapView.showAgain(request.isFollowing ? followed : mapView.camera)
        }

        /// The map has no size before its first layout, so the fit runs on the next main-actor turn.
        private func fit(_ path: [Coordinates], on mapView: GMSMapView) {
            let bounds = GMSCoordinateBounds(path)
            let coveredBottom = request?.coveredBottom ?? 0
            Task { @MainActor [weak mapView] in
                guard let mapView else { return }
                let insets = trackingFitInsets(
                    mapSize: mapView.bounds.size, padding: mapView.padding, coveredBottom: coveredBottom
                )
                mapView.moveCamera(GMSCameraUpdate.fit(bounds, with: insets))
            }
        }

        func mapView(_ mapView: GMSMapView, willMove byHand: Bool) {
            gesture.cameraWillMove(byHand: byHand, from: TrackingCameraPosition(mapView.camera))
        }

        func mapView(_ mapView: GMSMapView, didChange position: GMSCameraPosition) {
            guard gesture.isActive else { return }
            let now = TrackingCameraPosition(position)
            stopFollowingIfMovedByHand(mapView, to: now, isAtRest: false)
            if request?.isFollowing == false || gesture.isZoomed(at: now) { zoom = position.zoom }
        }

        private func stopFollowingIfMovedByHand(
            _ mapView: GMSMapView, to now: TrackingCameraPosition, isAtRest: Bool
        ) {
            guard request?.isFollowing == true,
                  gesture.stopsFollowing(at: now, mapSize: mapView.bounds.size, isAtRest: isAtRest) else { return }
            request?.isFollowing = false
            zoom = now.zoom
            onMovedByHand()
        }

        func mapView(_ mapView: GMSMapView, idleAt position: GMSCameraPosition) {
            defer { correctCentre(of: mapView) }
            if !hasBeenAtRest {
                hasBeenAtRest = true
                showAgain(mapView)
            }
            guard gesture.isActive else { return }
            stopFollowingIfMovedByHand(mapView, to: TrackingCameraPosition(position), isAtRest: true)
            guard let request else { return }
            let move = cameraMoveAfterGesture(
                isFollowing: request.isFollowing, isZoomed: gesture.isZoomed(at: TrackingCameraPosition(position)),
                isWholePathShown: isShowingWholePath, reduceMotion: UIAccessibility.isReduceMotionEnabled
            )
            gesture.end()
            perform(move, on: mapView)
        }
    }
}
