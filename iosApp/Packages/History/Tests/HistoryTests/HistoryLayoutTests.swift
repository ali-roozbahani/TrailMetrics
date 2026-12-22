//
//  HistoryLayoutTests.swift
//  HistoryTests
//
//  The sizes of the History card, the metrics and Detail's panel and map (design/history/spec.md, "Layout" and "Large
//  text").
//

@testable import History
import XCTest

final class HistoryLayoutTests: XCTestCase {

    // MARK: - The card

    func test_cardImage_isCentredAt38PercentAndLeavesNoGap() {
        for height in [CGFloat(200), 640] {
            let frame = HistoryCardLayout.imageFrame(cardSize: CGSize(width: 370, height: height))

            XCTAssertEqual(frame.midY, 0.38 * height, accuracy: 0.001)
            XCTAssertLessThanOrEqual(frame.minY, 0)
            XCTAssertEqual(frame.maxY, height, accuracy: 0.001)
            XCTAssertEqual(frame.width, 370)
        }
    }

    func test_overlayFade_endsAt32PercentAndNeverBelowTheTopOfTheValues() {
        XCTAssertEqual(HistoryCardLayout.overlayFadeLocation(overlayHeight: 84), 0.32)
        XCTAssertEqual(HistoryCardLayout.overlayFadeLocation(overlayHeight: 400) * 400, 32, accuracy: 0.001)
        XCTAssertEqual(HistoryCardLayout.overlayFadeLocation(overlayHeight: 0), 0.32)
    }

    // MARK: - The metrics

    func test_metricsThatFit_areEqualColumns() {
        let frames = MetricGridLayout(maxColumns: 3, spacing: 8)
            .frames(width: 316, idealWidths: [80, 60, 70]) { index, _ in index == 1 ? 50 : 40 }

        XCTAssertEqual(frames, [
            CGRect(x: 0, y: 0, width: 100, height: 50),
            CGRect(x: 108, y: 0, width: 100, height: 50),
            CGRect(x: 216, y: 0, width: 100, height: 50)
        ])
    }

    func test_threeMetricsThatDoNotFit_wrapWithTheLastOneCentred() {
        let frames = MetricGridLayout(maxColumns: 3, spacing: 8)
            .frames(width: 316, idealWidths: [150, 60, 70]) { _, _ in 40 }

        XCTAssertEqual(frames, [
            CGRect(x: 0, y: 0, width: 154, height: 40),
            CGRect(x: 162, y: 0, width: 154, height: 40),
            CGRect(x: 0, y: 48, width: 316, height: 40)
        ])
    }

    func test_metricsWiderThanHalf_areOneColumn() {
        let grid = MetricGridLayout(maxColumns: 2, spacing: 16)

        XCTAssertEqual(grid.columnCount(width: 346, idealWidths: [165, 100, 100, 100]), 2)
        XCTAssertEqual(grid.columnCount(width: 346, idealWidths: [166, 100, 100, 100]), 1)
        XCTAssertEqual(grid.columnCount(width: 346, idealWidths: [900]), 1)
    }

    // MARK: - Detail

    func test_mapInsets_areWhatTheButtonsAndThePanelCoverAndAGapForTheLogo() {
        let mapFrame = CGRect(x: 0, y: 0, width: 402, height: 874)

        let insets = DetailsMapInsets(mapFrame: mapFrame, topBarMaxY: 106, panelMinY: 560)

        XCTAssertEqual(insets, DetailsMapInsets(top: 106, bottom: 322))
    }

    func test_mapInsets_areNilUntilEveryEdgeIsMeasured() {
        let mapFrame = CGRect(x: 0, y: 0, width: 402, height: 874)

        XCTAssertNil(DetailsMapInsets(mapFrame: .zero, topBarMaxY: 106, panelMinY: 560))
        XCTAssertNil(DetailsMapInsets(mapFrame: mapFrame, topBarMaxY: nil, panelMinY: 560))
        XCTAssertNil(DetailsMapInsets(mapFrame: mapFrame, topBarMaxY: 106, panelMinY: nil))
    }

    func test_panel_isAtMostHalfOfTheScreen() {
        XCTAssertEqual(DetailsPanelLayout.maxHeight(screenHeight: 874), 437)
        XCTAssertEqual(DetailsPanelLayout.maxHeight(screenHeight: 0), .infinity)
    }

    func test_panel_keepsItsMarginOnlyWithoutAHomeIndicator() {
        XCTAssertEqual(DetailsPanelLayout.bottomPadding(safeAreaBottom: 34), 0)
        XCTAssertEqual(DetailsPanelLayout.bottomPadding(safeAreaBottom: 0), 12)
    }
}
