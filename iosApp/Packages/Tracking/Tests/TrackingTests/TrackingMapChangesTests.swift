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
    private let start = TrackingFixtures.startPoint

    private func content(
        planned: [Coordinates]? = nil,
        traveled: [Coordinates] = [],
        recorded: [PathLine] = [],
        marker: Coordinates? = nil,
        markerMode: MapViewMode = .twoD,
        heading: Double? = nil,
        colorScheme: ColorScheme = .light
    ) -> TrackingMapContent {
        TrackingMapContent(
            plannedRoutePoints: planned ?? self.planned,
            traveledSegment: traveled,
            recordedLines: recorded,
            marker: marker ?? start,
            markerMode: markerMode,
            heading: heading,
            colorScheme: colorScheme
        )
    }

    /// The lines `domain` gives for `path` cut at `starts`, reusing the lines of `previous` as the ViewModel does.
    private func lines(_ path: [Coordinates], starts: [Int32] = [], previous: [PathLine] = []) -> [PathLine] {
        TrackingFixtures.metrics(path: path, segmentStarts: starts).pathLines(previous: previous)
    }

    private let afterResume = [
        Coordinates(latitude: 52.38, longitude: 4.9),
        Coordinates(latitude: 52.381, longitude: 4.9),
        Coordinates(latitude: 52.382, longitude: 4.9)
    ]

    func test_firstContent_drawsWhatThereIsAndPlacesTheMarker() {
        let changes = trackingMapChanges(from: nil, to: content(recorded: lines(walked)))

        XCTAssertEqual(changes, TrackingMapChanges(
            redrawsPlannedRoute: true,
            redrawsTraveledSegment: false,
            redrawsRecordedLines: [0],
            removesRecordedLinesFrom: nil,
            movesMarker: true
        ))
    }

    func test_sameContent_changesNothing() {
        let shown = content(recorded: lines(walked))

        let changes = trackingMapChanges(from: shown, to: shown)

        XCTAssertTrue(changes.isEmpty, "Nothing changed, nothing is redrawn: \(changes)")
    }

    func test_oneMoreRecordedPoint_redrawsOnlyTheRecordedLineAndMovesTheMarker() {
        let shownLines = lines(Array(walked.prefix(2)))
        let before = content(recorded: shownLines, marker: walked[1])
        let after = content(recorded: lines(walked, previous: shownLines), marker: walked[2])

        let changes = trackingMapChanges(from: before, to: after)

        XCTAssertEqual(changes, TrackingMapChanges(
            redrawsPlannedRoute: false,
            redrawsTraveledSegment: false,
            redrawsRecordedLines: [0],
            removesRecordedLinesFrom: nil,
            movesMarker: true
        ))
    }

    func test_locationMovesWithTheSamePath_onlyMovesTheMarker() {
        let shownLines = lines(walked)
        let before = content(recorded: shownLines, marker: walked[1])
        let after = content(recorded: lines(walked, previous: shownLines), marker: walked[2])

        let changes = trackingMapChanges(from: before, to: after)

        XCTAssertEqual(changes, TrackingMapChanges(
            redrawsPlannedRoute: false,
            redrawsTraveledSegment: false,
            redrawsRecordedLines: [],
            removesRecordedLinesFrom: nil,
            movesMarker: true
        ))
    }

    func test_theMarker_comesWithTheFirstFix_andGoesWithTheSession() {
        var waiting = content()
        waiting.marker = nil

        XCTAssertFalse(trackingMapChanges(from: nil, to: waiting).movesMarker)
        XCTAssertTrue(trackingMapChanges(from: waiting, to: waiting).isEmpty)
        XCTAssertTrue(trackingMapChanges(from: waiting, to: content()).movesMarker)
        XCTAssertTrue(trackingMapChanges(from: content(), to: waiting).movesMarker)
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
        let shownLines = lines(walked)
        let before = content(recorded: shownLines, marker: walked[2])
        let after = content(
            recorded: lines(walked + afterResume.prefix(2), starts: starts, previous: shownLines),
            marker: afterResume[1]
        )

        let changes = trackingMapChanges(from: before, to: after)

        XCTAssertEqual(changes.redrawsRecordedLines, [1], "Only the new segment's line is added")
        XCTAssertNil(changes.removesRecordedLinesFrom)
    }

    func test_aFixOnTheLastSegment_redrawsOnlyIt() {
        let starts = [Int32(walked.count)]
        let shownLines = lines(walked + afterResume.prefix(2), starts: starts)
        let before = content(recorded: shownLines, marker: afterResume[1])
        let after = content(
            recorded: lines(walked + afterResume, starts: starts, previous: shownLines),
            marker: afterResume[2]
        )

        let changes = trackingMapChanges(from: before, to: after)

        XCTAssertEqual(changes.redrawsRecordedLines, [1], "The closed segment's line is not drawn again")
        XCTAssertNil(changes.removesRecordedLinesFrom)
    }

    func test_aFixOnAPathLongerThanOneLine_redrawsOnlyTheLastLine() {
        // More points than one line holds (256): the path is drawn as two lines.
        let long = (0..<300).map { Coordinates(latitude: 52.0 + Double($0) * 0.0001, longitude: 4.9) }
        let shownLines = lines(long)
        let before = content(recorded: shownLines)
        let after = content(recorded: lines(long + [Coordinates(latitude: 53.0, longitude: 4.9)], previous: shownLines))

        let changes = trackingMapChanges(from: before, to: after)

        XCTAssertEqual(shownLines.count, 2)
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
        let shownLines = lines(walked)
        let before = content(planned: [], recorded: shownLines)
        let after = content(planned: planned, recorded: shownLines)

        let changes = trackingMapChanges(from: before, to: after)

        XCTAssertEqual(changes, TrackingMapChanges(
            redrawsPlannedRoute: true,
            redrawsTraveledSegment: false,
            redrawsRecordedLines: [],
            removesRecordedLinesFrom: nil,
            movesMarker: false
        ))
    }

    func test_theOtherView_orAnotherHeading_turnsOnlyTheMarker() {
        let shownLines = lines(walked)
        let before = content(recorded: shownLines)
        let arrow = content(recorded: shownLines, markerMode: .threeD)
        let turned = content(recorded: shownLines, markerMode: .threeD, heading: 90)

        for (old, new) in [(before, arrow), (arrow, turned), (turned, before)] {
            let changes = trackingMapChanges(from: old, to: new)

            XCTAssertEqual(changes, TrackingMapChanges(
                redrawsPlannedRoute: false,
                redrawsTraveledSegment: false,
                redrawsRecordedLines: [],
                removesRecordedLinesFrom: nil,
                movesMarker: false,
                turnsMarker: true
            ))
            XCTAssertFalse(changes.isEmpty)
        }
    }

    func test_themeChanged_recolorsWhatStaysAndRedrawsNoLine() {
        let shownLines = lines(walked)
        let before = content(recorded: shownLines)
        let after = content(recorded: shownLines, colorScheme: .dark)

        XCTAssertEqual(trackingMapChanges(from: before, to: after), TrackingMapChanges(
            redrawsPlannedRoute: false,
            redrawsTraveledSegment: false,
            redrawsRecordedLines: [],
            removesRecordedLinesFrom: nil,
            movesMarker: false,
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
