//
//  TrackingMapChangesTests.swift
//  TrackingTests
//
//  What the tracking map redraws when its content changes: only what differs, never the whole map.
//

@testable import Tracking
import SharedKit
import SwiftUI
import XCTest

final class TrackingMapChangesTests: XCTestCase {

    private let planned = TrackingFixtures.plannedRoutePoints
    private let walked = TrackingFixtures.movingPath

    private func content(
        planned: [Coordinates]? = nil,
        traveled: [Coordinates] = [],
        recorded: [PathLine] = [],
        colorScheme: ColorScheme = .light
    ) -> TrackingMapContent {
        TrackingMapContent(
            plannedRoutePoints: planned ?? self.planned,
            traveledSegment: traveled,
            recordedLines: recorded,
            colorScheme: colorScheme
        )
    }

    private let noPath = DrawnPath.companion.of(plannedRoute: [])

    /// `path` cut at `starts`, drawn on from `previous` as the ViewModel does.
    private func drawn(_ path: [Coordinates], starts: [Int32] = [], after previous: DrawnPath? = nil) -> DrawnPath {
        (previous ?? noPath).after(metrics: TrackingFixtures.metrics(path: path, segmentStarts: starts))
    }

    private func lines(_ path: [Coordinates], starts: [Int32] = [], after previous: DrawnPath? = nil) -> [PathLine] {
        drawn(path, starts: starts, after: previous).lines
    }

    private let afterResume = [
        Coordinates(latitude: 52.38, longitude: 4.9),
        Coordinates(latitude: 52.381, longitude: 4.9),
        Coordinates(latitude: 52.382, longitude: 4.9)
    ]

    func test_firstContent_drawsWhatThereIs() {
        let changes = trackingMapChanges(from: nil, to: content(recorded: lines(walked)))

        XCTAssertEqual(changes, TrackingMapChanges(
            redrawsPlannedRoute: true,
            redrawsTraveledSegment: false,
            redrawsRecordedLines: [0],
            removesRecordedLinesFrom: nil
        ))
    }

    func test_sameContent_changesNothing() {
        let shown = content(recorded: lines(walked))

        let changes = trackingMapChanges(from: shown, to: shown)

        XCTAssertTrue(changes.isEmpty, "Nothing changed, nothing is redrawn: \(changes)")
    }

    func test_oneMoreRecordedPoint_redrawsOnlyTheRecordedLine() {
        let shown = drawn(Array(walked.prefix(2)))
        let before = content(recorded: shown.lines)
        let after = content(recorded: lines(walked, after: shown))

        let changes = trackingMapChanges(from: before, to: after)

        XCTAssertEqual(changes, TrackingMapChanges(
            redrawsPlannedRoute: false,
            redrawsTraveledSegment: false,
            redrawsRecordedLines: [0],
            removesRecordedLinesFrom: nil
        ))
    }

    func test_theRecordedLineStartsWhileTheTraveledSegmentWasShown_replacesBoth() {
        let traveled = Array(planned.prefix(2))
        let before = content(traveled: traveled, recorded: [])
        let after = content(traveled: traveled, recorded: lines(Array(walked.prefix(2))))

        let changes = trackingMapChanges(from: before, to: after)

        XCTAssertTrue(changes.redrawsTraveledSegment, "The segment is dropped once the recorded line is drawn")
        XCTAssertEqual(changes.redrawsRecordedLines, [0])
        XCTAssertFalse(changes.redrawsPlannedRoute)
    }

    func test_aNewSegment_addsOneLineAndRedrawsNoClosedSegment() {
        let starts = [Int32(walked.count)]
        let shown = drawn(walked)
        let before = content(recorded: shown.lines)
        let after = content(recorded: lines(walked + afterResume.prefix(2), starts: starts, after: shown))

        let changes = trackingMapChanges(from: before, to: after)

        XCTAssertEqual(changes.redrawsRecordedLines, [1], "Only the new segment's line is added")
        XCTAssertNil(changes.removesRecordedLinesFrom)
    }

    func test_aFixOnTheLastSegment_redrawsOnlyIt() {
        let starts = [Int32(walked.count)]
        let shown = drawn(walked + afterResume.prefix(2), starts: starts)
        let before = content(recorded: shown.lines)
        let after = content(recorded: lines(walked + afterResume, starts: starts, after: shown))

        let changes = trackingMapChanges(from: before, to: after)

        XCTAssertEqual(changes.redrawsRecordedLines, [1], "The closed segment's line is not drawn again")
        XCTAssertNil(changes.removesRecordedLinesFrom)
    }

    func test_aFixOnAPathLongerThanOneLine_redrawsOnlyTheLastLine() {
        // More points than one line holds (256): the path is drawn as two lines.
        let long = (0..<300).map { Coordinates(latitude: 52.0 + Double($0) * 0.0001, longitude: 4.9) }
        let shown = drawn(long)
        let before = content(recorded: shown.lines)
        let after = content(recorded: lines(long + [Coordinates(latitude: 53.0, longitude: 4.9)], after: shown))

        let changes = trackingMapChanges(from: before, to: after)

        XCTAssertEqual(shown.lines.count, 2)
        XCTAssertEqual(changes.redrawsRecordedLines, [1], "The full first line is not drawn again")
    }

    func test_aNewSessionWithFewerSegments_removesTheLinesItNoLongerHas() {
        let before = content(recorded: lines(walked + afterResume, starts: [Int32(walked.count)]))
        let after = content(recorded: [])

        let changes = trackingMapChanges(from: before, to: after)

        XCTAssertEqual(changes.redrawsRecordedLines, [])
        XCTAssertEqual(changes.removesRecordedLinesFrom, 0)
    }

    func test_aPlannedRouteThatArrivesLater_redrawsOnlyThePlannedRoute() {
        let shown = drawn(walked)
        let before = content(planned: [], recorded: shown.lines)
        let after = content(planned: planned, recorded: shown.lines)

        let changes = trackingMapChanges(from: before, to: after)

        XCTAssertEqual(changes, TrackingMapChanges(
            redrawsPlannedRoute: true,
            redrawsTraveledSegment: false,
            redrawsRecordedLines: [],
            removesRecordedLinesFrom: nil
        ))
    }

    func test_themeChanged_recolorsWhatStaysAndRedrawsNoLine() {
        let shown = drawn(walked)
        let before = content(recorded: shown.lines)
        let after = content(recorded: shown.lines, colorScheme: .dark)

        XCTAssertEqual(trackingMapChanges(from: before, to: after), TrackingMapChanges(
            redrawsPlannedRoute: false,
            redrawsTraveledSegment: false,
            redrawsRecordedLines: [],
            removesRecordedLinesFrom: nil,
            recolors: true
        ))
        XCTAssertTrue(trackingMapChanges(from: after, to: before).recolors, "Also back to light")
    }
}

final class TrackingMapLayerTests: XCTestCase {

    func test_theDrawingOrder_isPlannedRouteThenTraveledSegmentThenRecordedLineThenTheMarker() {
        let order = [
            TrackingMapLayer.plannedRoute,
            TrackingMapLayer.traveledSegment,
            TrackingMapLayer.recordedLine,
            TrackingMapLayer.positionMarker
        ]

        XCTAssertEqual(order, order.sorted(), "Lowest is drawn first")
        XCTAssertEqual(Set(order).count, order.count, "Each overlay has its own level")
    }
}
