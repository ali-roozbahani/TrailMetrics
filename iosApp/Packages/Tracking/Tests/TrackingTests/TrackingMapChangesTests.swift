//
//  TrackingMapChangesTests.swift
//  TrackingTests
//
//  What the tracking map redraws when its content changes: only what differs, never the whole map.
//

@testable import Tracking
import SharedKit
import XCTest

final class TrackingMapChangesTests: XCTestCase {

    private let planned = TrackingFixtures.plannedRoutePoints
    private let walked = TrackingFixtures.movingPath
    private let start = TrackingFixtures.startPoint

    private func content(
        planned: [Coordinates]? = nil,
        traveled: [Coordinates] = [],
        recorded: [[Coordinates]] = [],
        marker: Coordinates? = nil
    ) -> TrackingMapContent {
        TrackingMapContent(
            plannedRoutePoints: planned ?? self.planned,
            traveledSegment: traveled,
            recordedLines: recorded,
            marker: marker ?? start
        )
    }

    private let afterResume = [
        Coordinates(latitude: 52.38, longitude: 4.9),
        Coordinates(latitude: 52.381, longitude: 4.9),
        Coordinates(latitude: 52.382, longitude: 4.9)
    ]

    func test_firstContent_drawsWhatThereIsAndPlacesTheMarker() {
        let changes = trackingMapChanges(from: nil, to: content(recorded: [walked]))

        XCTAssertEqual(changes, TrackingMapChanges(
            redrawsPlannedRoute: true,
            redrawsTraveledSegment: false,
            redrawsRecordedLines: [0],
            removesRecordedLinesFrom: nil,
            movesMarker: true
        ))
    }

    func test_sameContent_changesNothing() {
        let shown = content(recorded: [walked])

        let changes = trackingMapChanges(from: shown, to: shown)

        XCTAssertTrue(changes.isEmpty, "Nothing changed, nothing is redrawn: \(changes)")
    }

    func test_oneMoreRecordedPoint_redrawsOnlyTheRecordedLineAndMovesTheMarker() {
        let before = content(recorded: [Array(walked.prefix(2))], marker: walked[1])
        let after = content(recorded: [walked], marker: walked[2])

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
        let before = content(recorded: [walked], marker: walked[1])
        let after = content(recorded: [walked], marker: walked[2])

        let changes = trackingMapChanges(from: before, to: after)

        XCTAssertEqual(changes, TrackingMapChanges(
            redrawsPlannedRoute: false,
            redrawsTraveledSegment: false,
            redrawsRecordedLines: [],
            removesRecordedLinesFrom: nil,
            movesMarker: true
        ))
    }

    func test_theRecordedLineStartsWhileTheTraveledSegmentWasShown_replacesBoth() {
        let traveled = Array(planned.prefix(2))
        let before = content(traveled: traveled, recorded: [])
        let after = content(traveled: traveled, recorded: [Array(walked.prefix(2))])

        let changes = trackingMapChanges(from: before, to: after)

        XCTAssertTrue(changes.redrawsTraveledSegment, "The segment is dropped once the recorded line is drawn")
        XCTAssertEqual(changes.redrawsRecordedLines, [0])
        XCTAssertFalse(changes.redrawsPlannedRoute)
    }

    func test_aNewSegment_addsOneLineAndRedrawsNoClosedSegment() {
        let before = content(recorded: [walked], marker: walked[2])
        let after = content(recorded: [walked, Array(afterResume.prefix(2))], marker: afterResume[1])

        let changes = trackingMapChanges(from: before, to: after)

        XCTAssertEqual(changes.redrawsRecordedLines, [1], "Only the new segment's line is added")
        XCTAssertNil(changes.removesRecordedLinesFrom)
    }

    func test_aFixOnTheLastSegment_redrawsOnlyIt() {
        let before = content(recorded: [walked, Array(afterResume.prefix(2))], marker: afterResume[1])
        let after = content(recorded: [walked, afterResume], marker: afterResume[2])

        let changes = trackingMapChanges(from: before, to: after)

        XCTAssertEqual(changes.redrawsRecordedLines, [1], "The closed segment's line is not drawn again")
        XCTAssertNil(changes.removesRecordedLinesFrom)
    }

    func test_aNewSessionWithFewerSegments_removesTheLinesItNoLongerHas() {
        let before = content(recorded: [walked, afterResume])
        let after = content(recorded: [])

        let changes = trackingMapChanges(from: before, to: after)

        XCTAssertEqual(changes.redrawsRecordedLines, [])
        XCTAssertEqual(changes.removesRecordedLinesFrom, 0)
    }

    func test_aPlannedRouteThatArrivesLater_redrawsOnlyThePlannedRoute() {
        let before = content(planned: [], recorded: [walked])
        let after = content(planned: planned, recorded: [walked])

        let changes = trackingMapChanges(from: before, to: after)

        XCTAssertEqual(changes, TrackingMapChanges(
            redrawsPlannedRoute: true,
            redrawsTraveledSegment: false,
            redrawsRecordedLines: [],
            removesRecordedLinesFrom: nil,
            movesMarker: false
        ))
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
