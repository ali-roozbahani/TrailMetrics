//
//  UserProfileInputTests.swift
//  RouteTests
//
//  When the profile sheet's Save is enabled and what it saves.
//

@testable import Route
import SharedKit
import XCTest

final class UserProfileInputTests: XCTestCase {

    private func input(weight: String, saved: ThemeMode = .system, chosen: ThemeMode? = nil) -> UserProfileInput {
        var input = UserProfileInput(savedThemeMode: saved)
        input.weightText = weight
        if let chosen { input.themeMode = chosen }
        return input
    }

    func test_theSavedThemeIsSelectedAtFirst() {
        XCTAssertEqual(UserProfileInput(savedThemeMode: .dark).themeMode, .dark)
    }

    func test_aValidWeight_canBeSaved_withAndWithoutAThemeChange() {
        let weightAlone = input(weight: "72.5")
        XCTAssertTrue(weightAlone.canSave)
        XCTAssertEqual(weightAlone.weightKg, 72.5)
        XCTAssertNil(weightAlone.changedThemeMode)

        let both = input(weight: "72.5", chosen: .dark)
        XCTAssertTrue(both.canSave)
        XCTAssertEqual(both.changedThemeMode, .dark)
    }

    func test_anEmptyWeight_canBeSavedOnlyWithAChangedTheme() {
        XCTAssertFalse(input(weight: "").canSave)

        let themeAlone = input(weight: "", saved: .dark, chosen: .system)
        XCTAssertTrue(themeAlone.canSave)
        XCTAssertNil(themeAlone.weightKg)
        XCTAssertEqual(themeAlone.changedThemeMode, .system)
    }

    func test_aThemeChosenAndChosenBack_isNoChange() {
        var input = input(weight: "", saved: .light, chosen: .dark)
        input.themeMode = .light

        XCTAssertNil(input.changedThemeMode)
        XCTAssertFalse(input.canSave)
    }

    func test_anInvalidWeight_blocksSave_alsoWithAChangedTheme() {
        for weight in ["0", "-5", "abc", " "] {
            XCTAssertFalse(input(weight: weight).canSave, "'\(weight)'")
            XCTAssertFalse(input(weight: weight, chosen: .dark).canSave, "'\(weight)' with a changed theme")
            XCTAssertNil(input(weight: weight).weightKg, "'\(weight)'")
        }
    }
}
