//
//  TrackingMapCoordinatorTests.swift
//  TrackingTests
//
//  design/tracking/spec.md: the arrow and the camera together, a move by hand, and what a picture leaves behind.
//

import GoogleMaps
import SharedKit
import TestSupport
@testable import Tracking
import XCTest

@MainActor
final class TrackingMapCoordinatorTests: XCTestCase {

    private let here = TrackingFixtures.startPoint
    private let next = TrackingFixtures.movingPath[1]
    private let padding = UIEdgeInsets(top: 168, left: 0, bottom: 88, right: 0)
    private var movesByHand = 0
    /// What the compass says at its next observation.
    private var heading = 0.0
    private lazy var compass = CompassHeading { [weak self] _ in
        AsyncStream { continuation in
            continuation.yield(KotlinDouble(value: self?.heading ?? 0))
            continuation.finish()
        }
    }

    private let zoomControl = MapZoomControl()

    // MARK: - Following

    func test_theFirstLocation_isInTheMiddleAtOnce_withTheArrowOnIt() throws {
        let (coordinator, mapView) = makeMap()
        update(coordinator, mapView, request(at: next))

        assertCamera(mapView, isAt: next, zoom: 15, bearing: 0, tilt: 0)
        XCTAssertEqual(mapView.padding, padding)
        let marker = try XCTUnwrap(coordinator.arrow.marker)
        XCTAssertEqual(marker.position.latitude, next.latitude, accuracy: 1e-9)
        XCTAssertEqual(marker.rotation, 30, "Along the path")
        XCTAssertFalse(mapView.allowsScrollWhileZooming)
    }

    func test_beforeTheFirstFix_thereIsNoArrow_andItGoesWithTheSession() {
        let (coordinator, mapView) = makeMap()
        update(coordinator, mapView, request(at: here, isKnown: false), path: [])
        XCTAssertNil(coordinator.arrow.marker)

        update(coordinator, mapView, request(at: here))
        XCTAssertNotNil(coordinator.arrow.marker)
        update(coordinator, mapView, request(at: here, isKnown: false), path: [])
        XCTAssertNil(coordinator.arrow.marker)
    }

    func test_theNextFix_movesTheArrowAndTheMapTogether() async throws {
        let (coordinator, mapView) = makeMap()
        update(coordinator, mapView, request(at: here))
        update(coordinator, mapView, request(at: next))
        XCTAssertNotEqual(mapView.camera.target.latitude, next.latitude, "It glides there")

        await waitUntil { mapView.camera.target.latitude > self.here.latitude }
        let marker = try XCTUnwrap(coordinator.arrow.marker)
        XCTAssertEqual(marker.position.latitude, mapView.camera.target.latitude, accuracy: 1e-6)
        await waitUntil { abs(mapView.camera.target.latitude - self.next.latitude) < 1e-6 }
        XCTAssertEqual(marker.position.latitude, next.latitude, accuracy: 1e-6)
    }

    func test_in3D_aTurnOfThePhone_turnsTheMapWithoutANewFix() async throws {
        await turnPhone(to: 40)
        let (coordinator, mapView) = makeMap()
        update(coordinator, mapView, request(at: here, mode: .threeD))
        assertCamera(mapView, isAt: here, zoom: 17.5, bearing: 40, tilt: 60)

        await turnPhone(to: 90)

        await waitUntil { abs(mapView.camera.bearing - 90) < 0.1 }
        let marker = try XCTUnwrap(coordinator.arrow.marker)
        XCTAssertEqual(marker.rotation, 0, "It stays upright on the screen")
        XCTAssertFalse(marker.isFlat)
    }

    func test_in2D_aTurnOfThePhone_changesNothing() async {
        let (coordinator, mapView) = makeMap()
        update(coordinator, mapView, request(at: here))

        await turnPhone(to: 90)

        XCTAssertEqual(mapView.camera.bearing, 0)
        XCTAssertEqual(coordinator.arrow.marker?.rotation, 30)
    }

