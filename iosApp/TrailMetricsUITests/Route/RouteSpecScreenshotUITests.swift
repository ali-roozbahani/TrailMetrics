//
//  RouteSpecScreenshotUITests.swift
//  TrailMetricsUITests
//

import XCTest

// The screenshots of every state of design/route/spec.md and design/repeat-route/spec.md on iOS, light and dark, and
// the large-text edge case at the largest accessibility text size (AX5; only the streak pill stops growing before it).
// It takes design/tracking/spec.md too: RouteSpecScreenshotUITests+Tracking.swift, whose header says how to run only
// those tests. Screenshot-only, run on demand
// (epic route-redesign S2, D5, D18, D20). They are written as `ios-<theme>-<state>.png` and
// `ios-<theme>-large-<state>.png` (the state as the spec's id, `route.routed`; the permission banner as
// `route.permission-off`) into the folder that the runner's environment names; without it every test of the class
// skips itself, so the gate's suite and the full run on main (which never set it) run none of it. On demand, from the
// repository root:
//
//   TEST_RUNNER_ROUTE_SPEC_SCREENSHOTS_DIR="$PWD/build/route-spec-screenshots/ios" \
//     scripts/heavy-run.sh scripts/ios-ui-tests.sh --tests TrailMetricsUITests/RouteSpecScreenshotUITests
//
// (xcodebuild hands a `TEST_RUNNER_<name>` variable to the test runner as `<name>`, as LaunchPerformanceTests' count).
// The UI-test probe is hidden (`probeHiddenArguments`) and stays tappable. Every shot waits until the picture has
// settled: three captures in a row with the same pixels (in route.generating only above the panel with its spinner), so
// route.empty-type is taken after the type selector's animation. The routed shots are checked: the three numbered pins are found by their `waypoint` color and the route line's `primary` must run along
// the segments from pin 1 to pin 2 and from pin 2 to pin 3; the directions fake of scenario RouteThroughPins returns
// the loop through the placed pins. The large-text routed shot is not checked: at AX5 the panel covers the pins.
// Light is the simulator's own appearance (the app starts on System); dark is chosen in the app's profile sheet
// (Appearance), as a user does: setting the simulator's appearance from the test did not reach the app.
final class RouteSpecScreenshotUITests: XCTestCase {

    /// The runner's environment variable that names the output folder and turns the class on.
    private static let outputVariable = "ROUTE_SPEC_SCREENSHOTS_DIR"
    /// The largest accessibility text size; of the screen only the streak pill has a `dynamicTypeSize` limit.
    static let largeTextArguments = [
        "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
    ]

    private(set) var outputDirectory = URL(fileURLWithPath: "/")

    override func setUpWithError() throws {
        continueAfterFailure = false
        let path = ProcessInfo.processInfo.environment[Self.outputVariable] ?? ""
        try XCTSkipIf(
            path.isEmpty,
            "Screenshot-only class, run on demand: set TEST_RUNNER_\(Self.outputVariable) (see the file's header)"
        )
        outputDirectory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
    }

    // MARK: - The states, light and dark

    @MainActor
    func test_light_planningStates() throws { try planningStates(dark: false) }

    @MainActor
    func test_dark_planningStates() throws { try planningStates(dark: true) }

    @MainActor
    func test_light_readyNoType() throws { try readyNoType(dark: false) }

    @MainActor
    func test_dark_readyNoType() throws { try readyNoType(dark: true) }

    @MainActor
    func test_light_errorOffline() throws { try errorOffline(dark: false, large: false) }

    @MainActor
    func test_dark_errorOffline() throws { try errorOffline(dark: true, large: false) }

    @MainActor
    func test_light_permissionOff() throws { try permissionOff(dark: false) }

    @MainActor
    func test_dark_permissionOff() throws { try permissionOff(dark: true) }

    @MainActor
    func test_light_profileSettings() throws { try profileSettings(dark: false) }

    @MainActor
    func test_dark_profileSettings() throws { try profileSettings(dark: true) }

    @MainActor
    func test_light_streak() throws { try streak(dark: false) }

    @MainActor
    func test_dark_streak() throws { try streak(dark: true) }

    @MainActor
    func test_light_repeatedRoute() throws { try repeatedRoute(dark: false) }

    @MainActor
    func test_dark_repeatedRoute() throws { try repeatedRoute(dark: true) }

    // MARK: - Large text

    @MainActor
    func test_light_large_repeat() throws { try repeatShot("RepeatRouteTooFar", state: "repeat.too-far", large: true) }

