//
//  LocationDisclosureTextTests.swift
//  RouteTests
//

@testable import Route
import XCTest

final class LocationDisclosureTextTests: XCTestCase {

    func test_disclosure_namesEveryUseOfTheLocation() {
        let text = Bundle.module.localizedString(forKey: "location_disclosure_text", value: nil, table: nil)

        for use in [
            "record your route, distance and speed",
            "put the start of a planned route where you are",
            "check how far you are from a route you repeat"
        ] {
            XCTAssertTrue(text.contains(use), "The disclosure does not name: \(use)")
        }
    }
}
