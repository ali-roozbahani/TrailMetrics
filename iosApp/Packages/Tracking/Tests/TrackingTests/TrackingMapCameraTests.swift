//
//  TrackingMapCameraTests.swift
//  TrackingTests
//
//  design/tracking/spec.md, tracking.recording-2d, tracking.recording-3d and tracking.map-moved: which view the camera
//  shows, when it moves, and how a move by hand is told from a zoom and from the app's own moves.
//

import SharedKit
@testable import Tracking
import XCTest

final class TrackingMapCameraTests: XCTestCase {

    private let here = TrackingFixtures.startPoint
    private let next = TrackingFixtures.movingPath[1]
    private let phone = CGSize(width: 402, height: 874)

    private func request(
        mode: MapViewMode = .twoD,
        isModeRead: Bool = true,
        travelDirection: Double? = nil,
        location: Coordinates? = nil,
        isFollowing: Bool = true,
        isSaving: Bool = false,
        isRecording: Bool = true,
        controlsHeight: CGFloat = 88
    ) -> TrackingCameraRequest {
        TrackingCameraRequest(
            mode: mode, isModeRead: isModeRead,
            location: DrawnLocation(
                coordinates: location ?? here, isKnown: true, pathDirection: 30, travelDirection: travelDirection
            ),
            isFollowing: isFollowing, isSaving: isSaving, isRecording: isRecording,
            padding: UIEdgeInsets(top: 168, left: 0, bottom: controlsHeight, right: 0), mapHeight: 874,
            coveredBottom: controlsHeight
        )
    }

    private func move(
        from old: TrackingCameraRequest?,
        to new: TrackingCameraRequest,
        plan: CameraPlan = .followLastPoint,
        isWholePathShown: Bool = false,
        reduceMotion: Bool = false
    ) -> TrackingCameraMove {
        trackingCameraMove(
            from: old, to: new, plan: plan, isWholePathShown: isWholePathShown, reduceMotion: reduceMotion
        )
    }

    // MARK: - The two views

    private func position(of request: TrackingCameraRequest, compass: Double? = nil) -> TrackingCameraPosition {
        request.position(target: here, zoom: TrackingZoom(), compass: compass)
    }

    func test_2D_isFlatAndNorthUp_whateverTheDirections() {
        XCTAssertEqual(
            position(of: request(travelDirection: 90), compass: 120),
            TrackingCameraPosition(target: here, zoom: 15, bearing: 0, viewingAngle: 0)
        )
    }

    func test_3D_isCloserAndTilted_andTurnedWithTheCompass_elseTheTravel_elseNorthUp() {
        let tilted = request(mode: .threeD, travelDirection: 90)

        XCTAssertEqual(
            position(of: tilted, compass: 120),
            TrackingCameraPosition(target: here, zoom: 17.5, bearing: 120, viewingAngle: 60)
        )
        XCTAssertEqual(position(of: tilted).bearing, 90)
        XCTAssertEqual(position(of: request(mode: .threeD)).bearing, 0)
    }

    func test_eachView_keepsItsOwnZoom() {
        var zoom = TrackingZoom()
        zoom[.twoD] = 12
        XCTAssertEqual(zoom[.threeD], 17.5)

        zoom[.threeD] = 19
        XCTAssertEqual(zoom[.twoD], 12)
        XCTAssertEqual(request().position(target: here, zoom: zoom, compass: nil).zoom, 12)
        XCTAssertEqual(request(mode: .threeD).position(target: here, zoom: zoom, compass: nil).zoom, 19)
    }

    func test_theArrowOfThePicture_isThe2DOne_inBothViews() {
        let saving = request(mode: .threeD, travelDirection: 90, isSaving: true)

        XCTAssertEqual(saving.arrowMode, .twoD)
        XCTAssertEqual(saving.arrowDirection(compass: 120), 30, "Along the path")
        XCTAssertEqual(request(mode: .threeD).arrowMode, .threeD)
        XCTAssertEqual(request(mode: .threeD).arrowDirection(compass: 120), 120)
    }

    func test_3D_putsTheLocationIntoTheLowerThird_and2DInTheMiddleOfTheFreePart() {
        XCTAssertEqual(request().cameraPadding(isWholePathShown: false), request().padding)

        let tilted = request(mode: .threeD).cameraPadding(isWholePathShown: false)

        let locationY = (tilted.top + 874 - tilted.bottom) / 2
        XCTAssertGreaterThan(locationY, 874 * 2 / 3)
        XCTAssertEqual(tilted.bottom, 88, "The logo stays above the controls")
    }

