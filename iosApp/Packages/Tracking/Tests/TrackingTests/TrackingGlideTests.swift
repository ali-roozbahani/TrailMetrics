//
//  TrackingGlideTests.swift
//  TrackingTests
//
//  design/tracking/spec.md, "Turns of the arrow and the map are smooth": the glide of the arrow and the camera, driven
//  with given frame times.
//

import SharedKit
import TestSupport
@testable import Tracking
import UIKit
import XCTest

final class TrackingGlideTests: XCTestCase {

    private let here = TrackingFixtures.startPoint
    private let next = Coordinates(latitude: 52.3701, longitude: 4.8902)
    private let frame = 1.0 / 60
    private let padding = UIEdgeInsets(top: 400, left: 0, bottom: 88, right: 0)

    private func camera(
        _ target: Coordinates, bearing: Double = 0, zoom: Float = 17.5, tilt: Double = 60
    ) -> TrackingCameraPosition {
        TrackingCameraPosition(target: target, zoom: zoom, bearing: bearing, viewingAngle: tilt)
    }

    /// A glide at rest `here`, whose camera follows it in 3D.
    private func following(direction: Double = 0) -> TrackingGlide {
        var glide = TrackingGlide(location: here)
        glide.moveLocation(to: here, direction: direction, isAnimated: false)
        glide.setCamera(to: camera(here, bearing: direction), padding: padding, isWithLocation: true, turns: true)
        return glide
    }

    private func bearing(of glide: TrackingGlide) -> Double { glide.camera?.position.bearing ?? .nan }

    // MARK: - The size factor

    func test_onTheWayToTheOtherView_theSizeStays_andAHeldGlideIsAtTheViewsOwn() {
        var glide = following()
        XCTAssertEqual(glide.sizeFactor(atZoom: 12), .one, "No view yet")
        glide.moveOpeningZoom(to: 17.5, isAnimated: true)
        XCTAssertTrue(glide.isAtRest, "The first view is there at once")

        glide.moveOpeningZoom(to: 15, isAnimated: true)
        glide.moveCamera(to: camera(here, zoom: 15, tilt: 0), padding: padding, from: camera(here), nowPadding: padding)
        for _ in 0..<30 {
            glide.advance(seconds: frame)
            XCTAssertEqual(glide.sizeFactor(atZoom: glide.camera?.position.zoom ?? 0), .one)
        }
        glide.hold()
        XCTAssertEqual(glide.sizeFactor(atZoom: 15), .one)
    }

    // MARK: - Turns

    func test_aTurnOverNorth_takesTheShorterWay_andNeverPassesItsEnd() {
        var glide = following(direction: 350)
        glide.turn(to: 10, turnsCamera: true, isAnimated: true)
        var last = -10.0

        for _ in 0..<120 {
            glide.advance(seconds: frame)
            let turned = bearing(of: glide).remainder(dividingBy: 360)
            XCTAssertGreaterThanOrEqual(turned, last)
            XCTAssertLessThanOrEqual(turned, 10)
            last = turned
        }

        XCTAssertEqual(last, 10, accuracy: 0.000_1)
        XCTAssertTrue(glide.isAtRest)
    }

    func test_aTurn_isMostlyDoneInAQuarterOfASecond_andNotAJump() {
        var glide = following()
        glide.turn(to: 90, turnsCamera: true, isAnimated: true)

        glide.advance(seconds: frame)
        XCTAssertLessThan(bearing(of: glide), 5)
        glide.advance(seconds: 0.25 - frame)
        XCTAssertGreaterThan(bearing(of: glide), 70)
    }

    func test_theArrowAndTheMap_turnTogether() {
        var glide = following(direction: 20)
        glide.turn(to: 200, turnsCamera: true, isAnimated: true)

        for _ in 0..<30 {
            glide.advance(seconds: frame)
            XCTAssertEqual(normalizedDegrees(glide.direction.value), bearing(of: glide), accuracy: 0.000_1)
        }
    }

    func test_aMapThatDoesNotFollow_staysWhileTheArrowTurns() {
        var glide = following()
        glide.turn(to: 90, turnsCamera: false, isAnimated: true)
        glide.advance(seconds: 2)

        XCTAssertEqual(glide.direction.value, 90)
        XCTAssertEqual(bearing(of: glide), 0)
    }

    func test_withReducedMotion_aTurnIsThereAtOnce() {
        var glide = following()
        glide.turn(to: 90, turnsCamera: true, isAnimated: false)

        XCTAssertEqual(bearing(of: glide), 90)
        XCTAssertEqual(glide.direction.value, 90)
        XCTAssertTrue(glide.isAtRest)
    }

