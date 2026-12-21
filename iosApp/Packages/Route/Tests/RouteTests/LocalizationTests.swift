//
//  LocalizationTests.swift
//  RouteTests
//

@testable import Route
import TestSupport
import XCTest

final class LocalizationTests: XCTestCase {

    func test_catalog_resolvesKeysThroughPackageBundle() {
        LocalizationAssertions.assertResolves(
            key: "map_unavailable_message",
            to: "The map is unavailable because the Google Maps key is not configured. "
                + "Set the key in the build settings.",
            in: .module
        )
        LocalizationAssertions.assertResolves(key: "Generate route", to: "Generate route", in: .module)
        LocalizationAssertions.assertResolves(key: "location_disclosure_title", to: "Location use", in: .module)
    }

    func test_generatingText_resolvesForEveryType() {
        LocalizationAssertions.assertResolves(
            key: "route_generating_running", to: "Generating your running route…", in: .module
        )
        LocalizationAssertions.assertResolves(
            key: "route_generating_cycling", to: "Generating your cycling route…", in: .module
        )
        LocalizationAssertions.assertResolves(
            key: "route_generating_walking", to: "Generating your walking route…", in: .module
        )
    }

    func test_generationErrorBanner_resolvesItsTextsAndTryAgain() {
        LocalizationAssertions.assertResolves(
            key: "route_error_no_connection", to: "No connection. Your points are kept.", in: .module
        )
        LocalizationAssertions.assertResolves(
            key: "route_error_other", to: "The route could not be generated. Your points are kept.", in: .module
        )
        LocalizationAssertions.assertResolves(
            key: "route_error_no_cycling_route", to: "No cycling route found here.", in: .module
        )
        LocalizationAssertions.assertResolves(
            key: "route_error_no_walking_route", to: "No walking route found here.", in: .module
        )
        LocalizationAssertions.assertResolves(key: "Try again", to: "Try again", in: .module)
    }

    func test_locationPermissionBanner_resolvesItsTextSettingsAndStartExplanation() {
        LocalizationAssertions.assertResolves(
            key: "route_error_location_permission_off", to: "Location permission is off.", in: .module
        )
        LocalizationAssertions.assertResolves(key: "Settings", to: "Settings", in: .module)
        LocalizationAssertions.assertResolves(
            key: "route_start_needs_location", to: "Start needs your location.", in: .module
        )
    }

    func test_profileSheet_resolvesItsTitleAndWeightHelper() {
        LocalizationAssertions.assertResolves(key: "Profile and settings", to: "Profile and settings", in: .module)
        LocalizationAssertions.assertResolves(
            key: "Used to estimate calories.", to: "Used to estimate calories.", in: .module
        )
    }

    func test_placingCounter_resolvesForOneAndTwoPoints() {
        XCTAssertEqual(String(localized: "route_points_counter \(1)", bundle: .module), "1 of 3 points")
        XCTAssertEqual(String(localized: "route_points_counter \(2)", bundle: .module), "2 of 3 points")
    }
}
