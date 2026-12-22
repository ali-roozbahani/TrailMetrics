//
//  HistorySpecScreenshotUITests.swift
//  TrailMetricsUITests
//

import XCTest

// The screenshots of every state of design/history/spec.md on iOS, light and dark, and the list and Detail at the
// largest accessibility text size (AX5): screenshot-only, run on demand, as `RouteSpecScreenshotUITests`, whose header
// explains the variable, the hidden probe and the way the dark theme is chosen. They are written as
// `ios-<theme>-<state>.png` and `ios-<theme>-large-<state>.png` (the state as the spec's id, `history.list`) into the
// folder that the runner's environment names; without it every test of the class skips itself. From the repository
// root:
//
//   TEST_RUNNER_HISTORY_SPEC_SCREENSHOTS_DIR="$PWD/build/history-spec-screenshots/ios" \
//     scripts/heavy-run.sh scripts/ios-ui-tests.sh --tests TrailMetricsUITests/HistorySpecScreenshotUITests
//
// The swipe shot also prints the contrast of the Delete action's icon and label with their background, which the
// owner's decision of 2026-12-22 on the action's color depends on (at least 4.5:1).
final class HistorySpecScreenshotUITests: XCTestCase {

    private static let outputVariable = "HISTORY_SPEC_SCREENSHOTS_DIR"
    private static let largeTextArguments = [
        "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
    ]

    private var outputDirectory = URL(fileURLWithPath: "/")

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

    @MainActor
    func test_light_list() throws { try list(dark: false) }

    @MainActor
    func test_dark_list() throws { try list(dark: true) }

    @MainActor
    func test_light_empty() throws { try empty(dark: false) }

    @MainActor
    func test_dark_empty() throws { try empty(dark: true) }

    @MainActor
    func test_light_detail() throws { try detail(dark: false) }

    @MainActor
    func test_dark_detail() throws { try detail(dark: true) }

    @MainActor
    func test_light_large() throws { try large(dark: false) }

    @MainActor
    func test_dark_large() throws { try large(dark: true) }

    // MARK: - Flows

    /// history.list, history.swipe and history.delete-confirm.
    @MainActor
    private func list(dark: Bool) throws {
        let app = launchedHistory("HistoryOverTwoMonths", dark: dark)
        waitForImages(in: app)
        try shot(app, dark: dark, state: "history.list")

        let delete = app.swipeFirstHistoryCardOpen()
        let pixels = try shot(app, dark: dark, state: "history.swipe")
        let area = delete.frame.insetBy(dx: delete.frame.width / 4, dy: delete.frame.height / 4)
        let colors = try XCTUnwrap(pixels.surfaceAndContent(in: area), "No pixel of the Delete action")
        print(
            "history.swipe \(dark ? "dark" : "light"): content \(colors.content) on \(colors.surface), contrast "
                + String(format: "%.2f", colors.content.contrast(with: colors.surface))
                + ", the action at \(delete.frame), the card at \(app.historyRows.firstMatch.frame)"
        )

        delete.tap()
        XCTAssertTrue(app.deleteConfirmation.waitForExistence(timeout: 10), "No confirmation")
        try shot(app, dark: dark, state: "history.delete-confirm")
        // After the shot, so that the row's animation has ended: a destructive swipe action can take its row away.
        XCTAssertTrue(
            app.historyRows.matching(NSPredicate(format: "label CONTAINS %@", "5.23 km")).firstMatch.exists,
            "The card left the list before the confirmation"
        )
    }

    @MainActor
    private func empty(dark: Bool) throws {
        let app = launchedHistory("GenerateTwice", dark: dark)
        XCTAssertTrue(app.staticTexts["No activities yet"].waitForExistence(timeout: 10), "No empty state")
        try shot(app, dark: dark, state: "history.empty")
    }

