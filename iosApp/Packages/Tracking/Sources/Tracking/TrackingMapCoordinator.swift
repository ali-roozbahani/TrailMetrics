//
//  TrackingMapCoordinator.swift
//  Tracking
//

import GoogleMaps
import SharedKit
import UIKit

extension TrackingMapView {
    /// Moves the map's camera and its arrow, and tells the app's moves from those by hand.
    @MainActor
    final class Coordinator: NSObject, @preconcurrency GMSMapViewDelegate {
        /// The camera's last request, `isFollowing` ahead of the view's by one update after a move by hand.
        private var request: TrackingCameraRequest?
        /// True once a non-empty recorded path was handled (`cameraPlan`).
        private var pathAlreadySeen = false
        /// The last camera move fitted a restored path; the first move to a location ends it.
        private var isShowingWholePath = false
        private var path: [Coordinates] = []
        private var centreWatch: Task<Void, Never>?
        private var zoom = TrackingZoom()
        /// The padding of the last move. A gesture can end the way to it, and then the map keeps what it has.
        private var askedPadding = UIEdgeInsets.zero
        /// A camera set before the map came to rest for the first time can be lost: the SDK goes back to its first one.
        private var hasBeenAtRest = false
        private var cameraBeforePicture: GMSCameraPosition?
        private var gesture = TrackingGestureWatch()
        let touch = MapTouchWatch()
        var onMovedByHand: () -> Void = {}
        /// The lines the map shows now, so an update touches only what changed.
        var shown: TrackingMapContent?
        let lines = TrackingMapLines()
        let arrow = LocationMarker()
        private let compass: CompassHeading
        /// Weak: the representable's hosting is the map's only owner.
        weak var mapView: (any TrackingMap)?
        private lazy var following = TrackingFollowing(from: startPoint) { [weak self] glide, movesCamera in
            self?.show(glide, movesCamera: movesCamera)
        }
        private let startPoint: Coordinates
        let snapshotRequests = MapSnapshotRequestHandler()
        let drawnWait = MapDrawnWait()

        init(startPoint: Coordinates, compass: CompassHeading, zoomControl: MapZoomControl) {
            self.startPoint = startPoint
            self.compass = compass
            super.init()
            zoomControl.onZoom = { [weak self] in self?.zoom(by: $0) }
            compass.onChange = { [weak self] in self?.compassTurned() }
            touch.onTouch = { [weak self] in self?.mapWasTouched() }
            touch.onSettled = { [weak self] in self?.touchSettled() }
        }

        func attach(to mapView: GMSMapView) {
            self.mapView = mapView
            mapView.delegate = self
            mapView.addGestureRecognizer(touch)
        }

        func stop() {
            snapshotRequests.cancel()
            centreWatch?.cancel()
            touch.cancel()
            following.stop()
        }

        func mapViewSnapshotReady(_ mapView: GMSMapView) {
            drawnWait.mapWasDrawn()
        }

        func mapView(_ mapView: GMSMapView, willMove gesture: Bool) { willMove(mapView, byHand: gesture) }

        func mapView(_ mapView: GMSMapView, didChange position: GMSCameraPosition) { didChange(mapView, to: position) }

        func mapView(_ mapView: GMSMapView, idleAt position: GMSCameraPosition) { cameToRest(mapView, at: position) }

        /// One step of the arrow and, with it, of the camera.
        private func show(_ glide: TrackingGlide, movesCamera: Bool) {
            guard let mapView else { return }
            // The SDK would animate each step of the marker on its own, behind the camera's.
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }
            if movesCamera, let camera = glide.camera {
                if mapView.padding != camera.padding { mapView.padding = camera.padding }
                mapView.camera = GMSCameraPosition(camera.position)
            }
            showArrow(on: mapView)
        }

        /// The arrow, and the width of the lines, which has the arrow's size factor.
        func showArrow(on mapView: any TrackingMap) {
            guard let request else { return }
            let glide = following.glide
            // On its way the camera is where the glide has it; the map can be a step behind.
            let steered = following.isCameraDue ? glide.camera?.position : nil
            let camera = steered ?? TrackingCameraPosition(mapView.camera)
            // The picture's lines are as wide as on every other map, whatever its zoom, and its arrow goes with them.
            let factor = request.isSaving ? .one : glide.sizeFactor(atZoom: camera.zoom)
            lines.factor = factor
            arrow.factor = factor
            guard request.location.isKnown else { return arrow.hide() }
            arrow.show(
                at: glide.location.coordinates, direction: glide.direction.value, mode: request.arrowMode,
                bearing: camera.bearing, on: mapView.markerMap
            )
        }

        private var isAnimated: Bool { !UIAccessibility.isReduceMotionEnabled }

        private func compassTurned() {
            // While a finger is on the followed map, the arrow keeps its place on it.
            guard let request, !(isHeldByHand && request.isFollowing) else { return }
            following.turn(
                for: request, compass: compass.degrees,
                turnsMap: request.isFollowing && !isShowingWholePath, isAnimated: isAnimated
            )
        }

