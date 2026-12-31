//
//  RouteSpecScreenshotUITests+Tracking.swift
//  TrailMetricsUITests
//

import XCTest

// The screenshots of the eleven states of design/tracking/spec.md on iOS, light and dark, portrait and landscape, and
// six of them at the largest accessibility text size (Tracking redesign epic S3, D13), written as
// `ios-<theme>[-large][-landscape]-<state>.png` (the state as the spec's id, `tracking.paused`). They are in this class
// because it is the on-demand one; its header explains the variable and the hidden probe. To run only these tests, from
// the repository root, with one `--tests` for each test of this file:
//
//   TEST_RUNNER_ROUTE_SPEC_SCREENSHOTS_DIR="$PWD/build/route-spec-screenshots/ios" \
//     scripts/heavy-run.sh scripts/ios-ui-tests.sh \
//     --tests TrailMetricsUITests/RouteSpecScreenshotUITests/test_tracking_light_start \
//     --tests TrailMetricsUITests/RouteSpecScreenshotUITests/test_tracking_light_session ...
//
// Three flows. Scenario NoLocationAtFirst waits for its first fix, cannot start, and after another Start is stopped
// under 200 m. RestoredPlannedSession has a stored run of 1.8 km along a planned route, which records on after Resume
// and completes its route after the second one; its read is held, so the dark theme is chosen on Route before.
// PlannedSessionOffRoute is the same run, which leaves its route after Resume. The phone is turned once the Tracking
// screen is open, and back in the tear-down (`turn(_:to:)`); the text size is an argument of the launch, so nothing of
// it stays.
extension RouteSpecScreenshotUITests {

    private struct Look {
        let isDark: Bool
        var isLandscape = false
        var isLarge = false

        func fileName(_ state: String) -> String {
            "ios-\(isDark ? "dark" : "light")-\(isLarge ? "large-" : "")\(isLandscape ? "landscape-" : "")\(state)"
        }
    }

    @MainActor
    func test_tracking_light_start() throws { try startStates(Look(isDark: false)) }

    @MainActor
    func test_tracking_dark_start() throws { try startStates(Look(isDark: true)) }

    @MainActor
    func test_tracking_light_landscape_start() throws { try startStates(Look(isDark: false, isLandscape: true)) }

    @MainActor
    func test_tracking_dark_landscape_start() throws { try startStates(Look(isDark: true, isLandscape: true)) }

    @MainActor
    func test_tracking_light_session() throws { try sessionStates(Look(isDark: false)) }

    @MainActor
    func test_tracking_dark_session() throws { try sessionStates(Look(isDark: true)) }

    @MainActor
    func test_tracking_light_landscape_session() throws { try sessionStates(Look(isDark: false, isLandscape: true)) }

    @MainActor
    func test_tracking_dark_landscape_session() throws { try sessionStates(Look(isDark: true, isLandscape: true)) }

    @MainActor
    func test_tracking_light_large_session() throws { try sessionStates(Look(isDark: false, isLarge: true)) }

    @MainActor
    func test_tracking_dark_large_session() throws { try sessionStates(Look(isDark: true, isLarge: true)) }

    @MainActor
    func test_tracking_light_large_landscape_session() throws {
        try sessionStates(Look(isDark: false, isLandscape: true, isLarge: true))
    }

    @MainActor
    func test_tracking_dark_large_landscape_session() throws {
        try sessionStates(Look(isDark: true, isLandscape: true, isLarge: true))
    }

    @MainActor
    func test_tracking_light_offRoute() throws { try offRoute(Look(isDark: false)) }

    @MainActor
    func test_tracking_dark_offRoute() throws { try offRoute(Look(isDark: true)) }

    @MainActor
    func test_tracking_light_landscape_offRoute() throws { try offRoute(Look(isDark: false, isLandscape: true)) }

    @MainActor
    func test_tracking_dark_landscape_offRoute() throws { try offRoute(Look(isDark: true, isLandscape: true)) }

    // MARK: - Flows

    /// tracking.waiting, tracking.not-started and tracking.stop-sheet-short.
    @MainActor
    private func startStates(_ look: Look) throws {
        let app = launchedRoute("NoLocationAtFirst", dark: look.isDark, large: look.isLarge)
        app.chooseRouteActivityType("Running")
        let routeStart = app.buttons["route.startWithoutRouteButton"]
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: routeStart)
        XCTAssertEqual(XCTWaiter().wait(for: [enabled], timeout: 10), .completed, "Start not enabled on Route")
        routeStart.tap()
        turnIfNeeded(app, look)
        XCTAssertTrue(app.staticTexts["Finding your location…"].waitForExistence(timeout: 10), "No tracking.waiting")
        try trackingShot(look, "tracking.waiting")

        app.buttons["uitest.probe.release"].tap()
        XCTAssertTrue(app.trackingStartButton.waitForExistence(timeout: 10), "No Start in tracking.not-started")
        XCTAssertTrue(
            app.staticTexts["Unable to determine your current location."].exists, "No tracking.not-started message"
        )
        try trackingShot(look, "tracking.not-started")

