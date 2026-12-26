//
//  TrackingLayoutTests.swift
//  TrackingTests
//
//  The metrics card's cells and the button rows (design/tracking/spec.md, "Layout" and "Edge cases", large text).
//

import DesignSystem
import SwiftUI
@testable import Tracking
import XCTest

@MainActor
final class TrackingLayoutTests: XCTestCase {

    func test_cellsThatFit_areOneRowOfFourEqualColumns() {
        let frames = TrackingLayout.metricFrames(width: 400, idealWidths: [80, 60, 100, 70]) { index, _ in
            index == 2 ? 44 : 40
        }

        XCTAssertEqual(frames, [0, 100, 200, 300].map { CGRect(x: $0, y: 0, width: 100, height: 44) })
    }

    func test_aCellWiderThanAQuarter_takesItsWidthFromTheOthersInTheSameRow() {
        let frames = TrackingLayout.metricFrames(width: 400, idealWidths: [80, 60, 130, 70]) { _, _ in 40 }

        XCTAssertEqual(frames.map(\.width), [90, 90, 130, 90])
        XCTAssertEqual(frames.map(\.minX), [0, 90, 180, 310])
        XCTAssertEqual(Set(frames.map(\.minY)), [0])
    }

    func test_widerCellsInTurn_leaveTheRestToTheOthers() {
        // 95 fits a quarter (100), but not the share that is left after the 170.
        XCTAssertEqual(TrackingLayout.columnWidths(total: 400, idealWidths: [170, 95, 60, 60]), [170, 95, 67.5, 67.5])
        XCTAssertEqual(TrackingLayout.columnWidths(total: 400, idealWidths: []), [])
    }

    func test_cellsThatDoNotFitTogether_areTwoRowsOfTwo() {
        let frames = TrackingLayout.metricFrames(width: 400, idealWidths: [120, 90, 150, 110]) { index, _ in
            index < 2 ? 60 : 70
        }

        XCTAssertEqual(frames, [
            CGRect(x: 0, y: 0, width: 200, height: 60), CGRect(x: 200, y: 0, width: 200, height: 60),
            CGRect(x: 0, y: 68, width: 200, height: 70), CGRect(x: 200, y: 68, width: 200, height: 70)
        ])
    }

    func test_buttonsThatFit_areEqualAndSideBySide() {
        let frames = TrackingLayout.buttonFrames(width: 378, idealWidths: [120, 90]) { _, _ in 56 }

        XCTAssertEqual(frames, [
            CGRect(x: 0, y: 0, width: 185, height: 56), CGRect(x: 193, y: 0, width: 185, height: 56)
        ])
    }

    func test_aButtonThatDoesNotFitItsColumn_stacksThemAll() {
        let frames = TrackingLayout.buttonFrames(width: 378, idealWidths: [186, 90]) { index, _ in
            index == 0 ? 80 : 56
        }

        XCTAssertEqual(frames, [
            CGRect(x: 0, y: 0, width: 378, height: 80), CGRect(x: 0, y: 88, width: 378, height: 56)
        ])
    }

    func test_oneButton_hasTheWholeWidth_andNoButtonNoFrame() {
        XCTAssertEqual(
            TrackingLayout.buttonFrames(width: 378, idealWidths: [90]) { _, _ in 56 },
            [CGRect(x: 0, y: 0, width: 378, height: 56)]
        )
        XCTAssertEqual(TrackingLayout.buttonFrames(width: 378, idealWidths: []) { _, _ in 56 }, [])
    }

    // MARK: - Re-center

    func test_theRecenterIcon_growsWithTheText_butStaysInsideItsPill() {
        XCTAssertEqual(TrackingLayout.recenterIconSize(scaled: 20), 20)
        let largest = UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge)
        let scaled = UIFontMetrics(forTextStyle: .subheadline).scaledValue(for: 20, compatibleWith: largest)

        let size = TrackingLayout.recenterIconSize(scaled: scaled)

        XCTAssertGreaterThan(scaled, TrackingLayout.recenterHeight, "The icon would stick out of the pill")
        XCTAssertGreaterThan(size, 20)
        XCTAssertLessThanOrEqual(size + 2 * TrailSpacing.space2, TrackingLayout.recenterHeight)
    }

    // MARK: - The SwiftUI layout

    private func renderedSize(_ view: some View) throws -> CGSize {
        try XCTUnwrap(ImageRenderer(content: view).uiImage).size
    }

    private func boxes(_ kind: TrackingRow.Kind, _ widths: [CGFloat]) -> some View {
        TrackingRow(kind: kind) {
            ForEach(widths, id: \.self) { Color.red.frame(width: $0, height: 50) }
        }
    }

    func test_theRow_isAsHighAsItsFramesInTheWidthItIsGiven() throws {
        XCTAssertEqual(
            try renderedSize(boxes(.buttons, [100, 90]).frame(width: 300)), CGSize(width: 300, height: 50))
        XCTAssertEqual(
            try renderedSize(boxes(.buttons, [200, 90]).frame(width: 300)), CGSize(width: 300, height: 108))
        XCTAssertEqual(
            try renderedSize(boxes(.metrics, [100, 90, 80, 70]).frame(width: 300)), CGSize(width: 300, height: 108))
    }

    func test_theRow_withoutAGivenWidth_isAsWideAsItsElements() throws {
        XCTAssertEqual(
            try renderedSize(boxes(.metrics, [100, 90, 80, 70]).fixedSize()), CGSize(width: 340, height: 50))
        XCTAssertEqual(try renderedSize(boxes(.buttons, [100, 90]).fixedSize()).width, 198)
    }
}