    @MainActor
    func test_light_large_streak() throws {
        try streakShot("StreakEndsTomorrow", text: "5 active days, Ends tomorrow", dark: false, large: true)
    }

    @MainActor
    func test_light_large_readyAndRouted() throws { try readyAndRouted(dark: false) }

    @MainActor
    func test_dark_large_readyAndRouted() throws { try readyAndRouted(dark: true) }

    @MainActor
    func test_light_large_errorOffline() throws { try errorOffline(dark: false, large: true) }

    @MainActor
    func test_dark_large_errorOffline() throws { try errorOffline(dark: true, large: true) }

    // MARK: - Flows

    /// route.empty-no-type, route.empty-type, route.placing (2 of 3 points), route.ready, route.generating and
    /// route.routed, in one launch of RouteThroughPins.
    @MainActor
    private func planningStates(dark: Bool) throws {
        let app = launchedRoute("RouteThroughPins", dark: dark)
        try shot(app, dark: dark, state: "route.empty-no-type")

        app.chooseRouteActivityType()
        XCTAssertTrue(
            app.staticTexts["Tap the map to plan a route, or start right away."].waitForExistence(timeout: 10),
            "No route.empty-type hint after choosing Running"
        )
        try shot(app, dark: dark, state: "route.empty-type")

        let addWaypoint = app.buttons["uitest.probe.addWaypoint"]
        addWaypoint.tap()
        XCTAssertTrue(app.staticTexts["1 of 3 points"].waitForExistence(timeout: 10), "The first point not added")
        addWaypoint.tap()
        XCTAssertTrue(app.staticTexts["2 of 3 points"].waitForExistence(timeout: 10), "The second point not added")
        try shot(app, dark: dark, state: "route.placing")

        addWaypoint.tap()
        XCTAssertTrue(app.staticTexts["3 points placed"].waitForExistence(timeout: 10), "No route.ready panel")
        try shot(app, dark: dark, state: "route.ready")

        try generate(in: app)
        let generating = app.staticTexts["Generating your running route…"]
        XCTAssertTrue(generating.waitForExistence(timeout: 10), "No route.generating panel")
        try shot(app, dark: dark, state: "route.generating", settleAbovePanelOnly: true)

        try routed(app, dark: dark, state: "route.routed")
    }

    /// The states of a repeated route; HistoryOverTwoMonths has no location update, so it stays in repeat.locating.
    @MainActor
    private func repeatedRoute(dark: Bool) throws {
        let app = try repeatShot("RepeatRouteNear", dark: dark, state: "repeat.near")
        app.buttons["Cycling"].firstMatch.tap()
        try shot(app, dark: dark, state: "repeat.type-changed")
        try repeatShot("RepeatRouteTooFar", dark: dark, state: "repeat.too-far")
        try repeatShot("HistoryOverTwoMonths", dark: dark, state: "repeat.locating")
    }

    @MainActor
    @discardableResult
    private func repeatShot(_ scenario: String, dark: Bool = false, state: String, large: Bool = false) throws
        -> XCUIApplication {
        let app = launchedRoute(scenario, dark: dark, large: large)
        app.repeatRouteOfHistoryCard(at: 0)
        app.expectRepeatState(state)
        try shot(app, dark: dark, state: state, large: large)
        return app
    }

    /// The streak pill's three states on route.empty-no-type.
    @MainActor
    private func streak(dark: Bool) throws {
        try streakShot("StreakNotNear", text: "5 active days", dark: dark)
        try streakShot("StreakEndsTomorrow", text: "5 active days, Ends tomorrow", dark: dark)
        try streakShot("StreakEndsToday", text: "5 active days, Ends today", dark: dark)
    }

    @MainActor
    private func streakShot(_ scenario: String, text: String, dark: Bool, large: Bool = false) throws {
        let app = launchedRoute(scenario, dark: dark, large: large)
        XCTAssertTrue(app.staticTexts[text].waitForExistence(timeout: 10), "No streak pill '\(text)'")
        try shot(app, dark: dark, state: "route.streak-\(scenario)", large: large)
    }

    /// route.ready-no-type: three points and no type.
    @MainActor
    private func readyNoType(dark: Bool) throws {
        let app = launchedRoute("RouteThroughPins", dark: dark)
        let addWaypoint = app.buttons["uitest.probe.addWaypoint"]
        for count in 1...3 {
            addWaypoint.tap()
            let counter = count < 3 ? "\(count) of 3 points" : "3 points placed"
            XCTAssertTrue(app.staticTexts[counter].waitForExistence(timeout: 10), "Point \(count) not added")
        }
        XCTAssertTrue(
            app.staticTexts["Choose an activity type first."].waitForExistence(timeout: 10),
            "No route.ready-no-type hint"
        )
        try shot(app, dark: dark, state: "route.ready-no-type")
    }