    // MARK: - By hand

    func test_aPan_stopsTheFollowing_andTheNextFixMovesOnlyTheArrow() async {
        let (coordinator, mapView) = makeMap()
        update(coordinator, mapView, request(at: here))
        let away = Coordinates(latitude: 52.40, longitude: 4.95)
        moveByHand(coordinator, mapView, to: camera(at: away, zoom: 15))
        XCTAssertEqual(movesByHand, 1)

        update(coordinator, mapView, request(at: next, isFollowing: false))

        await waitUntil { abs((coordinator.arrow.marker?.position.latitude ?? 0) - self.next.latitude) < 1e-6 }
        assertCamera(mapView, isAt: away, zoom: 15, bearing: 0, tilt: 0)
        XCTAssertTrue(mapView.allowsScrollWhileZooming)

        // Re-center.
        update(coordinator, mapView, request(at: next))
        await waitUntil { abs(mapView.camera.target.latitude - self.next.latitude) < 1e-6 }
    }

    func test_aPinch_keepsTheFollowing_atItsZoom_andOnlyInItsView() async {
        let (coordinator, mapView) = makeMap()
        update(coordinator, mapView, request(at: here))
        moveByHand(coordinator, mapView, to: camera(at: here, zoom: 13))
        XCTAssertEqual(movesByHand, 0)

        update(coordinator, mapView, request(at: next))
        await waitUntil { abs(mapView.camera.target.latitude - self.next.latitude) < 1e-6 }
        XCTAssertEqual(mapView.camera.zoom, 13, accuracy: 0.01)

        update(coordinator, mapView, request(at: next, mode: .threeD))
        await waitUntil { abs(mapView.camera.zoom - 17.5) < 0.01 }
    }

    func test_theOtherView_ofAMapMovedAway_staysAtItsPlace() async {
        let (coordinator, mapView) = makeMap()
        update(coordinator, mapView, request(at: here))
        let away = Coordinates(latitude: 52.40, longitude: 4.95)
        moveByHand(coordinator, mapView, to: camera(at: away, zoom: 15))

        update(coordinator, mapView, request(at: here, isFollowing: false))
        update(coordinator, mapView, request(at: here, mode: .threeD, isFollowing: false))

        await waitUntil { abs(mapView.camera.viewingAngle - 60) < 0.1 }
        XCTAssertEqual(mapView.camera.target.latitude, away.latitude, accuracy: 1e-4)
    }

    func test_aFingerOnTheMap_holdsTheFollowing_untilItIsLifted() async {
        let (coordinator, mapView) = makeMap()
        update(coordinator, mapView, request(at: here))
        update(coordinator, mapView, request(at: next))
        await waitUntil { mapView.camera.target.latitude > self.here.latitude }

        // On its way to the fix the map stops under the finger, and a new fix does not move it.
        let touch = coordinator.touch
        touch.touchesBegan([], with: UIEvent())
        let held = mapView.camera.target.latitude
        XCTAssertLessThan(held, next.latitude)
        update(coordinator, mapView, request(at: TrackingFixtures.movingPath[2]))
        do { try await Task.sleep(for: .milliseconds(200)) } catch { XCTFail("Cancelled") }
        XCTAssertEqual(mapView.camera.target.latitude, held)

        touch.reset()
        XCTAssertFalse(touch.isTouched)
        await waitUntil { abs(mapView.camera.target.latitude - TrackingFixtures.movingPath[2].latitude) < 1e-6 }
        XCTAssertEqual(movesByHand, 0)
    }

    // MARK: - The zoom buttons

