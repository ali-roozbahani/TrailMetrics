//
//  DetailsMapPlanTests.swift
//  HistoryTests
//
//  What the details map of a saved activity draws (the map itself is not tested).
//

@testable import History
import SharedKit
import XCTest

final class DetailsMapPlanTests: XCTestCase {

    private let planned = [Coordinates(latitude: 52.0, longitude: 13.0), Coordinates(latitude: 52.01, longitude: 13.0)]
    private let beforePause = [
        Coordinates(latitude: 52.0, longitude: 13.0),
        Coordinates(latitude: 52.001, longitude: 13.0),
        Coordinates(latitude: 52.002, longitude: 13.0)
    ]
    private let afterPause = [
        Coordinates(latitude: 52.01, longitude: 13.01),
        Coordinates(latitude: 52.011, longitude: 13.01)
    ]

    func test_detailsMapLines_twoSegments_areTwoLines() {
        let activity = ActivityRecord.fixture(
            id: 1,
            actualPath: beforePause + afterPause,
            actualPathSegmentStarts: [Int32(beforePause.count)]
        )

        XCTAssertEqual(DetailsMapPlan(activity: activity).recordedLines, [beforePause, afterPause])
    }

    func test_detailsMapLines_oldActivity_isOneLine() {
        let activity = ActivityRecord.fixture(id: 1, actualPath: beforePause + afterPause)

        XCTAssertEqual(DetailsMapPlan(activity: activity).recordedLines, [beforePause + afterPause])
    }

    func test_detailsMapLines_onePointSegment_isNoLine() {
        let activity = ActivityRecord.fixture(
            id: 1,
            actualPath: beforePause + [afterPause[0]],
            actualPathSegmentStarts: [Int32(beforePause.count)]
        )

        XCTAssertEqual(DetailsMapPlan(activity: activity).recordedLines, [beforePause])
    }

    func test_detailsMapLines_noRecordedPoint_drawsOnlyThePlanAndFitsIt() {
        let plan = DetailsMapPlan(activity: ActivityRecord.fixture(id: 1, plannedRoutePoints: planned))

        XCTAssertEqual(plan.recordedLines, [])
        XCTAssertEqual(plan.plannedLine, planned)
        XCTAssertEqual(plan.boundsPoints, planned)
        XCTAssertEqual(plan.startPoint, planned[0])
    }

    func test_detailsMapBounds_coverEverySegmentAndThePlan_andStartAtTheFirstRecordedPoint() {
        let activity = ActivityRecord.fixture(
            id: 1,
            plannedRoutePoints: planned,
            actualPath: beforePause + afterPause,
            actualPathSegmentStarts: [Int32(beforePause.count)]
        )
        let plan = DetailsMapPlan(activity: activity)

        XCTAssertEqual(plan.boundsPoints, beforePause + afterPause + planned)
        XCTAssertEqual(plan.startPoint, beforePause[0])
        XCTAssertTrue(plan.fitsCamera)
    }

    func test_detailsMapCamera_isNotFittedToOnePlaceAlone() {
        let onePoint = ActivityRecord.fixture(id: 1, actualPath: [beforePause[0]])
        let standingStill = ActivityRecord.fixture(id: 1, actualPath: [beforePause[0], beforePause[0]])
        let nothing = ActivityRecord.fixture(id: 1)

        for activity in [onePoint, standingStill, nothing] {
            XCTAssertFalse(DetailsMapPlan(activity: activity).fitsCamera)
        }
        XCTAssertEqual(DetailsMapPlan(activity: onePoint).startPoint, beforePause[0])
        XCTAssertNil(DetailsMapPlan(activity: nothing).startPoint)
    }

    func test_legend_isShownOnlyWithAPlannedRoute() {
        let withPlan = ActivityRecord.fixture(id: 1, plannedRoutePoints: planned, actualPath: beforePause)
        let withoutPlan = ActivityRecord.fixture(id: 1, actualPath: beforePause)

        XCTAssertTrue(DetailsMapPlan(activity: withPlan).showsLegend)
        XCTAssertFalse(DetailsMapPlan(activity: withoutPlan).showsLegend)
    }
}
