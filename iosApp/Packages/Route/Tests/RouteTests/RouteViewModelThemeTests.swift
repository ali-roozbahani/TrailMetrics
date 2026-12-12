//
//  RouteViewModelThemeTests.swift
//  RouteTests
//
//  The theme choice of the profile sheet: what a tap stores and shows, and what a failed write leaves.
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

    func test_themeMode_isTheStoredOne_andSystemBeforeItIsRead() {
        XCTAssertEqual(makeViewModel(themeModeRepository: themes).themeMode, .light)
        XCTAssertEqual(makeViewModel(themeModeRepository: FakeThemeModeRepository(mode: nil)).themeMode, .system)
    }

    func test_selectTheme_storesItAtOnce_showsIt_andLeavesTheWeight() async {
        let viewModel = await makeLoadedViewModel()

        viewModel.onThemeModeSelected(.dark)

        await waitUntil { viewModel.themeMode == .dark }
        XCTAssertEqual(themes.savedModes, [.dark])
        XCTAssertTrue(profiles.savedProfiles.isEmpty)
        XCTAssertEqual(viewModel.userProfile, UserProfile(weightKg: 70))
    }

    func test_selectTheme_isNotShownBeforeItIsStored() async {
        let viewModel = await makeLoadedViewModel()
        themes.holdWrites()

        viewModel.onThemeModeSelected(.dark)
        await waitUntil { themes.heldWriteCount == 1 }
        XCTAssertEqual(viewModel.themeMode, .light)

        themes.releaseWrites()
        await waitUntil { viewModel.themeMode == .dark }
    }

    func test_selectTwoThemesQuickly_endsWithTheLaterOneStoredAndShown() async {
        let viewModel = await makeLoadedViewModel()
        themes.holdWrites()

        viewModel.onThemeModeSelected(.system)
        viewModel.onThemeModeSelected(.dark)
        await waitUntil { themes.heldWriteCount == 1 }
        themes.releaseWrites()

        await waitUntil { themes.savedModes.count == 2 && viewModel.themeMode == .dark }
        XCTAssertEqual(themes.savedModes, [.system, .dark])
    }

    func test_saveWeight_doesNotWriteTheTheme() async {
        let viewModel = await makeLoadedViewModel()

        viewModel.saveUserProfile(weightKg: 82.5)

        await waitUntil { viewModel.userProfile == UserProfile(weightKg: 82.5) }
        XCTAssertTrue(themes.savedModes.isEmpty)
    }

    func test_themeWriteFails_publishesTheErrorForTheSheet_andLeavesTheTheme() async {
        let viewModel = await makeLoadedViewModel()
        let recorder = EventRecorder(viewModel.makeEventsStream())
        defer { recorder.stop() }
        themes.setFailing(true)

        viewModel.onThemeModeSelected(.dark)

        await waitUntil { viewModel.themeModeError != nil }
        XCTAssertTrue(viewModel.themeModeError is RouteUiErrorGeneral)
        XCTAssertEqual(viewModel.themeMode, .light)
        XCTAssertTrue(recorder.events.isEmpty, "The alert would be behind the open sheet")
    }

    func test_themeError_isClearedByTheNextChoice() async {
        let viewModel = await makeLoadedViewModel()
        themes.setFailing(true)
        viewModel.onThemeModeSelected(.dark)
        await waitUntil { viewModel.themeModeError != nil }
        themes.setFailing(false)

        viewModel.onThemeModeSelected(.dark)

        XCTAssertNil(viewModel.themeModeError, "The error stays while the next choice is being stored")
        await waitUntil { viewModel.themeMode == .dark }
        XCTAssertNil(viewModel.themeModeError)
    }

    func test_themeError_isClearedWhenTheSheetIsClosed() async {
        let viewModel = await makeLoadedViewModel()
        themes.setFailing(true)
        viewModel.onThemeModeSelected(.dark)
        await waitUntil { viewModel.themeModeError != nil }

        viewModel.onProfileSheetClosed()

        XCTAssertNil(viewModel.themeModeError)
    }

    func test_saveWeight_writeFails_showsTheErrorAndLeavesTheProfile() async {
        let viewModel = await makeLoadedViewModel()
        let recorder = EventRecorder(viewModel.makeEventsStream())
        defer { recorder.stop() }
        profiles.setFailing(true)

        viewModel.saveUserProfile(weightKg: 82.5)

        await waitUntil { !recorder.events.isEmpty }
        XCTAssertEqual(recorder.events.count, 1)
        XCTAssertTrue(recorder.events.first?.shownError is RouteUiErrorGeneral)
        XCTAssertNil(viewModel.themeModeError)
        XCTAssertEqual(viewModel.userProfile, UserProfile(weightKg: 70))
    }
}