    /// route.error-offline: the first directions call of NoConnectionThenRoute fails with no connection.
    @MainActor
    private func errorOffline(dark: Bool, large: Bool) throws {
        let app = launchedRoute("NoConnectionThenRoute", dark: dark, large: large)
        try app.addRouteWaypoints(count: 3)
        try generate(in: app)
        XCTAssertTrue(
            app.staticTexts["No connection. Your points are kept."].waitForExistence(timeout: 10),
            "No route.error-offline banner"
        )
        try shot(app, dark: dark, state: "route.error-offline", large: large)
    }

    /// The large-text route.ready and route.routed, in one launch of RouteThroughPins.
    @MainActor
    private func readyAndRouted(dark: Bool) throws {
        let app = launchedRoute("RouteThroughPins", dark: dark, large: true)
        try app.addRouteWaypoints(count: 3)
        try shot(app, dark: dark, state: "route.ready", large: true)
        try generate(in: app)
        try routed(app, dark: dark, state: "route.routed", large: true)
    }

    /// route.profile-settings: the profile and settings sheet over the Route screen.
    @MainActor
    private func profileSettings(dark: Bool) throws {
        let app = launchedRoute("RouteThroughPins", dark: dark)
        openProfileSheet(in: app)
        try shot(app, dark: dark, state: "route.profile-settings")
    }

    /// The permission banner ("Edge cases", location permission off): the real app, location refused after the
    /// disclosure, as `LocationDisclosureUITests` does it; the app ends before the location answer is reset.
    @MainActor
    private func permissionOff(dark: Bool) throws {
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .location)
        addTeardownBlock { @MainActor in
            app.terminate()
            app.resetAuthorizationStatus(for: .location)
        }
        app.launchArguments += XCUIApplication.localeArguments() + XCUIApplication.noScenarioArguments
        app.launchArguments += XCUIApplication.disclosureNotAcceptedArguments
        app.launch()

