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

    private func plan(_ path: [Coordinates], seen: Bool = false, isRecording: Bool = true) -> CameraPlan {
        cameraPlan(for: path, pathAlreadySeen: seen, isRecording: isRecording)
    }

    func test_cameraPlan_withNoPoint_doesNothing() {
        XCTAssertEqual(plan([]), .none)
        XCTAssertEqual(plan([], seen: true), .none)
    }

    func test_cameraPlan_restoredPathAsTheFirstPath_fitsOnce() {
        XCTAssertEqual(plan(points, isRecording: false), .fitPath)
        XCTAssertEqual(plan(points, seen: true, isRecording: false), .followLastPoint)
    }

    func test_cameraPlan_liveSessionStartingWithOnePoint_followsTheLastPoint() {
        XCTAssertEqual(plan([points[0]]), .followLastPoint)
    }

    /// The first fix can come before the view's first update.
    func test_cameraPlan_liveSessionFirstSeenWithSeveralPoints_followsTheLastPoint() {
        XCTAssertEqual(plan(Array(points.prefix(2))), .followLastPoint)
        XCTAssertEqual(plan(points), .followLastPoint)
    }

    func test_cameraPlan_everyLaterChangeOfALiveSession_followsTheLastPoint() {
        XCTAssertEqual(plan(Array(points.prefix(2)), seen: true), .followLastPoint)
        XCTAssertEqual(plan(points, seen: true), .followLastPoint)
    }

    // MARK: - The marker

    /// The first point of a path is where the session was started, not a fix (`domain`'s `isWaitingForFirstFix`).
    func test_theMarker_isAtTheLastFix_andThereIsNoneBeforeTheFirst() {
        XCTAssertNil(trackingMarkerLocation(on: []))
        XCTAssertNil(trackingMarkerLocation(on: [points[0]]))
        XCTAssertEqual(trackingMarkerLocation(on: Array(points.prefix(2))), points[1])
        XCTAssertEqual(trackingMarkerLocation(on: points), points[2])
    }

    // MARK: - The free part of the map

    func test_mapPadding_isWhatTheCardAndTheControlsCover_withAGapUnderTheLogo() {
        let padding = trackingMapPadding(mapEdges: 0...874, topMaxY: 168, controlsMinY: 794)

        XCTAssertEqual(padding, UIEdgeInsets(top: 168, left: 0, bottom: 88, right: 0))
    }

    func test_mapPadding_isMeasuredFromTheMapsOwnEdges() {
        let padding = trackingMapPadding(mapEdges: 10...810, topMaxY: 110, controlsMinY: 710)

        XCTAssertEqual(padding, UIEdgeInsets(top: 100, left: 0, bottom: 108, right: 0))
    }

    func test_mapPadding_whenTheTopReachesTheControls_stillKeepsTheLogoAboveThem() {
        let padding = trackingMapPadding(mapEdges: 0...667, topMaxY: 420, controlsMinY: 400)

        XCTAssertEqual(padding, UIEdgeInsets(top: 400, left: 0, bottom: 275, right: 0))
    }

    func test_mapPadding_isZeroUntilTheScreenIsLaidOut() {
        XCTAssertEqual(trackingMapPadding(mapEdges: 0...0, topMaxY: 0, controlsMinY: 0), .zero)
        XCTAssertEqual(trackingMapPadding(mapEdges: 0...874, topMaxY: 168, controlsMinY: 0), .zero)
        XCTAssertEqual(trackingMapPadding(mapEdges: 0...0, topMaxY: 168, controlsMinY: 794), .zero)
    }

    func test_fitMargin_is64_andLessWhereLittleOfTheMapIsFree() {
        let phone = CGSize(width: 402, height: 874)
        let usual = UIEdgeInsets(top: 168, left: 0, bottom: 88, right: 0)
        let largeText = UIEdgeInsets(top: 474, left: 0, bottom: 300, right: 0)

        XCTAssertEqual(trackingFitMargin(mapSize: phone, padding: usual), 64)
        XCTAssertEqual(trackingFitMargin(mapSize: phone, padding: largeText), 25)
        XCTAssertEqual(trackingFitMargin(mapSize: .zero, padding: usual), 0)
    }
}
