//
//  TrackingMapPlanTests.swift
//  TrackingTests
//
//  Which recorded points the map draws and what the camera does (the map itself is not tested).
//

import SharedKit
@testable import Tracking
import XCTest

final class TrackingMapPlanTests: XCTestCase {

    private let points = TrackingFixtures.movingPath

    // MARK: - Recorded lines

    func test_recordedLines_withNoPoint_drawNothing() {
        XCTAssertEqual(TrackingFixtures.metrics(path: []).pathSegmentsToDraw, [])
    }

    func test_recordedLines_withOnePoint_drawNothing() {
        XCTAssertEqual(TrackingFixtures.metrics(path: [points[0]]).pathSegmentsToDraw, [])
    }

    func test_recordedLines_withOneSegment_areOneLineOfAllItsPoints() {
        XCTAssertEqual(TrackingFixtures.metrics(path: points).pathSegmentsToDraw, [points])
    }

    func test_recordedLines_withTwoSegments_areTwoLinesAndNothingBetweenThem() {
        let afterResume = [Coordinates(latitude: 52.38, longitude: 4.9), Coordinates(latitude: 52.381, longitude: 4.9)]
        let metrics = TrackingFixtures.metrics(path: points + afterResume, segmentStarts: [Int32(points.count)])

        XCTAssertEqual(metrics.pathSegmentsToDraw, [points, afterResume])
    }

    func test_recordedLines_withAOnePointSegment_drawOnlyTheOthers() {
        let afterResume = Coordinates(latitude: 52.38, longitude: 4.9)
        let metrics = TrackingFixtures.metrics(path: points + [afterResume], segmentStarts: [Int32(points.count)])

        XCTAssertEqual(metrics.pathSegmentsToDraw, [points])
    }

    // MARK: - Traveled segment

    func test_traveledSegmentToDraw_withNoRecordedLine_drawsTheSegment() {
        XCTAssertEqual(traveledSegmentToDraw(points, recordedLines: []), points)
    }

    func test_traveledSegmentToDraw_withARecordedLine_drawsNothing() {
        let lines = TrackingFixtures.metrics(path: Array(points.prefix(2))).pathLines(previous: [])

        XCTAssertEqual(traveledSegmentToDraw(points, recordedLines: lines), [])
    }

    func test_traveledSegmentToDraw_withoutASegment_drawsNothing() {
        XCTAssertEqual(traveledSegmentToDraw([], recordedLines: []), [])
        let lines = TrackingFixtures.metrics(path: points).pathLines(previous: [])
        XCTAssertEqual(traveledSegmentToDraw([], recordedLines: lines), [])
    }

    // MARK: - Camera

    func test_cameraPlan_withNoPoint_doesNothing() {
        XCTAssertEqual(cameraPlan(for: [], pathAlreadySeen: false), .none)
        XCTAssertEqual(cameraPlan(for: [], pathAlreadySeen: true), .none)
    }

    func test_cameraPlan_restoredPathAsTheFirstPath_fitsOnce() {
        XCTAssertEqual(cameraPlan(for: points, pathAlreadySeen: false), .fitPath)
        XCTAssertEqual(cameraPlan(for: points, pathAlreadySeen: true), .followLastPoint)
    }

    func test_cameraPlan_liveSessionStartingWithOnePoint_followsTheLastPoint() {
        XCTAssertEqual(cameraPlan(for: [points[0]], pathAlreadySeen: false), .followLastPoint)
    }

    func test_cameraPlan_everyLaterChangeOfALiveSession_followsTheLastPoint() {
        XCTAssertEqual(cameraPlan(for: Array(points.prefix(2)), pathAlreadySeen: true), .followLastPoint)
        XCTAssertEqual(cameraPlan(for: points, pathAlreadySeen: true), .followLastPoint)
    }
}
