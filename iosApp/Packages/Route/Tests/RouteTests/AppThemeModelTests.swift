//
//  AppThemeModelTests.swift
//  RouteTests
//

@testable import Route
import SharedKit
import TestSupport
import XCTest

@MainActor
final class AppThemeModelTests: XCTestCase {

    private let (modes, gate) = AsyncStream.makeStream(of: ThemeMode?.self)

    func test_untilTheStoredThemeIsRead_thereIsNoMode() async {
        let model = AppThemeModel(mode: nil, modes: modes)
        gate.yield(nil)
        gate.finish()

        await model.observe()

        XCTAssertNil(model.mode, "The root must wait: the stored theme is not read yet")
    }

    func test_onceTheStoredThemeIsRead_theModelHasIt() async {
        let model = AppThemeModel(mode: nil, modes: modes)
        let observation = Task { await model.observe() }
        defer { observation.cancel() }

        gate.yield(nil)
        gate.yield(.dark)

        await waitUntil { model.mode != nil }
        XCTAssertEqual(model.mode, .dark)
        XCTAssertEqual(model.interfaceStyle, .dark)
    }

    func test_aModeReadBeforeTheModelExists_isThereAtOnce() {
        let model = AppThemeModel(repository: FakeThemeModeRepository(mode: .light))

        XCTAssertEqual(model.mode, .light)
        XCTAssertEqual(model.interfaceStyle, .light)
    }

    // The first draw comes before the observation starts. Waiting for the observation would draw an empty frame first.
    func test_aModeReadBeforeTheFirstDraw_isShownWithoutTheObservation() async throws {
        let repository = FakeThemeModeRepository(mode: nil)
        let model = AppThemeModel(repository: repository)
        XCTAssertNil(model.shownMode, "The root must wait: the stored theme is not read yet")

        try await repository.setThemeMode(mode: .dark)

        XCTAssertEqual(model.shownMode, .dark)
        XCTAssertEqual(model.interfaceStyle, .dark)
    }

    func test_aChosenMode_isFollowed_alsoBackToSystem() async {
        let model = AppThemeModel(mode: .system, modes: modes)
        let observation = Task { await model.observe() }
        defer { observation.cancel() }
        XCTAssertEqual(model.interfaceStyle, .unspecified)

        gate.yield(.dark)
        await waitUntil { model.interfaceStyle == .dark }

        gate.yield(.system)
        await waitUntil { model.interfaceStyle == .unspecified }
        XCTAssertEqual(model.mode, .system)
    }

    func test_aModeAlreadyShown_isNotPublishedAgain() async {
        let model = AppThemeModel(mode: .dark, modes: modes)
        var published: [ThemeMode?] = []
        let subscription = model.$mode.dropFirst().sink { published.append($0) }
        defer { subscription.cancel() }

        gate.yield(.dark)
        gate.yield(.light)
        gate.finish()
        await model.observe()

        XCTAssertEqual(published, [.light])
    }
}