    func test_aZoomButton_zoomsByALevel_smoothly_andTheLocationStaysInTheMiddle() async {
        let (coordinator, mapView) = makeMap()
        update(coordinator, mapView, request(at: next))

        zoomControl.zoom(by: 1)
        XCTAssertLessThan(mapView.camera.zoom, 16, "It glides there")
        await waitUntil { mapView.camera.zoom == 16 }
        assertCamera(mapView, isAt: next, zoom: 16, bearing: 0, tilt: 0)

        zoomControl.zoom(by: -1)
        zoomControl.zoom(by: -1)
        await waitUntil { mapView.camera.zoom == 14 }
        XCTAssertEqual(movesByHand, 0)
        update(coordinator, mapView, request(at: here))
        await waitUntil { abs(mapView.camera.target.latitude - self.here.latitude) < 1e-6 }
        XCTAssertEqual(mapView.camera.zoom, 14, "Followed on at the new zoom")
    }

    func test_theZoomOfAButton_isKeptForItsView() async {
        let (coordinator, mapView) = makeMap()
        update(coordinator, mapView, request(at: here))
        zoomControl.zoom(by: -1)

        update(coordinator, mapView, request(at: here, mode: .threeD))
        await waitUntil { mapView.camera.zoom == 17.5 }
        update(coordinator, mapView, request(at: here))
        await waitUntil { mapView.camera.zoom == 14 }
    }

    func test_onAMapMovedByHand_aZoomButtonZoomsAboutTheMiddle_andFollowsNothing() async {
        let (coordinator, mapView) = makeMap()
        update(coordinator, mapView, request(at: here))
        let away = Coordinates(latitude: 52.40, longitude: 4.95)
        moveByHand(coordinator, mapView, to: camera(at: away, zoom: 15))
        update(coordinator, mapView, request(at: here, isFollowing: false))

        zoomControl.zoom(by: 1)

        await waitUntil { mapView.camera.zoom == 16 }
        assertCamera(mapView, isAt: away, zoom: 16, bearing: 0, tilt: 0)
        XCTAssertEqual(mapView.padding, padding)
        // Re-center has the new zoom.
        update(coordinator, mapView, request(at: here))
        await waitUntil { abs(mapView.camera.target.latitude - self.here.latitude) < 1e-6 }
        XCTAssertEqual(mapView.camera.zoom, 16, accuracy: 0.001)
    }

    func test_aZoomButton_onAWholePath_followsTheLocationFromTheZoomShown() async {
        let (coordinator, mapView) = makeMap()
        let path = [here, Coordinates(latitude: 52.40, longitude: 4.95)]
        update(coordinator, mapView, request(at: path[1], isRecording: false), path: path)
        mapView.camera = camera(at: here, zoom: 12)

        zoomControl.zoom(by: 1)

        await waitUntil { mapView.camera.zoom == 13 && abs(mapView.camera.target.longitude - 4.95) < 1e-7 }
        assertCamera(mapView, isAt: path[1], zoom: 13, bearing: 0, tilt: 0)
    }

    func test_theZoomButtons_endWhereTheMapDoes_andWaitForAPicture() async {
        let (coordinator, mapView) = makeMap()
        update(coordinator, mapView, request(at: here))
        for _ in 0..<9 { zoomControl.zoom(by: 1) }
        await waitUntil { mapView.camera.zoom == mapView.maxZoom }
        zoomControl.zoom(by: -1)
        await waitUntil { mapView.camera.zoom == mapView.maxZoom - 1 }

        update(coordinator, mapView, request(at: here, isSaving: true))
        zoomControl.zoom(by: -1)
        do { try await Task.sleep(for: .milliseconds(200)) } catch { XCTFail("Cancelled") }
        XCTAssertEqual(mapView.camera.zoom, mapView.maxZoom - 1)
    }

    /// The width of the arrow's image and of the one line on the map.
    private func shownWidths(_ coordinator: TrackingMapView.Coordinator) throws -> [CGFloat] {
        [
            try XCTUnwrap(coordinator.arrow.marker?.icon).size.width,
            try XCTUnwrap(coordinator.lines.planned).strokeWidth
        ]
    }