    // MARK: - The place

    func test_aTurn_leavesTheWayToTheNextPlaceAsItIs() {
        var straight = following()
        straight.moveLocation(to: next, direction: 0, isAnimated: true)
        var turned = straight

        for step in 0..<40 {
            turned.turn(to: Double(step * 7), turnsCamera: true, isAnimated: true)
            straight.advance(seconds: frame)
            turned.advance(seconds: frame)
            XCTAssertEqual(turned.location, straight.location)
        }
        XCTAssertFalse(turned.location.isAtRest)
    }

    func test_theCameraThatFollows_keepsTheArrowInItsPlace_andBothArriveAtTheVeryPlace() {
        var glide = following()
        glide.moveLocation(to: next, direction: 0, isAnimated: true)
        glide.moveCamera(to: camera(next), padding: padding, from: camera(here), nowPadding: padding)

        for _ in 0..<30 {
            glide.advance(seconds: frame)
            XCTAssertEqual(glide.camera?.position.target, glide.location.coordinates)
        }
        XCTAssertNotEqual(glide.location.coordinates, next)
        glide.advance(seconds: 5)
        XCTAssertEqual(glide.location.coordinates, next)
        XCTAssertEqual(glide.camera?.position, camera(next))
    }

    func test_aCameraSetWhileTheArrowMoves_goesAlongWithIt() {
        var glide = following()
        glide.moveLocation(to: next, direction: 90, isAnimated: true)
        glide.advance(seconds: frame)
        glide.setCamera(to: camera(next, bearing: 90), padding: padding, isWithLocation: true, turns: true)

        XCTAssertEqual(glide.camera?.position.target, glide.location.coordinates)
        XCTAssertEqual(bearing(of: glide), glide.direction.value, accuracy: 0.000_1)
        XCTAssertEqual(glide.camera?.position.zoom, 17.5)
    }

    func test_theOtherView_isReachedFromWhatTheMapShows() {
        var glide = following(direction: 90)
        glide.releaseCamera()
        let flat = camera(here, zoom: 15, tilt: 0)
        let flatPadding = UIEdgeInsets(top: 168, left: 0, bottom: 88, right: 0)
        glide.moveCamera(to: camera(here, bearing: 90), padding: padding, from: flat, nowPadding: flatPadding)

        XCTAssertEqual(glide.camera?.position, flat)
        XCTAssertEqual(glide.camera?.padding, flatPadding)
        XCTAssertEqual(glide.camera?.isPaddingAtRest, false)
        glide.advance(seconds: 0.2)
        let onTheWay = glide.camera?.position
        XCTAssertGreaterThan(onTheWay?.zoom ?? 0, 15)
        XCTAssertLessThan(onTheWay?.zoom ?? 0, 17.5)
        glide.advance(seconds: 5)
        XCTAssertEqual(glide.camera?.position, camera(here, bearing: 90))
        XCTAssertEqual(glide.camera?.padding, padding)
    }

    func test_aGesture_leavesTheArrowAndTheMapWhereTheyAre() {
        var glide = following()
        glide.moveLocation(to: next, direction: 90, isAnimated: true)
        glide.advance(seconds: 0.1)
        let (place, direction) = (glide.location.coordinates, glide.direction.value)

        glide.hold()
        glide.advance(seconds: 1)

        XCTAssertNil(glide.camera)
        XCTAssertEqual(glide.location.coordinates.latitude, place.latitude, accuracy: 0.000_000_1)
        XCTAssertEqual(glide.location.coordinates.longitude, place.longitude, accuracy: 0.000_000_1)
        XCTAssertEqual(glide.direction.value, direction)
        XCTAssertTrue(glide.isAtRest)
    }

    func test_aPlace_crossesTheDateLineTheShortWay() {
        var place = GlidingPlace(Coordinates(latitude: 0, longitude: 179.999))
        place.move(to: Coordinates(latitude: 0, longitude: -179.999))
        place.advance(seconds: 0.2, zoom: 15)

        XCTAssertGreaterThan(abs(place.coordinates.longitude), 179.99)
    }

    func test_mapPoints_isTheDistanceOnTheScreen() {
        let east = Coordinates(latitude: here.latitude, longitude: here.longitude + 360 / 256.0)

        XCTAssertEqual(mapPoints(from: here, to: east, zoom: 0), 1, accuracy: 0.000_001)
        XCTAssertEqual(mapPoints(from: here, to: east, zoom: 3), 8, accuracy: 0.000_001)
    }
}

@MainActor
final class TrackingFollowingTests: XCTestCase {