    func test_3D_withTallControls_keepsTheLocationAboveThem() {
        let tilted = tiltedMapPadding(UIEdgeInsets(top: 474, left: 0, bottom: 300, right: 0), mapHeight: 874)

        XCTAssertEqual((tilted.top + 874 - tilted.bottom) / 2, 534)
        XCTAssertEqual(tilted.bottom, 300)
    }

    func test_3D_beforeTheScreenIsLaidOut_hasNoPadding() {
        XCTAssertEqual(tiltedMapPadding(.zero, mapHeight: 0), .zero)
    }

    func test_aWholePathIn3D_isInTheMiddleOfTheFreePart() {
        let camera = request(mode: .threeD)
        XCTAssertEqual(camera.cameraPadding(isWholePathShown: true), camera.padding)
    }

    // MARK: - Following

    func test_theFirstUpdate_showsTheLocationAtOnce() {
        XCTAssertEqual(move(from: nil, to: request()), .follow(animated: false))
    }

    func test_anUnchangedRequest_movesNothing() {
        XCTAssertEqual(move(from: request(), to: request()), .none)
    }

    func test_aNewLocation_isFollowed_andWithReduceMotionWithoutAnimation() {
        for mode in [MapViewMode.twoD, .threeD] {
            let (old, new) = (request(mode: mode), request(mode: mode, travelDirection: 90, location: next))
            XCTAssertEqual(move(from: old, to: new), .follow(animated: true))
            XCTAssertEqual(move(from: old, to: new, reduceMotion: true), .follow(animated: false))
        }
    }

    func test_theOtherView_isShownAtOnce_whileFollowing() {
        XCTAssertEqual(move(from: request(), to: request(mode: .threeD)), .follow(animated: true))
        XCTAssertEqual(move(from: request(), to: request(mode: .threeD), reduceMotion: true), .follow(animated: false))
    }

    func test_anotherLayout_keepsTheLocationInItsPlace_withoutAnimation() {
        XCTAssertEqual(move(from: request(), to: request(controlsHeight: 200)), .follow(animated: false))
    }

    // MARK: - A restored path

    func test_aRestoredPath_isShownWhole_untilTheLocationMovesOrTheUserAsks() {
        XCTAssertEqual(move(from: request(), to: request(location: next), plan: .fitPath), .showWholePath)
        let shown = request(location: next)

        XCTAssertEqual(move(from: shown, to: shown, isWholePathShown: true), .none)
        XCTAssertEqual(
            move(from: shown, to: request(location: next, controlsHeight: 200), isWholePathShown: true), .showWholePath
        )
        XCTAssertEqual(move(from: shown, to: request(), isWholePathShown: true), .follow(animated: true))
        XCTAssertEqual(
            move(from: shown, to: request(mode: .threeD, location: next), isWholePathShown: true),
            .follow(animated: true)
        )
    }

    func test_aStoredViewReadAfterTheRestoredPath_leavesThePathWhole() {
        let unread = request(isModeRead: false)

        for mode in [MapViewMode.twoD, .threeD] {
            XCTAssertEqual(move(from: unread, to: request(mode: mode), isWholePathShown: true), .showWholePath)
            XCTAssertEqual(move(from: unread, to: request(mode: mode)), .follow(animated: false))
        }
    }

    func test_resumeOfARestoredSession_followsTheLocationAtOnce_withoutWaitingForAFix() {
        let (paused, resumed) = (request(isRecording: false), request())

        XCTAssertEqual(move(from: paused, to: resumed, isWholePathShown: true), .follow(animated: true))
        XCTAssertEqual(
            move(from: paused, to: resumed, isWholePathShown: true, reduceMotion: true), .follow(animated: false)
        )
    }

    func test_resumeAndPause_moveNothing_whileTheLocationIsFollowed() {
        let (paused, recording) = (request(isRecording: false), request())

        XCTAssertEqual(move(from: recording, to: paused), .none)
        XCTAssertEqual(move(from: paused, to: recording), .none)
    }

