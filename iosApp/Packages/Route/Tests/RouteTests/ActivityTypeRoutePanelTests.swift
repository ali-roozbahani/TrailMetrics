//
//  ActivityTypeRoutePanelTests.swift
//  RouteTests
//

@testable import Route
import SharedKit
import SwiftUI
import XCTest

final class ActivityTypeRoutePanelTests: XCTestCase {

    func test_typeSelector_namesAndIconsEveryType() {
        XCTAssertEqual(ActivityType.allCases.map(\.displayName), ["Running", "Cycling", "Walking"])
        XCTAssertEqual(ActivityType.allCases.map(\.symbolName), ["figure.run", "bicycle", "figure.walk"])
    }

    func test_generatingRouteText_isTheTypesKey() {
        XCTAssertEqual(ActivityType.running.generatingRouteText, Text("route_generating_running", bundle: .module))
        XCTAssertEqual(ActivityType.cycling.generatingRouteText, Text("route_generating_cycling", bundle: .module))
        XCTAssertEqual(ActivityType.walking.generatingRouteText, Text("route_generating_walking", bundle: .module))
        XCTAssertNotEqual(ActivityType.running.generatingRouteText, ActivityType.walking.generatingRouteText)
    }

    func test_hintText_isTheHintsKey() {
        XCTAssertEqual(
            ActivityTypeHint.chooseToStart.text, Text("Choose an activity type to start.", bundle: .module)
        )
        XCTAssertEqual(ActivityTypeHint.chooseFirst.text, Text("Choose an activity type first.", bundle: .module))
    }

    func test_bannerText_isTheErrorsKey() {
        XCTAssertEqual(RouteGenerationError.noConnection.bannerText, Text("route_error_no_connection", bundle: .module))
        XCTAssertEqual(RouteGenerationError.other.bannerText, Text("route_error_other", bundle: .module))
        XCTAssertEqual(
            RouteGenerationError.noCyclingRoute.bannerText, Text("route_error_no_cycling_route", bundle: .module)
        )
        XCTAssertEqual(
            RouteGenerationError.noWalkingRoute.bannerText, Text("route_error_no_walking_route", bundle: .module)
        )
    }
}