        app.trackingStartButton.tap()
        expectSpeed("5.4 km/h", in: app)
        app.buttons["Stop"].tap()
        XCTAssertTrue(
            app.staticTexts["Record at least 200 m to save."].waitForExistence(timeout: 10),
            "No tracking.stop-sheet-short"
        )
        try trackingShot(look, "tracking.stop-sheet-short")
    }

    /// The other seven states; at large text without tracking.recording-3d.
    @MainActor
    private func sessionStates(_ look: Look) throws {
        let app = resumedPlannedSession("RestoredPlannedSession", look)
        try trackingShot(look, "tracking.recording-2d")

        if !look.isLarge {
            app.buttons["Switch to 3D"].tap()
            XCTAssertTrue(app.buttons["Switch to 2D"].waitForExistence(timeout: 10), "The view is not 3D")
            try trackingShot(look, "tracking.recording-3d")
            app.buttons["Switch to 2D"].tap()
            XCTAssertTrue(app.buttons["Switch to 3D"].waitForExistence(timeout: 10), "The view is not 2D again")
        }

        panMap(in: app, look)
        try trackingShot(look, "tracking.map-moved")
        app.buttons["Re-center"].tap()

        app.buttons["Pause"].tap()
        XCTAssertTrue(app.staticTexts["Paused"].waitForExistence(timeout: 10), "No tracking.paused chip")
        try trackingShot(look, "tracking.paused")

        app.buttons["Stop"].tap()
        XCTAssertTrue(app.staticTexts["Stop tracking?"].waitForExistence(timeout: 10), "No tracking.stop-sheet")
        XCTAssertTrue(app.buttons["Save"].exists, "No Save in tracking.stop-sheet")
        try trackingShot(look, "tracking.stop-sheet")

        let discard = app.buttons["Discard"]
        if !discard.isHittable { app.buttons["Save"].swipeUp() }
        discard.tap()
        let question = app.alerts["Discard this recording?"]
        XCTAssertTrue(question.waitForExistence(timeout: 10), "No tracking.discard-confirm")
        try trackingShot(look, "tracking.discard-confirm")
        question.buttons["Cancel"].tap()
        XCTAssertTrue(question.waitForNonExistence(timeout: 10), "Cancel did not close the question")

        app.buttons["tracking.stopSheetResumeButton"].tap()
        XCTAssertTrue(app.buttons["Finish"].waitForExistence(timeout: 10), "No tracking.completed card")
        XCTAssertTrue(app.staticTexts["Stop tracking?"].waitForNonExistence(timeout: 10), "The sheet is still there")
        try trackingShot(look, "tracking.completed")
    }

    @MainActor
    private func offRoute(_ look: Look) throws {
        _ = resumedPlannedSession("PlannedSessionOffRoute", look)
        try trackingShot(look, "tracking.off-route")
    }

    // MARK: - Steps

    @MainActor
    private func resumedPlannedSession(_ scenario: String, _ look: Look) -> XCUIApplication {
        let app = launchedRoute(scenario, dark: look.isDark, large: look.isLarge)
        app.buttons["uitest.probe.release"].tap()
        XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 10), "The stored session is not offered")
        turnIfNeeded(app, look)
        app.buttons["Resume"].tap()
        expectSpeed("10.1 km/h", in: app)
        return app
    }

    @MainActor
    private func turnIfNeeded(_ app: XCUIApplication, _ look: Look) {
        XCTAssertTrue(app.buttons["Stop"].waitForExistence(timeout: 10), "The Tracking screen is not shown")
        if look.isLandscape { turn(app, to: .landscapeLeft) }
    }

    /// The speed of a fix, so the fix has reached the screen.
    @MainActor
    private func expectSpeed(_ speed: String, in app: XCUIApplication) {
        let cell = app.trackingMetricsCard.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", speed)).firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 10), "The card does not show the speed \(speed) of the fix")
    }

    /// In landscape the map is free under the card, between the logo at the left and the controls at the right.
    @MainActor
    private func panMap(in app: XCUIApplication, _ look: Look) {
        guard look.isLandscape else { return app.panTrackingMap() }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.72))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.38, dy: 0.66)))
        XCTAssertTrue(app.buttons["Re-center"].waitForExistence(timeout: 10), "No Re-center after the map was moved")
    }

    /// Writes the picture once no pixel under the time cell, which ticks every second, has changed for 1.5 s: longer
    /// than the pause between two map tiles that load.
    @MainActor
    private func trackingShot(_ look: Look, _ state: String) throws {
        let name = look.fileName(state)
        let deadline = Date().addingTimeInterval(30)
        var image = ScreenPixels.uprightImage(of: .main)
        var pixels = try ScreenPixels(image: image)
        let area = CGRect(
            x: 0, y: image.size.height * 0.4, width: image.size.width, height: image.size.height * 0.6
        )
        var sameSince = Date()
        while Date().timeIntervalSince(sameSince) < 1.5 {
            guard Date() < deadline else {
                XCTFail("\(name): the picture did not settle in 30 s")
                break
            }
            image = ScreenPixels.uprightImage(of: .main)
            let next = try ScreenPixels(image: image)
            if !next.isSame(as: pixels, in: area) { sameSince = Date() }
            pixels = next
        }
        let data = try XCTUnwrap(image.pngData(), "\(name): no PNG")
        try data.write(to: outputDirectory.appendingPathComponent(name + ".png"))
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