    func test_resume_leavesAMapMovedByHandWhereItIs() {
        let (paused, resumed) = (request(isFollowing: false, isRecording: false), request(isFollowing: false))

        XCTAssertEqual(move(from: paused, to: resumed, isWholePathShown: true), .none)
        XCTAssertEqual(move(from: paused, to: resumed), .none)
    }

    // MARK: - Turning the phone

    func test_aTurn_keepsWhatTheMapShows() {
        for mode in [MapViewMode.twoD, .threeD] {
            var landscape = request(mode: mode, isRecording: false)
            landscape.padding = UIEdgeInsets(top: 66, left: 16, bottom: 16, right: 16)
            landscape.mapHeight = 402
            var moved = landscape
            moved.isFollowing = false
            let portrait = request(mode: mode, isRecording: false)

            XCTAssertEqual(move(from: portrait, to: landscape), .follow(animated: false))
            XCTAssertEqual(move(from: portrait, to: landscape, isWholePathShown: true), .showWholePath)
            XCTAssertEqual(move(from: request(mode: mode, isFollowing: false, isRecording: false), to: moved), .none)
        }
    }

    // MARK: - Moved by hand, and Re-center

    func test_afterAMoveByHand_theCameraStays() {
        let moved = request(isFollowing: false)

        XCTAssertEqual(move(from: request(), to: moved), .none)
        XCTAssertEqual(move(from: moved, to: request(travelDirection: 90, location: next, isFollowing: false)), .none)
        XCTAssertEqual(move(from: moved, to: request(isFollowing: false, controlsHeight: 200)), .none)
    }

    func test_afterAMoveByHand_theOtherViewTurnsTheMapWhereItIs() {
        let (old, new) = (request(isFollowing: false), request(mode: .threeD, isFollowing: false))

        XCTAssertEqual(move(from: old, to: new), .turn(animated: true))
        XCTAssertEqual(move(from: old, to: new, reduceMotion: true), .turn(animated: false))
    }

    func test_recenter_followsAgain_andWithReduceMotionWithoutAnimation() {
        for mode in [MapViewMode.twoD, .threeD] {
            let (old, new) = (request(mode: mode, isFollowing: false), request(mode: mode))
            XCTAssertEqual(move(from: old, to: new), .follow(animated: true))
            XCTAssertEqual(move(from: old, to: new, isWholePathShown: true), .follow(animated: true))
            XCTAssertEqual(move(from: old, to: new, reduceMotion: true), .follow(animated: false))
        }
    }

    // MARK: - The picture of a save

    func test_whileSaving_theCameraIsThePictures() {
        XCTAssertEqual(move(from: request(), to: request(mode: .threeD, location: next, isSaving: true)), .none)
    }

    func test_afterAFailedSave_theCameraGoesBackToWhatItShowed() {
        let saving = request(isSaving: true)

        XCTAssertEqual(move(from: saving, to: request()), .follow(animated: false))
        XCTAssertEqual(move(from: saving, to: request(), isWholePathShown: true), .showWholePath)
        XCTAssertEqual(
            move(from: request(isFollowing: false, isSaving: true), to: request(isFollowing: false)), .restore
        )
    }

    // MARK: - Gestures

    private func camera(
        zoom: Float = 15, bearing: Double = 0, viewingAngle: Double = 0, eastPoints: Double = 0
    ) -> TrackingCameraPosition {
        // At zoom 15 the world is 256 * 2^15 points wide.
        let target = Coordinates(latitude: here.latitude, longitude: here.longitude + eastPoints * 360 / 8_388_608)
        return TrackingCameraPosition(target: target, zoom: zoom, bearing: bearing, viewingAngle: viewingAngle)
    }

    private func isMoreThanZoom(_ start: TrackingCameraPosition, _ now: TrackingCameraPosition) -> Bool {
        Tracking.isMoreThanZoom(from: start, to: now, mapSize: phone)
    }

    func test_aPan_aRotationAndATilt_areMoreThanAZoom() {
        XCTAssertTrue(isMoreThanZoom(camera(), camera(eastPoints: 60)))
        XCTAssertTrue(isMoreThanZoom(camera(), camera(eastPoints: -60)))
        XCTAssertTrue(isMoreThanZoom(camera(), camera(bearing: 350)))
        XCTAssertTrue(isMoreThanZoom(camera(), camera(viewingAngle: 20)))
        XCTAssertTrue(isMoreThanZoom(camera(viewingAngle: 60), camera(viewingAngle: 30)))
    }