        let continueButton = app.buttons["Continue"]
        XCTAssertTrue(continueButton.waitForExistence(timeout: 10), "No disclosure on the first launch")
        continueButton.tap()
        Springboard().answerLocationAlertWithDontAllow()
        XCTAssertTrue(
            app.staticTexts["Location permission is off."].waitForExistence(timeout: 10), "No permission banner"
        )
        if dark { choose(theme: "Dark", in: app) }
        try shot(app, dark: dark, state: "route.permission-off", waitsForMap: false)
        // The real app stores the theme: System again, as the simulator started.
        if dark { choose(theme: "System", in: app) }
    }

    // MARK: - Steps

    @MainActor
    func launchedRoute(_ scenario: String, dark: Bool, large: Bool = false) -> XCUIApplication {
        let arguments = XCUIApplication.probeHiddenArguments + (large ? Self.largeTextArguments : [])
        let app = launchedRouteScenario(scenario, additionalArguments: arguments)
        XCTAssertTrue(
            app.descendants(matching: .any)["route.map.loaded"].waitForExistence(timeout: 20),
            "The Route map did not render its tiles"
        )
        if dark { choose(theme: "Dark", in: app) }
        return app
    }

    /// Chooses `theme` in the profile sheet's Appearance and closes the sheet (Cancel keeps a chosen theme).
    @MainActor
    private func choose(theme: String, in app: XCUIApplication) {
        openProfileSheet(in: app)
        let segment = app.buttons[theme]
        XCTAssertTrue(segment.waitForExistence(timeout: 10), "No Appearance \(theme)")
        segment.tap()
        app.navigationBars["Profile and settings"].buttons["Cancel"].tap()
        XCTAssertTrue(
            app.navigationBars["Profile and settings"].waitForNonExistence(timeout: 10), "The sheet did not close"
        )
    }

    @MainActor
    private func openProfileSheet(in app: XCUIApplication) {
        let profileButton = app.buttons["User Profile"]
        XCTAssertTrue(profileButton.waitForExistence(timeout: 10), "No profile button")
        profileButton.tap()
        XCTAssertTrue(
            app.navigationBars["Profile and settings"].waitForExistence(timeout: 10), "No profile and settings sheet"
        )
    }

    @MainActor
    private func generate(in app: XCUIApplication) throws {
        let generateButton = app.buttons["route.generateButton"]
        XCTAssertTrue(generateButton.waitForExistence(timeout: 10), "No Generate route button")
        generateButton.tap()
    }

    /// Releases the held directions call, waits for route.routed, takes the shot and checks the route line in it.
    @MainActor
    private func routed(_ app: XCUIApplication, dark: Bool, state: String, large: Bool = false) throws {
        _ = try UITestProbe(app: app).releasedCounters()
        XCTAssertTrue(app.routeStartButton.waitForExistence(timeout: 10), "No route.routed panel after the release")
        let pixels = try shot(app, dark: dark, state: state, large: large)
        // At AX5 the panel covers the pins (see the header): only the default text size is checked.
        if !large {
            try assertRouteLineAlongThePins(in: pixels, app: app, dark: dark, shotName: name(dark, state, large))
        }
    }

    /// The three numbered pins are in the picture above the panel, and the route line's color runs along the
    /// segments from pin 1 to pin 2 and from pin 2 to pin 3. The pins were placed at x 0.25 (1), 0.75 (2) and 0.5 (3)
    /// of the map (`UITestWaypointSeam`), so their order from left to right is 1, 3, 2.
    @MainActor
    private func assertRouteLineAlongThePins(
        in pixels: ScreenPixels, app: XCUIApplication, dark: Bool, shotName: String
    ) throws {
        let panel = app.routePanel
        XCTAssertTrue(panel.waitForExistence(timeout: 10), "No route panel")
        let mapArea = CGRect(x: 0, y: 0, width: app.frame.width, height: panel.frame.minY)
        let pins = pixels.waypointPins(in: mapArea).sorted { $0.minX < $1.minX }
        guard pins.count == 3 else {
            XCTFail("\(shotName): \(pins.count) numbered pins found above the panel, not 3: \(pins)")
            return
        }
        let route = TokenColor.primary(dark: dark)
        let segments = [("pin 1 to pin 2", pins[0], pins[2]), ("pin 2 to pin 3", pins[2], pins[1])]
        for (segment, first, second) in segments {
            let coverage = pixels.coverage(of: route, from: first.tip, to: second.tip)
            XCTAssertGreaterThanOrEqual(
                coverage, 0.9,
                "\(shotName): the route line (\(route)) is missing along \(segment) (\(first) to \(second)): "
                    + "\(Int(coverage * 100)) % of the samples have it"
            )
        }
    }

    /// Waits until the picture has settled (the whole screen, or with `settleAbovePanelOnly` the area above the
    /// panel), writes it as `ios-<theme>[-large]-<state>.png` and returns its pixels.
    @MainActor
    @discardableResult
    private func shot(
        _ app: XCUIApplication, dark: Bool, state: String, large: Bool = false,
        settleAbovePanelOnly: Bool = false, waitsForMap: Bool = true
    ) throws -> ScreenPixels {
        var area = app.frame
        if settleAbovePanelOnly {
            let panel = app.routePanel
            XCTAssertTrue(panel.waitForExistence(timeout: 10), "No route panel")
            area = CGRect(x: 0, y: 0, width: app.frame.width, height: panel.frame.minY)
        }
        if waitsForMap {
            XCTAssertTrue(app.descendants(matching: .any)["route.map.loaded"].exists, "The map is not loaded")
        }
        let (screenshot, pixels) = try settledScreenshot(of: app, in: area, shotName: name(dark, state, large))
        let url = outputDirectory.appendingPathComponent(name(dark, state, large) + ".png")
        try screenshot.pngRepresentation.write(to: url)
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name(dark, state, large)
        attachment.lifetime = .keepAlways
        add(attachment)
        return pixels
    }

    /// Three captures in a row with the same pixels in `area`, within 15 s.
    @MainActor
    private func settledScreenshot(
        of app: XCUIApplication, in area: CGRect, shotName: String
    ) throws -> (XCUIScreenshot, ScreenPixels) {
        let deadline = Date().addingTimeInterval(15)
        var last = app.screenshot()
        var lastPixels = try ScreenPixels(screenshot: last)
        var sameInARow = 0
        while sameInARow < 2 {
            guard Date() < deadline else {
                XCTFail("\(shotName): the picture did not settle in 15 s")
                break
            }
            let next = app.screenshot()
            let nextPixels = try ScreenPixels(screenshot: next)
            sameInARow = nextPixels.isSame(as: lastPixels, in: area) ? sameInARow + 1 : 0
            last = next
            lastPixels = nextPixels
        }
        return (last, lastPixels)
    }

    /// `ios-<theme>-<state>`, or `ios-<theme>-large-<state>`; the state is the spec's id ("route.routed").
    private func name(_ dark: Bool, _ state: String, _ large: Bool) -> String {
        "ios-\(dark ? "dark" : "light")-\(large ? "large-" : "")\(state)"
    }
}
