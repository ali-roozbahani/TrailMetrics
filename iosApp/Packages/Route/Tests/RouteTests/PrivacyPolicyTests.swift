//
//  PrivacyPolicyTests.swift
//  RouteTests
//

@testable import Route
import TestSupport
import XCTest

final class PrivacyPolicyTests: XCTestCase {

    func test_url_isThePublishedPolicy() {
        XCTAssertEqual(
            PrivacyPolicy.url?.absoluteString,
            "https://ali-roozbahani.github.io/TrailMetrics/privacy-policy.html"
        )
        XCTAssertEqual(PrivacyPolicy.url?.scheme, "https")
    }

    func test_linkLabel_resolvesThroughPackageBundle() {
        LocalizationAssertions.assertResolves(key: "Privacy Policy", to: "Privacy Policy", in: .module)
    }
}
