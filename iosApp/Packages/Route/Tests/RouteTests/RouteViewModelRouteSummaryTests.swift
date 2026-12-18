//
//  RouteViewModelRouteSummaryTests.swift
//  RouteTests
//
//  The texts of the routed panel (design/route/spec.md#route.routed): the route's distance in the locale's unit, the
//  estimated time from the shared rule (epic route-redesign D1) and its label with the chosen type.
//

import Foundation
import Route
import SharedKit
import TestSupport
import XCTest

@MainActor
final class RouteViewModelRouteSummaryTests: XCTestCase {

    /// 4.2 km: 25 min running (10 km/h), 50 min walking (5 km/h), 14 min cycling (18 km/h).
    private static let route = Route(points: RouteFixtures.route.points, distanceMeters: 4_200)
    private let metric = Locale(identifier: "en_IE")
    private let imperial = Locale(identifier: "en_US")

    func test_routeSummary_withRunningRoute_showsDistanceTimeAndLabel() async throws {
        let viewModel = await makeViewModelWithRoute(activityType: .running)

        let summary = try XCTUnwrap(viewModel.routeSummary)

        XCTAssertEqual(summary.distanceText(locale: metric), "4.2 km")
        XCTAssertEqual(summary.estimatedTimeText(locale: metric), "≈ 25 min")
        XCTAssertEqual(summary.estimatedTimeLabel(locale: metric), "Estimated time · running")
    }

    func test_routeSummary_followsTheChosenType() async throws {
        let walking = await makeViewModelWithRoute(activityType: .walking)
        let cycling = await makeViewModelWithRoute(activityType: .cycling)

        let walkingSummary = try XCTUnwrap(walking.routeSummary)
        let cyclingSummary = try XCTUnwrap(cycling.routeSummary)

        XCTAssertEqual(walkingSummary.estimatedTimeText(locale: metric), "≈ 50 min")
        XCTAssertEqual(walkingSummary.estimatedTimeLabel(locale: metric), "Estimated time · walking")
        XCTAssertEqual(cyclingSummary.estimatedTimeText(locale: metric), "≈ 14 min")
        XCTAssertEqual(cyclingSummary.estimatedTimeLabel(locale: metric), "Estimated time · cycling")
    }

    func test_routeSummary_distanceFollowsTheLocalesUnit() async throws {
        let viewModel = await makeViewModelWithRoute(activityType: .running)

        let summary = try XCTUnwrap(viewModel.routeSummary)

        XCTAssertEqual(summary.distanceText(locale: imperial), "2.6 mi")
    }

    func test_routeSummary_shortRoute_keepsOneDecimalInTheLocalesUnit() async throws {
        let shortRoute = Route(points: RouteFixtures.route.points, distanceMeters: 800)
        let viewModel = await makeViewModelWithRoute(activityType: .running, route: shortRoute)

        let summary = try XCTUnwrap(viewModel.routeSummary)

        XCTAssertEqual(summary.distanceText(locale: metric), "0.8 km")
        XCTAssertEqual(summary.distanceText(locale: imperial), "0.5 mi")
    }

    func test_routeSummary_withoutRoute_isNil() async {
        let viewModel = makeViewModel(directionsRepository: FakeDirectionsRepository(route: Self.route))
        await waitUntil { viewModel.startPoint != nil }
        viewModel.onActivityTypeSelected(.running)
        tapWaypoints(3, on: viewModel)

        XCTAssertNil(viewModel.routeSummary)
    }

    func test_routeSummary_afterReset_isNil() async {
        let viewModel = await makeViewModelWithRoute(activityType: .running)

        viewModel.onResetClicked()

        XCTAssertNil(viewModel.routeSummary)
    }

    private func makeViewModelWithRoute(
        activityType: ActivityType,
        route: Route = RouteViewModelRouteSummaryTests.route
    ) async -> RouteViewModel {
        let viewModel = makeViewModel(directionsRepository: FakeDirectionsRepository(route: route))
        await waitUntil { viewModel.startPoint != nil }
        viewModel.onActivityTypeSelected(activityType)
        tapWaypoints(3, on: viewModel)
        viewModel.onGenerateRouteClicked()
        await waitUntil { viewModel.generatedRoute != nil }
        return viewModel
    }
}
