//
//  RouteViewModelPlanningStepTests.swift
//  RouteTests
//

import Route
import SharedKit
import TestSupport
import XCTest

/// The panel content before a route exists, by waypoint count (design/route/spec.md#route.placing, #route.ready).
@MainActor
final class RouteViewModelPlanningStepTests: XCTestCase {

    func test_activityTypeHint_withoutTypeAndOneOrTwoPoints_isNil() async {
        let viewModel = makeViewModel()
        await waitUntil { viewModel.startPoint != nil }

        viewModel.onMapTapped(RouteFixtures.waypoint(0))
        XCTAssertNil(viewModel.activityTypeHint, "route.placing does not depend on the type (D8)")
        viewModel.onMapTapped(RouteFixtures.waypoint(1))
        XCTAssertNil(viewModel.activityTypeHint, "route.placing does not depend on the type (D8)")
    }

    // MARK: - Planning step

    func test_planningStep_withNoPoint_isEmpty() async {
        let viewModel = makeViewModel()
        await waitUntil { viewModel.startPoint != nil }

        XCTAssertEqual(viewModel.planningStep, .empty)
        viewModel.onActivityTypeSelected(.running)
        XCTAssertEqual(viewModel.planningStep, .empty)
    }

    func test_planningStep_withOneOrTwoPoints_isPlacingWithTheCount_withOrWithoutAType() async {
        let viewModel = makeViewModel()
        await waitUntil { viewModel.startPoint != nil }

        viewModel.onMapTapped(RouteFixtures.waypoint(0))
        XCTAssertEqual(viewModel.planningStep, .placing(pointCount: 1), "no type: route.placing all the same (D8)")
        viewModel.onMapTapped(RouteFixtures.waypoint(1))
        XCTAssertEqual(viewModel.planningStep, .placing(pointCount: 2), "no type: route.placing all the same (D8)")

        viewModel.onActivityTypeSelected(.cycling)
        XCTAssertEqual(viewModel.planningStep, .placing(pointCount: 2))
    }

    func test_planningStep_withThreePoints_isReady_withOrWithoutAType() async {
        let viewModel = makeViewModel()
        await waitUntil { viewModel.startPoint != nil }
        tapWaypoints(3, on: viewModel)

        XCTAssertEqual(viewModel.planningStep, .ready)
        viewModel.onActivityTypeSelected(.walking)
        XCTAssertEqual(viewModel.planningStep, .ready)
    }

    func test_planningStep_removingAPointOfThree_isPlacingAgain() async {
        let viewModel = makeViewModel()
        await waitUntil { viewModel.startPoint != nil }
        tapWaypoints(3, on: viewModel)

        let removed = viewModel.waypoints[1]
        viewModel.onWaypointRemoved(removed)

        XCTAssertEqual(viewModel.planningStep, .placing(pointCount: 2))
    }

    func test_planningStep_afterReset_isEmptyAndTheTypeStays() async {
        let viewModel = makeViewModel()
        await waitUntil { viewModel.startPoint != nil }
        viewModel.onActivityTypeSelected(.cycling)
        tapWaypoints(2, on: viewModel)

        viewModel.onResetClicked()

        XCTAssertEqual(viewModel.planningStep, .empty)
        XCTAssertEqual(viewModel.selectedActivityType, .cycling, "Reset keeps the type (O2)")
    }
}