        /// False when the way to the location is longer than the map shows: the arrow is there at once.
        @discardableResult
        private func moveArrow(on mapView: any TrackingMap) -> Bool {
            guard let request else { return false }
            let end = request.location.coordinates
            let way = mapPoints(from: following.glide.location.coordinates, to: end, zoom: mapView.camera.zoom)
            let isNear = way <= max(mapView.bounds.width, mapView.bounds.height)
            let direction = request.arrowDirection(compass: compass.degrees)
            // The first arrow appears where it belongs, and the picture shows it there.
            let glides = isAnimated && isNear && arrow.marker != nil && !request.isSaving
            following.update { $0.moveLocation(to: end, direction: direction, isAnimated: glides) }
            return isNear
        }

        // MARK: - Camera

        func updateCamera(of mapView: any TrackingMap, to new: TrackingCameraRequest, path: [Coordinates]) {
            let old = request
            let move = trackingCameraMove(
                from: old, to: new,
                plan: cameraPlan(for: path, pathAlreadySeen: pathAlreadySeen, isRecording: new.isRecording),
                isWholePathShown: isShowingWholePath,
                reduceMotion: !isAnimated
            )
            if !path.isEmpty { pathAlreadySeen = true }
            request = new
            self.path = path
            // Nobody moves the map away under the picture.
            mapView.isUserInteractionEnabled = !new.isSaving
            // While following, a pinch zooms around the location instead of moving it away.
            mapView.allowsScrollWhileZooming = !new.isFollowing
            if new.isSaving {
                gesture.end()
                if old?.isSaving != true { cameraBeforePicture = mapView.camera }
                following.update { $0.releaseCamera() }
                moveArrow(on: mapView)
                return
            }
            // A location that comes during a gesture waits for its end; a button of the screen does not.
            let isLocationOnly = old?.isFollowing == new.isFollowing && old?.mode == new.mode
            if isHeldByHand && isLocationOnly && move != .showWholePath {
                if !new.isFollowing { moveArrow(on: mapView) }
                return
            }
            perform(move, on: mapView)
        }

        func mapWasResized(_ mapView: any TrackingMap) {
            if isShowingWholePath, request?.isSaving == false { fit(path, on: mapView) }
            watchCentre(of: mapView)
        }

        private func perform(_ move: TrackingCameraMove, on mapView: any TrackingMap) {
            guard let request else { return }
            if move != .none { gesture.end() }
            switch move {
            case .none, .turn, .restore: break
            case .showWholePath: isShowingWholePath = true
            case .follow: isShowingWholePath = false
            }
            let isNear = moveArrow(on: mapView)
            following.update {
                $0.moveOpeningZoom(to: TrackingZoom()[request.mode], isAnimated: move.isViewAnimated(isNear: isNear))
            }
            let padding = request.cameraPadding(isWholePathShown: isShowingWholePath)
            defer { askedPadding = padding }
            switch move {
            case .none:
                if padding != askedPadding { setPadding(padding, on: mapView) }
            case .showWholePath:
                setPadding(padding, on: mapView)
                fit(path, on: mapView)
            case .follow(let animated):
                let camera = request.position(
                    target: request.location.coordinates, zoom: zoom, compass: compass.degrees
                )
                steer(mapView, to: camera, padding: padding, isAnimated: animated && isNear, isWithLocation: true)
            case .turn(let animated):
                let center = TrackingCameraPosition(mapView.camera).target
                let camera = request.position(target: center, zoom: zoom, compass: compass.degrees)
                steer(mapView, to: camera, padding: padding, isAnimated: animated, isWithLocation: false)
            case .restore:
                setPadding(padding, on: mapView)
                if let cameraBeforePicture { mapView.camera = cameraBeforePicture }
            }
        }

        /// From the zoom the map has, or is on its way to. As after a pinch, a followed location is followed on, also
        /// from a whole path, and a map moved by hand stays where it is.
        private func zoom(by levels: Float) {
            guard let mapView, let request, !request.isSaving else { return }
            var camera = following.glide.camera?.end ?? TrackingCameraPosition(mapView.camera)
            camera.zoom = min(max(camera.zoom + levels, mapView.minZoom), mapView.maxZoom)
            zoom[request.mode] = camera.zoom
            guard !request.isFollowing else { return perform(.follow(animated: isAnimated), on: mapView) }
            gesture.end()
            steer(mapView, to: camera, padding: askedPadding, isAnimated: isAnimated, isWithLocation: false)
        }

        private func steer(
            _ mapView: any TrackingMap, to camera: TrackingCameraPosition, padding: UIEdgeInsets,
            isAnimated: Bool, isWithLocation: Bool
        ) {
            if isAnimated {
                let (now, nowPadding) = (TrackingCameraPosition(mapView.camera), mapView.padding)
                following.update(movesCamera: true) {
                    $0.moveCamera(to: camera, padding: padding, from: now, nowPadding: nowPadding)
                }
            } else {
                let (turns, changesPadding) = (request?.mode == .threeD, mapView.padding != padding)
                following.update(movesCamera: true) {
                    $0.setCamera(to: camera, padding: padding, isWithLocation: isWithLocation, turns: turns)
                }
                // `cameToRest` checks the centre after an animated move.
                if changesPadding { watchCentre(of: mapView) }
            }
        }