    func test_aPinchThatMovesTheTargetALittle_isAZoomAlone() {
        XCTAssertFalse(isMoreThanZoom(camera(), camera(zoom: 16)))
        XCTAssertFalse(isMoreThanZoom(camera(), camera(zoom: 16, bearing: 358, eastPoints: 100)))
        XCTAssertFalse(isMoreThanZoom(camera(), camera(zoom: 14, eastPoints: 200)))
    }

    func test_aPinchThatMovesTheTargetFurtherThanItsZoomCan_isAPan() {
        XCTAssertTrue(isMoreThanZoom(camera(), camera(zoom: 15.1, eastPoints: 120)))
        XCTAssertTrue(isMoreThanZoom(camera(), camera(zoom: 16, eastPoints: 400)))
    }

    func test_aTwistOfAWidePinch_isAZoomAlone_butARotationThatHardlyZoomsIsNot() {
        XCTAssertFalse(isMoreThanZoom(camera(), camera(zoom: 16.5, bearing: 338)))
        XCTAssertTrue(isMoreThanZoom(camera(), camera(zoom: 15.2, bearing: 338)))
        XCTAssertTrue(isMoreThanZoom(camera(), camera(zoom: 18, bearing: 90)))
    }

    func test_aTurnOfTheMap_isJudgedOnlyAtRest() {
        var watch = TrackingGestureWatch()
        watch.cameraWillMove(byHand: true, from: camera())

        XCTAssertFalse(watch.stopsFollowing(at: camera(bearing: 20), mapSize: phone, isAtRest: false))
        XCTAssertTrue(watch.stopsFollowing(at: camera(bearing: 20), mapSize: phone, isAtRest: true))
    }

    func test_aTouchThatHardlyMovesTheMap_isNoMove() {
        XCTAssertFalse(isMoreThanZoom(camera(bearing: 359), camera(bearing: 1, eastPoints: 5)))
    }

    func test_aTiltLoweredByZoomingOut_isAZoomAlone() {
        XCTAssertFalse(isMoreThanZoom(camera(viewingAngle: 60), camera(zoom: 12, viewingAngle: 37)))
    }

    func test_aMoveOfTheAppItself_isNeverTakenForOneByHand() {
        var watch = TrackingGestureWatch()

        watch.cameraWillMove(byHand: false, from: camera())

        XCTAssertFalse(watch.isActive)
        let faraway = camera(zoom: 10, bearing: 90, eastPoints: 900)
        XCTAssertFalse(watch.stopsFollowing(at: faraway, mapSize: phone, isAtRest: true))
        XCTAssertFalse(watch.isZoomed(at: camera(zoom: 10)))
    }

    func test_aMoveByHand_isMeasuredFromItsBeginning_untilItEnds() {
        var watch = TrackingGestureWatch()
        watch.cameraWillMove(byHand: true, from: camera())
        // The map says so again when a second finger comes down.
        watch.cameraWillMove(byHand: true, from: camera(eastPoints: 60))

        XCTAssertTrue(watch.stopsFollowing(at: camera(eastPoints: 60), mapSize: phone, isAtRest: false))
        XCTAssertFalse(watch.isZoomed(at: camera(eastPoints: 60)))
        XCTAssertTrue(watch.isZoomed(at: camera(zoom: 15.5)))

        watch.end()
        XCTAssertFalse(watch.stopsFollowing(at: camera(eastPoints: 60), mapSize: phone, isAtRest: false))
    }

    func test_afterAGesture_aZoomIsFollowed_andAMoveIsNot() {
        func moveAfter(following: Bool, zoomed: Bool, whole: Bool, reduceMotion: Bool = false) -> TrackingCameraMove {
            cameraMoveAfterGesture(
                isFollowing: following, isZoomed: zoomed, isWholePathShown: whole, reduceMotion: reduceMotion
            )
        }

        XCTAssertEqual(moveAfter(following: true, zoomed: true, whole: false), .follow(animated: true))
        XCTAssertEqual(
            moveAfter(following: true, zoomed: true, whole: false, reduceMotion: true), .follow(animated: false)
        )
        XCTAssertEqual(moveAfter(following: true, zoomed: false, whole: true), .none)
        XCTAssertEqual(moveAfter(following: false, zoomed: true, whole: false), .none)
    }
}