    private func drawLine(_ coordinator: TrackingMapView.Coordinator) {
        let content = TrackingMapContent(
            plannedRoutePoints: TrackingFixtures.plannedRoutePoints, traveledSegment: [], recordedLines: [],
            colorScheme: .light
        )
        coordinator.lines.apply(
            trackingMapChanges(from: nil, to: content), of: content,
            colors: TrackingMapColors(colorScheme: .light), on: nil
        )
    }

    func test_theArrowAndTheLines_haveTheSizeOfTheZoom_andOfNoZoomInThePicture() async throws {
        let (coordinator, mapView) = makeMap()
        drawLine(coordinator)
        update(coordinator, mapView, request(at: here))
        XCTAssertEqual(try shownWidths(coordinator), [26, 8])
        zoomControl.zoom(by: 1)
        await waitUntil { mapView.camera.zoom == 16 }
        XCTAssertEqual(try shownWidths(coordinator)[1], 9.6, accuracy: 0.001)
        XCTAssertEqual(try shownWidths(coordinator)[0], 32)

        update(coordinator, mapView, request(at: here, mode: .threeD, isSaving: true))
        XCTAssertEqual(try shownWidths(coordinator), [26, 8])
    }

    func test_theLines_followAPinch_alsoWhileThereIsNoLocation() throws {
        let (coordinator, mapView) = makeMap()
        drawLine(coordinator)
        update(coordinator, mapView, request(at: here, isKnown: false), path: [])

        coordinator.willMove(mapView, byHand: true)
        mapView.camera = camera(at: here, zoom: 13)
        coordinator.didChange(mapView, to: mapView.camera)

        XCTAssertEqual(try XCTUnwrap(coordinator.lines.planned).strokeWidth, 4.8, accuracy: 0.001)
    }

    // MARK: - A whole path and the picture

    func test_aRestoredPath_isShownWhole_andResumeFollowsTheLocation() async {
        let (coordinator, mapView) = makeMap()
        let path = [here, Coordinates(latitude: 52.40, longitude: 4.95)]
        update(coordinator, mapView, request(at: path[1], mode: .threeD, isRecording: false), path: path)

        await waitUntil { mapView.fits.count == 1 }
        XCTAssertEqual(mapView.fits.first, GMSCoordinateBounds(path))
        XCTAssertEqual(mapView.padding, padding, "Flat, in 3D too")
        XCTAssertEqual(mapView.camera.viewingAngle, 0)
        coordinator.mapWasResized(mapView)
        await waitUntil { mapView.fits.count == 2 }

        update(coordinator, mapView, request(at: path[1], mode: .threeD), path: path)
        await waitUntil { abs(mapView.camera.viewingAngle - 60) < 0.1 && abs(mapView.camera.zoom - 17.5) < 0.01 }
    }

    func test_aFailedSave_bringsBackTheViewFromBeforeThePicture() {
        let (coordinator, mapView) = makeMap()
        let before = camera(at: next, zoom: 16)
        update(coordinator, mapView, request(at: here))
        moveByHand(coordinator, mapView, to: camera(at: Coordinates(latitude: 52.40, longitude: 4.95), zoom: 16))
        mapView.camera = before
        update(coordinator, mapView, request(at: here, isFollowing: false, isSaving: true))
        XCTAssertFalse(mapView.isUserInteractionEnabled)

        // What `showWholePath` does for the picture.
        mapView.padding = .zero
        mapView.camera = camera(at: here, zoom: 12)
        update(coordinator, mapView, request(at: here, isFollowing: false))

        XCTAssertEqual(mapView.camera, before)
        XCTAssertEqual(mapView.padding, padding)
        XCTAssertTrue(mapView.isUserInteractionEnabled)
    }

    // MARK: - What the SDK loses