        /// Ends the app's own move of the camera: the map stays where it is, under `padding`.
        private func setPadding(_ padding: UIEdgeInsets, on mapView: any TrackingMap) {
            following.update { $0.releaseCamera() }
            guard mapView.padding != padding else { return }
            mapView.padding = padding
            watchCentre(of: mapView)
        }

        /// When the padding and the map's size change close together, the SDK now and then keeps the old padding's
        /// centre, also for a padding that is set at the new size, and only another padding frees it. No callback
        /// tells, so the map is asked in the first second after each change where its centre is.
        private func watchCentre(of mapView: any TrackingMap) {
            centreWatch?.cancel()
            centreWatch = Task { [weak self, weak mapView] in
                for _ in 0..<20 {
                    do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
                    guard let self, let mapView else { return }
                    self.correctCentre(of: mapView)
                }
            }
        }

        private func correctCentre(of mapView: any TrackingMap) {
            guard hasBeenAtRest, request?.isSaving == false, !isHeldByHand,
                  following.glide.camera?.isPaddingAtRest != false else { return }
            let centre = mapView.shownCentre
            if !isCentre(centre, ofMap: mapView.bounds.size, padding: mapView.padding) { mapView.applyPaddingAgain() }
        }

        /// A whole path is not shown again here: `fit` does it.
        private func showAgain(_ mapView: any TrackingMap) {
            guard let request, !request.isSaving, !isShowingWholePath, !isHeldByHand, !following.isCameraDue else {
                return
            }
            let followed = request.isFollowing ? following.glide.camera?.position : nil
            mapView.showAgain(followed.map { GMSCameraPosition($0) } ?? mapView.camera)
        }

        /// The map has no size before its first layout, so the fit runs on the next main-actor turn.
        private func fit(_ path: [Coordinates], on mapView: any TrackingMap) {
            let bounds = GMSCoordinateBounds(path)
            let coveredBottom = request?.coveredBottom ?? 0
            Task { @MainActor [weak mapView] in
                mapView?.fit(bounds, coveredBottom: coveredBottom)
            }
        }

        // MARK: - By hand

        private var isHeldByHand: Bool { gesture.isActive || touch.isTouched }

        private func mapWasTouched() {
            guard let request, request.isFollowing, !request.isSaving else { return }
            following.update { $0.hold() }
        }

        /// A touch that moved nothing: the map follows on. After a gesture `cameToRest` sees to it.
        private func touchSettled() {
            guard let mapView, let request, request.isFollowing, !request.isSaving,
                  !isHeldByHand, !isShowingWholePath else { return }
            perform(.follow(animated: isAnimated), on: mapView)
        }

        func willMove(_ mapView: any TrackingMap, byHand: Bool) {
            guard byHand, !gesture.isActive else { return }
            gesture.cameraWillMove(byHand: true, from: TrackingCameraPosition(mapView.camera))
            let isFollowing = request?.isFollowing == true
            following.update { isFollowing ? $0.hold() : $0.releaseCamera() }
        }

        func didChange(_ mapView: any TrackingMap, to position: GMSCameraPosition) {
            // The arrow keeps its direction on a map that turns under it.
            if !following.isCameraDue { showArrow(on: mapView) }
            guard gesture.isActive, let mode = request?.mode else { return }
            let now = TrackingCameraPosition(position)
            stopFollowingIfMovedByHand(mapView, to: now, isAtRest: false)
            // Re-center keeps the zoom of a whole path that was moved; 3D has its own, as that path is shown flat.
            let keepsWholePathZoom = isShowingWholePath && mode == .twoD
            if gesture.isZoomed(at: now) || keepsWholePathZoom { zoom[mode] = position.zoom }
        }

        private func stopFollowingIfMovedByHand(
            _ mapView: any TrackingMap, to now: TrackingCameraPosition, isAtRest: Bool
        ) {
            guard request?.isFollowing == true,
                  gesture.stopsFollowing(at: now, mapSize: mapView.bounds.size, isAtRest: isAtRest) else { return }
            request?.isFollowing = false
            moveArrow(on: mapView)
            onMovedByHand()
        }

        func cameToRest(_ mapView: any TrackingMap, at position: GMSCameraPosition) {
            defer { if !following.isCameraDue { correctCentre(of: mapView) } }
            if !hasBeenAtRest {
                hasBeenAtRest = true
                showAgain(mapView)
            }
            guard gesture.isActive else { return }
            stopFollowingIfMovedByHand(mapView, to: TrackingCameraPosition(position), isAtRest: true)
            guard let request else { return }
            let move = cameraMoveAfterGesture(
                isFollowing: request.isFollowing, isZoomed: gesture.isZoomed(at: TrackingCameraPosition(position)),
                isWholePathShown: isShowingWholePath, reduceMotion: !isAnimated
            )
            gesture.end()
            // With a finger still on the map, the way back waits for `touchSettled`.
            if !touch.isTouched || !request.isFollowing { perform(move, on: mapView) }
        }
    }
}
