//
//  RouteLargeTextUITests.swift
//  TrailMetricsUITests
//

import UIKit
import XCTest

// The Route panel at the largest accessibility text size, AX5 (design/route/spec.md, "Edge cases", large text: no
// label is cut off or split inside a word, the panel is capped at half of the screen and scrolls, and the logo and the
// zoom buttons stay clear; epic route-redesign D22). In every state the panel shows, it checks that the panel is at
// most half of the screen, that it leaves the Google logo and the zoom buttons uncovered (D16), and that no label is
// cut or split inside a word: each text and button is at least as wide as its longest word in its text style at AX5,
// which a label cut with "…" or broken inside a word is not (an element's frame is as wide as the text it shows).
// Scenario GenerateTwice holds the directions call until the probe's release, so route.generating stays on screen;
// NoConnectionThenRoute fails the first call.
final class RouteLargeTextUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func test_panel_atTheLargestTextSize_inEveryPlanningState_fitsItsWordsAndHalfTheScreen() throws {
        let app = launchedLargeText("GenerateTwice")
        let startWithoutRoute = app.buttons["route.startWithoutRouteButton"]
        XCTAssertTrue(startWithoutRoute.waitForExistence(timeout: 10), "No empty panel")
        assertPanelFits(in: app, state: "empty", texts: [
            PanelText(startWithoutRoute, "Start", .headline),
            PanelText(
                app.staticTexts["Choose an activity type to start."], "Choose an activity type to start.", .subheadline
            )
        ])

        app.chooseRouteActivityType()
        let addWaypoint = app.buttons["uitest.probe.addWaypoint"]
        addWaypoint.tap()
        let counter = app.staticTexts["1 of 3 points"]
        XCTAssertTrue(counter.waitForExistence(timeout: 10), "No placing panel")
        assertPanelFits(in: app, state: "placing", texts: [
            PanelText(counter, "1 of 3 points", .headline),
            PanelText(app.staticTexts["Tap a point to remove it"], "Tap a point to remove it", .caption1),
            PanelText(app.buttons["route.resetButton"], "Reset", .headline)
        ])

        addWaypoint.tap()
        XCTAssertTrue(app.staticTexts["2 of 3 points"].waitForExistence(timeout: 10), "The second point not added")
        addWaypoint.tap()
        let placed = app.staticTexts["3 points placed"]
        XCTAssertTrue(placed.waitForExistence(timeout: 10), "No ready panel")
        let generateButton = app.buttons["route.generateButton"]
        assertPanelFits(in: app, state: "ready", texts: [
            PanelText(placed, "3 points placed", .headline),
            PanelText(app.buttons["route.resetButton"], "Reset", .headline),
            PanelText(generateButton, "Generate route", .headline)
        ])

        generateButton.tap()
        let generating = app.staticTexts["Generating your running route…"]
        XCTAssertTrue(generating.waitForExistence(timeout: 10), "No generating panel")
        assertPanelFits(in: app, state: "generating", texts: [
            PanelText(generating, "Generating your running route…", .body)
        ])