    func test_whenTheMapComesToRestForTheFirstTime_itGetsItsCameraAgain_once() {
        let (coordinator, mapView) = makeMap()
        update(coordinator, mapView, request(at: next))
        // The SDK went back to its first camera.
        mapView.camera = camera(at: here, zoom: 15)

        coordinator.cameToRest(mapView, at: mapView.camera)
        assertCamera(mapView, isAt: next, zoom: 15, bearing: 0, tilt: 0)
        coordinator.cameToRest(mapView, at: mapView.camera)
        XCTAssertEqual(mapView.shownAgain.count, 1)
    }

    func test_aCentreThatHangsAfterAResize_isFreed() async {
        let (coordinator, mapView) = makeMap()
        update(coordinator, mapView, request(at: here))
        coordinator.cameToRest(mapView, at: mapView.camera)
        XCTAssertEqual(mapView.paddingsAppliedAgain, 0)

        mapView.hangsCentre = true
        coordinator.mapWasResized(mapView)

        await waitUntil { mapView.paddingsAppliedAgain == 1 }
    }

    // MARK: - Helpers

    private func makeMap() -> (TrackingMapView.Coordinator, FakeTrackingMap) {
        let mapView = FakeTrackingMap(camera: camera(at: here, zoom: 15))
        let coordinator = TrackingMapView.Coordinator(startPoint: here, compass: compass, zoomControl: zoomControl)
        coordinator.mapView = mapView
        coordinator.onMovedByHand = { [weak self] in self?.movesByHand += 1 }
        addTeardownBlock { @MainActor in
            coordinator.stop()
            // The coordinator knows its map weakly.
            withExtendedLifetime(mapView) {}
        }
        return (coordinator, mapView)
    }

    private func request(
        at location: Coordinates, isKnown: Bool = true, mode: MapViewMode = .twoD, isFollowing: Bool = true,
        isSaving: Bool = false, isRecording: Bool = true
    ) -> TrackingCameraRequest {
        TrackingCameraRequest(
            mode: mode, isModeRead: true,
            location: DrawnLocation(coordinates: location, isKnown: isKnown, pathDirection: 30, travelDirection: 30),
            isFollowing: isFollowing, isSaving: isSaving, isRecording: isRecording,
            padding: padding, mapHeight: 874, coveredBottom: 88
        )
    }

    /// One update of the screen, as `updateUIView` makes it.
    private func update(
        _ coordinator: TrackingMapView.Coordinator, _ mapView: FakeTrackingMap, _ request: TrackingCameraRequest,
        path: [Coordinates]? = nil
    ) {
        coordinator.updateCamera(of: mapView, to: request, path: path ?? [request.location.coordinates])
        coordinator.showArrow(on: mapView)
    }

    /// A gesture as the SDK tells it.
    private func moveByHand(
        _ coordinator: TrackingMapView.Coordinator, _ mapView: FakeTrackingMap, to camera: GMSCameraPosition
    ) {
        coordinator.willMove(mapView, byHand: true)
        mapView.camera = camera
        coordinator.didChange(mapView, to: camera)
        coordinator.cameToRest(mapView, at: camera)
    }

    private func turnPhone(to degrees: Double) async {
        heading = degrees
        await compass.observe(near: here)
    }

    private func camera(at target: Coordinates, zoom: Float) -> GMSCameraPosition {
        GMSCameraPosition(TrackingCameraPosition(target: target, zoom: zoom, bearing: 0, viewingAngle: 0))
    }

    private func assertCamera(
        _ mapView: FakeTrackingMap, isAt target: Coordinates, zoom: Float, bearing: Double, tilt: Double,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let camera = mapView.camera
        XCTAssertEqual(camera.target.latitude, target.latitude, accuracy: 1e-6, file: file, line: line)
        XCTAssertEqual(camera.target.longitude, target.longitude, accuracy: 1e-6, file: file, line: line)
        XCTAssertEqual(camera.zoom, zoom, accuracy: 0.01, file: file, line: line)
        XCTAssertEqual(camera.bearing, bearing, accuracy: 0.01, file: file, line: line)
        XCTAssertEqual(camera.viewingAngle, tilt, accuracy: 0.01, file: file, line: line)
    }
}