    /// history.detail-no-plan, history.detail and history.detail-delete-confirm.
    @MainActor
    private func detail(dark: Bool) throws {
        let app = launchedHistory("HistoryOverTwoMonths", dark: dark)
        openDetail(at: 1, in: app)
        try shot(app, dark: dark, state: "history.detail-no-plan")
        app.buttons["Back"].tap()

        openDetail(at: 0, in: app)
        try shot(app, dark: dark, state: "history.detail")

        app.buttons["details.deleteButton"].tap()
        XCTAssertTrue(app.deleteConfirmation.waitForExistence(timeout: 10), "No confirmation")
        try shot(app, dark: dark, state: "history.detail-delete-confirm")
    }

    /// The large-text list and Detail: its panel at the top, then scrolled to its end.
    @MainActor
    private func large(dark: Bool) throws {
        let app = launchedHistory("HistoryOverTwoMonths", dark: dark, large: true)
        waitForImages(in: app)
        try shot(app, dark: dark, state: "history.list", large: true)

        openDetail(at: 0, in: app)
        try shot(app, dark: dark, state: "history.detail", large: true)
        for _ in 0..<3 { app.detailsPanel.swipeUp() }
        try shot(app, dark: dark, state: "history.detail-end", large: true)
    }

    // MARK: - Steps

    @MainActor
    private func launchedHistory(_ scenario: String, dark: Bool, large: Bool = false) -> XCUIApplication {
        let arguments = XCUIApplication.probeHiddenArguments + (large ? Self.largeTextArguments : [])
        let app = XCUIApplication.launched(scenario: scenario, additionalArguments: arguments)
        if dark { chooseDarkTheme(in: app) }
        app.openHistoryTab()
        return app
    }

    /// In the profile sheet's Appearance, as a user does; Cancel keeps a chosen theme.
    @MainActor
    private func chooseDarkTheme(in app: XCUIApplication) {
        let profileButton = app.buttons["User Profile"]
        XCTAssertTrue(profileButton.waitForExistence(timeout: 10), "No profile button")
        profileButton.tap()
        let segment = app.buttons["Dark"]
        XCTAssertTrue(segment.waitForExistence(timeout: 10), "No Appearance Dark")
        segment.tap()
        let sheet = app.navigationBars["Profile and settings"]
        sheet.buttons["Cancel"].tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 10), "The sheet did not close")
    }

    @MainActor
    private func waitForImages(in app: XCUIApplication) {
        XCTAssertTrue(
            app.images["history.activityRow.snapshot"].firstMatch.waitForExistence(timeout: 10), "No card image"
        )
    }

    @MainActor
    private func openDetail(at index: Int, in app: XCUIApplication) {
        app.openHistoryDetail(at: index)
        XCTAssertTrue(
            app.descendants(matching: .any)["details.map.loaded"].waitForExistence(timeout: 20),
            "Detail's map did not render its tiles"
        )
    }

    /// Waits until the picture has settled (three captures in a row with the same pixels, within 15 s), writes it and
    /// returns its pixels.
    @MainActor
    @discardableResult
    private func shot(_ app: XCUIApplication, dark: Bool, state: String, large: Bool = false) throws -> ScreenPixels {
        let name = "ios-\(dark ? "dark" : "light")-\(large ? "large-" : "")\(state)"
        let deadline = Date().addingTimeInterval(15)
        var screenshot = app.screenshot()
        var pixels = try ScreenPixels(screenshot: screenshot)
        var sameInARow = 0
        while sameInARow < 2 {
            guard Date() < deadline else {
                XCTFail("\(name): the picture did not settle in 15 s")
                break
            }
            screenshot = app.screenshot()
            let next = try ScreenPixels(screenshot: screenshot)
            sameInARow = next.isSame(as: pixels, in: app.frame) ? sameInARow + 1 : 0
            pixels = next
        }
        try screenshot.pngRepresentation.write(to: outputDirectory.appendingPathComponent(name + ".png"))
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        return pixels
    }
}