        _ = try UITestProbe(app: app).releasedCounters()
        XCTAssertTrue(app.routeStartButton.waitForExistence(timeout: 10), "No routed panel after the release")
        assertPanelFits(in: app, state: "routed", texts: [
            PanelText(app.staticTexts["Distance"], "Distance", .caption1),
            PanelText(app.buttons["route.resetButton"], "Reset", .headline),
            PanelText(app.routeStartButton, "Start", .headline)
        ])
    }

    @MainActor
    func test_panel_atTheLargestTextSize_withTheNoConnectionBanner_fitsItsWordsAndHalfTheScreen() throws {
        let app = launchedLargeText("NoConnectionThenRoute")
        try app.addRouteWaypoints(count: 3)
        app.buttons["route.generateButton"].tap()

        let banner = app.staticTexts["No connection. Your points are kept."]
        XCTAssertTrue(banner.waitForExistence(timeout: 10), "No error banner")
        assertPanelFits(in: app, state: "error-offline", texts: [
            PanelText(banner, "No connection. Your points are kept.", .subheadline),
            PanelText(app.buttons["route.resetButton"], "Reset", .headline),
            PanelText(app.buttons["route.tryAgainButton"], "Try again", .headline)
        ])
    }

    /// The pill grows up to the first accessibility size (AX1), whose texts it holds whole: not off the screen, not
    /// over a button or the panel, which grow to AX5.
    @MainActor
    func test_streakPill_atTheLargestTextSize_staysOnTheScreenAndClearOfTheControls() throws {
        let app = launchedLargeText("StreakEndsTomorrow")
        let pill = app.staticTexts["5 active days, Ends tomorrow"]
        XCTAssertTrue(pill.waitForExistence(timeout: 10), "No streak pill")

        XCTAssertTrue(app.frame.contains(pill.frame), "The pill leaves the screen: \(pill.frame) in \(app.frame)")
        for (text, style) in [("Ends tomorrow", UIFont.TextStyle.caption1), ("5 active days", .subheadline)] {
            let wordWidth = Self.longestWordWidth(of: text, style: style, category: .accessibilityMedium)
            XCTAssertGreaterThanOrEqual(pill.frame.width, wordWidth, "'\(text)' is split inside a word")
        }
        let others = [
            ("the profile button", app.buttons["User Profile"]), ("Zoom in", app.buttons["Zoom in"]),
            ("Zoom out", app.buttons["Zoom out"]), ("the panel", app.routePanel)
        ]
        for (name, other) in others {
            XCTAssertTrue(other.exists, "\(name) not found")
            XCTAssertFalse(
                pill.frame.intersects(other.frame), "The pill at \(pill.frame) covers \(name) at \(other.frame)"
            )
        }
        let profileSize = app.buttons["User Profile"].frame.size
        XCTAssertEqual(profileSize.width, 44, accuracy: 0.5, "The profile button grew with the text")
        XCTAssertEqual(profileSize.height, 44, accuracy: 0.5, "The profile button grew with the text")
        app.assertRoutePanelLeavesMapControlsUncovered(state: "streak")
    }

    // MARK: - Steps

    /// A text of the panel: the element that shows it, the text and its text style.
    private struct PanelText {
        let element: XCUIElement
        let text: String
        let style: UIFont.TextStyle

        init(_ element: XCUIElement, _ text: String, _ style: UIFont.TextStyle) {
            self.element = element
            self.text = text
            self.style = style
        }
    }

    @MainActor
    private func launchedLargeText(_ scenario: String) -> XCUIApplication {
        let app = launchedRouteScenario(scenario, additionalArguments: XCUIApplication.largestTextArguments)
        XCTAssertTrue(
            app.descendants(matching: .any)["route.map.loaded"].waitForExistence(timeout: 20),
            "The Route map did not render its tiles"
        )
        return app
    }

    /// The panel at most half of the screen, the logo and the zoom buttons uncovered, and every text of the panel that
    /// is always there (the selector's label and segments) and of the state (`texts`) at least as wide as its longest
    /// word.
    @MainActor
    private func assertPanelFits(
        in app: XCUIApplication, state: String, texts: [PanelText]
    ) {
        let panel = app.routePanel
        XCTAssertTrue(panel.waitForExistence(timeout: 10), "The Route panel not found (\(state))")
        XCTAssertLessThanOrEqual(
            panel.frame.height, app.frame.height / 2 + 1,
            "The panel is taller than half of the screen (\(state)): \(panel.frame) on \(app.frame)"
        )
        app.assertRoutePanelLeavesMapControlsUncovered(state: state)

        let selector = [
            PanelText(app.staticTexts["Activity type"], "Activity type", .caption1),
            PanelText(app.buttons["Running"], "Running", .caption1),
            PanelText(app.buttons["Cycling"], "Cycling", .caption1),
            PanelText(app.buttons["Walking"], "Walking", .caption1)
        ]
        for panelText in selector + texts {
            let (element, text) = (panelText.element, panelText.text)
            XCTAssertTrue(element.exists, "'\(text)' not found in the panel (\(state))")
            let wordWidth = Self.longestWordWidth(of: text, style: panelText.style)
            XCTAssertGreaterThanOrEqual(
                element.frame.width + 1, wordWidth,
                "'\(text)' is cut or split inside a word (\(state)): \(element.frame.width) pt wide, its longest "
                    + "word needs \(wordWidth) pt"
            )
        }
    }

    /// The width of the widest word of `text` in `style`, by default at AX5, the app's text size in these tests.
    private static func longestWordWidth(
        of text: String, style: UIFont.TextStyle, category: UIContentSizeCategory = .accessibilityExtraExtraExtraLarge
    ) -> CGFloat {
        let traits = UITraitCollection(preferredContentSizeCategory: category)
        let font = UIFont.preferredFont(forTextStyle: style, compatibleWith: traits)
        return text.split(separator: " ")
            .map { (String($0) as NSString).size(withAttributes: [.font: font]).width }
            .max() ?? 0
    }
}
