//
//  TrackingLandscapeTests.swift
//  TrackingTests
//
//  The landscape layout and what of the map it leaves free (design/tracking/spec.md, "Layout", Landscape and Margins).
//

import DesignSystem
@testable import Tracking
import XCTest

final class TrackingLandscapeTests: XCTestCase {

    /// An iPhone 17: the Dynamic Island is 62 deep and 126 long, in the middle of the left or the right side.
    private let phone = CGRect(x: 0, y: 0, width: 874, height: 402)
    private let controls = CGRect(x: 538, y: 330, width: 320, height: 56)
    private let finishCard = CGRect(x: 227, y: 262, width: 420, height: 124)

    private func margin(_ top: CGFloat, _ bottom: CGFloat, height: CGFloat = 402, safeArea: CGFloat = 62) -> CGFloat {
        TrackingLandscape.sideMargin(from: top, to: bottom, screenHeight: height, safeArea: safeArea)
    }

    // MARK: - The Dynamic Island

    func test_whatIsInACorner_is16FromTheEdge() {
        XCTAssertEqual(margin(12, 56), 16, "Back and 2D/3D")
        XCTAssertEqual(margin(330, 386), 16, "The controls")
        XCTAssertEqual(margin(274, 322), 16, "Between the island and the controls")
    }

    func test_whatReachesTheMiddleOfTheSide_isClearOfTheDynamicIsland() {
        XCTAssertEqual(margin(218, 386), 62, "Stacked controls")
        XCTAssertEqual(margin(64, 180), 62, "A message of several lines")
        XCTAssertEqual(margin(12, 386), 62, "Above and below it too")
    }

    func test_aNotch_isLongerThanTheDynamicIsland() {
        XCTAssertEqual(margin(262, 310, height: 390, safeArea: 47), 47, "Above the controls")
        XCTAssertEqual(margin(318, 374, height: 390, safeArea: 47), 16, "The controls")
    }

    func test_aPhoneWithoutACutout_keepsThe16() {
        XCTAssertEqual(margin(100, 300, height: 375, safeArea: 0), 16)
    }

    func test_theControlsAndTheZoomButtons_moveInwardsOnlyWhereTheyReachTheCutout() {
        func insets(_ controlsHeight: CGFloat, height: CGFloat = 402, safeArea: CGFloat = 62) -> [CGFloat] {
            let insets = TrackingLandscape.controlsInsets(
                controlsHeight: controlsHeight, screenHeight: height, safeArea: safeArea
            )
            return [insets.controls, insets.buttons]
        }

        XCTAssertEqual(insets(56), [0, 46], "The zoom buttons alone")
        XCTAssertEqual(insets(168), [46, 0], "They go with the stacked controls")
        XCTAssertEqual(insets(56, height: 390, safeArea: 47), [0, 31], "A notch")
        XCTAssertEqual(insets(56, height: 375, safeArea: 0), [0, 0], "No cutout")
    }

    func test_theZoomButtons_areAboveTheFinishCard_whereTheMetricsCardLeavesThemTheRoom() {
        XCTAssertTrue(TrackingLandscape.hasRoomForZoom(above: finishCard.minY, topMaxY: 66))
        XCTAssertTrue(TrackingLandscape.hasRoomForZoom(above: 170, topMaxY: 66))
        XCTAssertFalse(TrackingLandscape.hasRoomForZoom(above: 169, topMaxY: 66))
    }

    // MARK: - The map

    private func padding(_ bottomArea: CGRect, topMaxY: CGFloat = 66, map: CGRect? = nil) -> UIEdgeInsets {
        landscapeMapPadding(map: map ?? phone, topMaxY: topMaxY, bottomArea: bottomArea, safeArea: 62)
    }

    func test_theControlsOnTheRight_leaveTheLogoAtTheBottom_andTheLocationInTheMiddle() {
        XCTAssertEqual(padding(controls), UIEdgeInsets(top: 66, left: 16, bottom: 16, right: 16))
    }

    func test_stackedControlsOnTheRight_changeNothing_asTheyDoNotReachTheMiddle() {
        XCTAssertEqual(padding(CGRect(x: 492, y: 218, width: 320, height: 168)), padding(controls))
    }

    func test_theFinishCard_coversTheMiddle_soTheMapEndsAboveIt_withTheLogoClearOfTheDynamicIsland() {
        XCTAssertEqual(padding(finishCard), UIEdgeInsets(top: 66, left: 62, bottom: 148, right: 62))
    }

    func test_onASmallPhone_controlsUnderTheLocationDoNotCount_andTallOnesDo() {
        let small = CGRect(x: 0, y: 0, width: 667, height: 375)

        XCTAssertEqual(padding(CGRect(x: 331, y: 303, width: 320, height: 56), map: small).bottom, 16)
        XCTAssertEqual(padding(CGRect(x: 331, y: 239, width: 320, height: 120), map: small).bottom, 144)
    }

    func test_duringATurn_theMapHasNoPadding_untilTheScreenIsLaidOut() {
        XCTAssertEqual(padding(CGRect(x: 12, y: 794, width: 378, height: 56)), .zero)
        XCTAssertEqual(padding(.zero), .zero)
    }

    func test_theTop_neverReachesUnderTheBottom() {
        let padding = padding(CGRect(x: 227, y: 180, width: 420, height: 206), topMaxY: 200)
        XCTAssertLessThanOrEqual(padding.top + padding.bottom, 402)
    }

    func test_in3D_theLocationIsInTheLowerThird() {
        let tilted = tiltedMapPadding(padding(controls), mapHeight: 402)

        let locationY = (tilted.top + 402 - tilted.bottom) / 2
        XCTAssertGreaterThan(locationY, 402 * 2 / 3)
        XCTAssertLessThan(locationY + 20, 330)
        XCTAssertEqual(tilted.bottom, 16, "The logo stays at the bottom")
    }

    func test_aWholePath_isFittedAboveTheControls() {
        let insets = trackingFitInsets(mapSize: phone.size, padding: padding(controls), coveredBottom: 80)

        // 256 pt are free between the card and the controls.
        XCTAssertEqual(insets, UIEdgeInsets(top: 64, left: 64, bottom: 128, right: 64))
    }

    func test_aWholePathInPortrait_hasTheSameMarginOnEverySide() {
        let padding = UIEdgeInsets(top: 168, left: 0, bottom: 88, right: 0)
        let insets = trackingFitInsets(
            mapSize: CGSize(width: 402, height: 874), padding: padding, coveredBottom: padding.bottom
        )

        XCTAssertEqual(insets, UIEdgeInsets(top: 64, left: 64, bottom: 64, right: 64))
    }

    // MARK: - The centre after a turn

    func test_theCentreIsRight_onlyInTheMiddleOfWhatThePaddingLeavesFree() {
        let padding = UIEdgeInsets(top: 63, left: 16, bottom: 16, right: 16)
        let map = CGSize(width: 874, height: 402)

        XCTAssertTrue(isCentre(CGPoint(x: 437, y: 224.5), ofMap: map, padding: padding))
        XCTAssertTrue(isCentre(CGPoint(x: 437, y: 224.499_97), ofMap: map, padding: padding), "The SDK rounds")
        XCTAssertFalse(isCentre(CGPoint(x: 437, y: 239.5), ofMap: map, padding: padding), "portrait's centre")
        XCTAssertFalse(isCentre(CGPoint(x: 422, y: 224.5), ofMap: map, padding: padding))
    }
}
