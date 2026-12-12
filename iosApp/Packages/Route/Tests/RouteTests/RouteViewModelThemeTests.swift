//
//  RouteViewModelThemeTests.swift
//  RouteTests
//
//  The theme choice of the profile sheet: what Save stores and what a failed write leaves.
//

import Route
import SharedKit
import TestSupport
import XCTest

@MainActor
final class RouteViewModelThemeTests: XCTestCase {

    private let profiles = FakeUserProfileRepository(profile: UserProfile(weightKg: 70))
    private let themes = FakeThemeModeRepository(mode: .light)

    private func makeLoadedViewModel() async -> RouteViewModel {
        let viewModel = makeViewModel(userProfileRepository: profiles, themeModeRepository: themes)
        await waitUntil { viewModel.userProfile != nil }
        return viewModel
    }

    func test_savedThemeMode_isTheStoredOne_andSystemBeforeItIsRead() {
        XCTAssertEqual(makeViewModel(themeModeRepository: themes).savedThemeMode, .light)
        XCTAssertEqual(
            makeViewModel(themeModeRepository: FakeThemeModeRepository(mode: nil)).savedThemeMode, .system
        )
    }

    func test_save_themeAlone_storesItAndLeavesTheWeight() async {
        let viewModel = await makeLoadedViewModel()

        viewModel.saveUserProfile(weightKg: nil, themeMode: .dark)

        await waitUntil { viewModel.savedThemeMode == .dark }
        XCTAssertEqual(themes.savedModes, [.dark])
        XCTAssertTrue(profiles.savedProfiles.isEmpty)
        XCTAssertEqual(viewModel.userProfile, UserProfile(weightKg: 70))
    }

    func test_save_weightAndTheme_storesBoth() async {
        let viewModel = await makeLoadedViewModel()

        viewModel.saveUserProfile(weightKg: 82.5, themeMode: .dark)

        await waitUntil { viewModel.savedThemeMode == .dark }
        XCTAssertEqual(profiles.savedProfiles, [UserProfile(weightKg: 82.5)])
        XCTAssertEqual(themes.savedModes, [.dark])
    }

    func test_save_weightAlone_doesNotWriteTheTheme() async {
        let viewModel = await makeLoadedViewModel()

        viewModel.saveUserProfile(weightKg: 82.5, themeMode: nil)

        await waitUntil { viewModel.userProfile == UserProfile(weightKg: 82.5) }
        XCTAssertTrue(themes.savedModes.isEmpty)
    }

    func test_save_themeWriteFails_showsTheErrorAndLeavesTheTheme() async {
        let viewModel = await makeLoadedViewModel()
        let recorder = EventRecorder(viewModel.makeEventsStream())
        defer { recorder.stop() }
        themes.setFailing(true)

        viewModel.saveUserProfile(weightKg: nil, themeMode: .dark)

        await waitUntil { !recorder.events.isEmpty }
        XCTAssertEqual(recorder.events.count, 1)
        XCTAssertTrue(recorder.events.first?.shownError is RouteUiErrorGeneral)
        XCTAssertEqual(viewModel.savedThemeMode, .light)
    }

    func test_save_weightWriteFails_showsTheErrorAndLeavesTheTheme() async {
        let viewModel = await makeLoadedViewModel()
        let recorder = EventRecorder(viewModel.makeEventsStream())
        defer { recorder.stop() }
        profiles.setFailing(true)

        viewModel.saveUserProfile(weightKg: 82.5, themeMode: .dark)

        await waitUntil { !recorder.events.isEmpty }
        XCTAssertEqual(recorder.events.count, 1)
        XCTAssertTrue(themes.savedModes.isEmpty, "The theme is not written after a failed weight")
        XCTAssertEqual(viewModel.savedThemeMode, .light)
        XCTAssertEqual(viewModel.userProfile, UserProfile(weightKg: 70))
    }
}
