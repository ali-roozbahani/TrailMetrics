//
//  RouteMapPlanTests.swift
//  RouteTests
//

@testable import Route
import SharedKit
import XCTest

final class RouteMapPlanTests: XCTestCase {

    private func waypoints(_ count: Int) -> [RoutePoint] {
        (0..<count).map { RoutePoint(coordinates: RouteFixtures.waypoint($0), order: Int32($0)) }
    }

    func test_isPlanFitNeeded_onlyForFirstWaypointsArrivingTwoOrMoreAtATime() {
        XCTAssertFalse(isPlanFitNeeded(waypoints: [], planAlreadySeen: false), "no waypoints")
        XCTAssertFalse(isPlanFitNeeded(waypoints: waypoints(1), planAlreadySeen: false), "a tapped first waypoint")
        XCTAssertTrue(isPlanFitNeeded(waypoints: waypoints(2), planAlreadySeen: false), "a restored plan")
        XCTAssertTrue(isPlanFitNeeded(waypoints: waypoints(5), planAlreadySeen: false), "a restored plan")
        XCTAssertFalse(isPlanFitNeeded(waypoints: waypoints(5), planAlreadySeen: true), "after the first waypoints")
    }

    func test_planPoints_areTheStartPointThenTheWaypointsThenTheRoutePoints() {
        let points = planPoints(
            startPoint: RouteFixtures.startPoint,
            waypoints: waypoints(2),
            generatedRoute: RouteFixtures.route
        )

        XCTAssertEqual(
            points,
            [RouteFixtures.startPoint, RouteFixtures.waypoint(0), RouteFixtures.waypoint(1)]
                + RouteFixtures.route.points.map(\.coordinates)
        )
        XCTAssertEqual(planPoints(startPoint: nil, waypoints: [], generatedRoute: nil), [])
    }

    func test_dashedPreviewPath_joinsTheStartPinAndThePointsInOrder() {
        let start = RouteFixtures.startPoint

        XCTAssertEqual(
            dashedPreviewPath(startPoint: start, waypoints: waypoints(1), generatedRoute: nil),
            [start, RouteFixtures.waypoint(0)]
        )
        XCTAssertEqual(
            dashedPreviewPath(startPoint: start, waypoints: waypoints(2), generatedRoute: nil),
            [start, RouteFixtures.waypoint(0), RouteFixtures.waypoint(1)]
        )
    }

    func test_dashedPreviewPath_closesBackToTheStartPinFromThreePoints() {
        let start = RouteFixtures.startPoint

        XCTAssertEqual(
            dashedPreviewPath(startPoint: start, waypoints: waypoints(3), generatedRoute: nil),
            [start, RouteFixtures.waypoint(0), RouteFixtures.waypoint(1), RouteFixtures.waypoint(2), start]
        )
    }

    func test_dashedPreviewPath_isEmptyOnceTheRouteArrivesOrWithNothingToJoin() {
        let start = RouteFixtures.startPoint

        XCTAssertEqual(
            dashedPreviewPath(startPoint: start, waypoints: waypoints(3), generatedRoute: RouteFixtures.route), [],
            "the solid route replaces the preview"
        )
        XCTAssertEqual(dashedPreviewPath(startPoint: start, waypoints: [], generatedRoute: nil), [], "no point")
        XCTAssertEqual(
            dashedPreviewPath(startPoint: nil, waypoints: waypoints(1), generatedRoute: nil), [], "one point only"
        )
    }

    func test_dashedPreviewPath_withoutAStartPinJoinsThePointsOnly() {
        XCTAssertEqual(
            dashedPreviewPath(startPoint: nil, waypoints: waypoints(3), generatedRoute: nil),
            [RouteFixtures.waypoint(0), RouteFixtures.waypoint(1), RouteFixtures.waypoint(2)]
        )
    }

    func test_content_carriesThePreviewPath() {
        let content = RouteMapContent(
            startPoint: RouteFixtures.startPoint, waypoints: waypoints(2), generatedRoute: nil, colorScheme: .light
        )

        XCTAssertEqual(
            content.previewPath, [RouteFixtures.startPoint, RouteFixtures.waypoint(0), RouteFixtures.waypoint(1)]
        )
    }

    func test_waypointNumber_countsFromOneInTheOrderOfThePoints() {
        XCTAssertEqual(waypoints(3).map(waypointNumber), [1, 2, 3])
    }
}
