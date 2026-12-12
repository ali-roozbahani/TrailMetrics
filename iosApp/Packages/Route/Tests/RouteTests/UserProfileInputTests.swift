//
//  UserProfileInputTests.swift
//  RouteTests
//
//  When the profile sheet's Save is enabled and what it saves.
//

@testable import Route
import XCTest

final class UserProfileInputTests: XCTestCase {

    func test_aValidWeight_canBeSaved() {
        let input = UserProfileInput(weightText: "72.5")

        XCTAssertTrue(input.canSave)
        XCTAssertEqual(input.weightKg, 72.5)
    }

    func test_anEmptyWeight_blocksSave() {
        XCTAssertFalse(UserProfileInput().canSave)
        XCTAssertNil(UserProfileInput().weightKg)
    }

    func test_anInvalidWeight_blocksSave() {
        for weight in ["0", "-5", "abc", " "] {
            XCTAssertFalse(UserProfileInput(weightText: weight).canSave, "'\(weight)'")
            XCTAssertNil(UserProfileInput(weightText: weight).weightKg, "'\(weight)'")
        }
    }
}