    private let here = TrackingFixtures.startPoint
    private var steps: [(glide: TrackingGlide, movesCamera: Bool)] = []

    private func makeFollowing() -> TrackingFollowing {
        TrackingFollowing(from: here) { [weak self] in self?.steps.append(($0, $1)) }
    }

    func test_whatNeedsNoWay_isShownAtOnce() {
        let following = makeFollowing()
        following.update { $0.moveLocation(to: TrackingFixtures.movingPath[1], direction: 90, isAnimated: false) }

        XCTAssertEqual(steps.last?.glide.location.coordinates, TrackingFixtures.movingPath[1])
        XCTAssertEqual(steps.last?.movesCamera, false)
    }

    func test_aTurn_runsWithTheScreensFramesUntilItIsDone() async {
        let following = makeFollowing()
        let camera = TrackingCameraPosition(target: here, zoom: 17.5, bearing: 0, viewingAngle: 60)
        following.update(movesCamera: true) {
            $0.setCamera(to: camera, padding: .zero, isWithLocation: true, turns: true)
        }
        XCTAssertFalse(following.isCameraDue, "The map shows it")
        steps = []

        following.update(movesCamera: true) { $0.turn(to: 90, turnsCamera: true, isAnimated: true) }

        XCTAssertTrue(following.isCameraDue)
        await waitUntil { !following.isCameraDue }
        XCTAssertGreaterThan(steps.count, 3)
        XCTAssertTrue(steps.allSatisfy(\.movesCamera))
        XCTAssertEqual(steps.last?.glide.camera?.position.bearing, 90)
    }

    /// A session at rest at its last fix, going north; the map shows `mode` and follows it.
    private func request(_ mode: MapViewMode, isSaving: Bool = false) -> TrackingCameraRequest {
        TrackingCameraRequest(
            mode: mode, isModeRead: true,
            location: DrawnLocation(coordinates: here, isKnown: true, pathDirection: 0, travelDirection: 0),
            isFollowing: true, isSaving: isSaving, isRecording: true,
            padding: .zero, mapHeight: 874, coveredBottom: 0
        )
    }

    private func makeFollowing(showing request: TrackingCameraRequest) -> TrackingFollowing {
        let following = makeFollowing()
        let camera = request.position(target: here, zoom: TrackingZoom(), compass: nil)
        following.update(movesCamera: true) {
            $0.setCamera(to: camera, padding: .zero, isWithLocation: true, turns: request.mode == .threeD)
        }
        steps = []
        return following
    }

    func test_in3D_aTurnOfThePhone_turnsTheArrowAndTheMap_withoutANewFix() async {
        let shown = request(.threeD)
        let following = makeFollowing(showing: shown)

        following.turn(for: shown, compass: 90, turnsMap: true, isAnimated: true)
        await waitUntil { !following.isCameraDue }

        XCTAssertEqual(following.glide.direction.value, 90, "The arrow")
        XCTAssertEqual(following.glide.camera?.position.bearing, 90, "The map")
        XCTAssertEqual(following.glide.location.coordinates, here)
    }

    func test_in3D_aTurnOfThePhone_leavesAMapMovedByHandAsItIs() {
        let shown = request(.threeD)
        let following = makeFollowing(showing: shown)

        following.turn(for: shown, compass: 90, turnsMap: false, isAnimated: false)

        XCTAssertEqual(steps.last?.glide.direction.value, 90)
        XCTAssertEqual(steps.last?.movesCamera, false)
        XCTAssertEqual(following.glide.camera?.position.bearing, 0)
    }

    func test_in2D_andInThePicture_aTurnOfThePhoneChangesNothing() {
        for shown in [request(.twoD), request(.threeD, isSaving: true)] {
            let following = makeFollowing(showing: shown)

            following.turn(for: shown, compass: 90, turnsMap: true, isAnimated: false)

            XCTAssertTrue(steps.isEmpty)
            XCTAssertEqual(following.glide.direction.value, 0)
        }
    }

    func test_aFrameLoop_endsWhenNothingMovesAnyMore_andWithItsOwner() async {
        var frames = 0
        var loop: FrameLoop? = FrameLoop { seconds in
            XCTAssertGreaterThan(seconds, 0)
            frames += 1
            return frames < 3
        }
        loop?.run()
        XCTAssertEqual(loop?.isRunning, true)
        await waitUntil { loop?.isRunning == false }
        XCTAssertEqual(frames, 3)

        frames = -1_000
        weak let released = loop
        loop?.run()
        loop = nil
        XCTAssertNil(released, "The display link does not keep it")
    }
}
