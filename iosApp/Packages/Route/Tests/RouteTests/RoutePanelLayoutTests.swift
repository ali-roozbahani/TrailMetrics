//
//  RoutePanelLayoutTests.swift
//  RouteTests
//

@testable import Route
import XCTest

final class RoutePanelLayoutTests: XCTestCase {

    func test_maxHeight_isHalfOfTheScreen_andNoLimitBeforeItIsMeasured() {
        XCTAssertEqual(RoutePanelLayout.maxHeight(screenHeight: 874), 437)
        XCTAssertEqual(RoutePanelLayout.maxHeight(screenHeight: 0), .infinity, "no screen measured yet")
    }

    func test_buttonColumnWidths_giveTheFirstOnePartAndEveryOtherTwo() {
        // 338 wide: 330 after the 8 between them, so 110 and 220.
        XCTAssertEqual(RoutePanelLayout.buttonColumnWidths(total: 338, count: 2), [110, 220])
        XCTAssertEqual(RoutePanelLayout.buttonColumnWidths(total: 338, count: 0), [])
        XCTAssertEqual(RoutePanelLayout.buttonColumnWidths(total: 4, count: 2), [0, 0], "narrower than the gap")
    }

    func test_buttonFrames_sideBySide_whenEachLabelFitsItsColumn() {
        let frames = RoutePanelLayout.buttonFrames(width: 338, idealWidths: [100, 150]) { index, _ in
            index == 0 ? 50 : 60
        }
        XCTAssertEqual(frames, [
            CGRect(x: 0, y: 0, width: 110, height: 60),
            CGRect(x: 118, y: 0, width: 220, height: 60)
        ], "the row is as tall as the taller button")
    }

    func test_buttonFrames_stacked_atTheFullWidth_resetFirst_whenALabelDoesNotFitItsColumn() {
        var askedWidths: [CGFloat] = []
        let frames = RoutePanelLayout.buttonFrames(width: 338, idealWidths: [111, 150]) { index, width in
            askedWidths.append(width)
            return index == 0 ? 70 : 120
        }
        XCTAssertEqual(frames, [
            CGRect(x: 0, y: 0, width: 338, height: 70),
            CGRect(x: 0, y: 78, width: 338, height: 120)
        ])
        XCTAssertEqual(askedWidths, [338, 338], "each button's height at the full width")
    }

    func test_buttonFrames_stacked_whenTheMainActionDoesNotFitItsColumn() {
        let frames = RoutePanelLayout.buttonFrames(width: 338, idealWidths: [100, 221]) { _, _ in 50 }
        XCTAssertEqual(frames.map(\.width), [338, 338])
        XCTAssertEqual(frames.map(\.minY), [0, 58])
    }
}
