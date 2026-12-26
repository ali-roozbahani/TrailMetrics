//
//  AccessibilityAuditUITests.swift
//  TrailMetricsUITests
//
//  Xcode's accessibility audit on the production screens: every element has a description a screen reader
//  can speak and every control a hit region large enough to touch. Two things are left out of the audit by
//  `isOutsideTheAudit`: the map (the Maps SDK's, not ours) and the UI-test probe overlay (test-only).
//

import XCTest

final class AccessibilityAuditUITests: XCTestCase {

    private static let auditedTypes: XCUIAccessibilityAuditType = [.sufficientElementDescription, .hitRegion]

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func audit(_ app: XCUIApplication, screen: String) throws {
        var reported: [String] = []
        try app.performAccessibilityAudit(for: Self.auditedTypes) { issue in
            if !Self.isOutsideTheAudit(issue.element) {
                let element = issue.element
                let name = element.map { "\($0.elementType.rawValue) label '\($0.label)' id '\($0.identifier)'" } ?? "-"
                reported.append("type \(issue.auditType.rawValue): \(issue.compactDescription): \(name)")
            }
            return true
        }
        XCTAssertEqual(reported, [], "Accessibility issues on \(screen)")
    }

    private static func isOutsideTheAudit(_ element: XCUIElement?) -> Bool {
        guard let element else { return false }
        let mapPrefixes = ["route.map", "details.map", "tracking.map", "uitest.probe"]
        return element.elementType == .map || mapPrefixes.contains { element.identifier.hasPrefix($0) }
    }

    @MainActor
    func test_locationDisclosure_passesTheAccessibilityAudit() throws {
        let app = XCUIApplication.launched(scenario: "GenerateTwice", disclosureAccepted: false)
        XCTAssertTrue(app.buttons["Continue"].waitForExistence(timeout: 10), "Location disclosure not shown")

        try audit(app, screen: "Location disclosure")
    }

    @MainActor
    func test_routeScreen_passesTheAccessibilityAudit() throws {
        let app = XCUIApplication.launched(scenario: "GenerateTwice")
        let map = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "route.map")).firstMatch
        XCTAssertTrue(map.waitForExistence(timeout: 10), "Route screen not shown")
        // Reset is in the panel from the first point on (route.placing): the audit then covers it, the counter and
        // the hint as well.
        let addButton = app.buttons["uitest.probe.addWaypoint"]
        XCTAssertTrue(addButton.waitForExistence(timeout: 10), "Probe add-waypoint button not found")
        addButton.tap()
        XCTAssertTrue(app.buttons["route.resetButton"].waitForExistence(timeout: 10), "The panel's Reset not shown")

        try audit(app, screen: "Route")
    }

    @MainActor
    func test_profileSheet_passesTheAccessibilityAudit() throws {
        let app = XCUIApplication.launched(scenario: "GenerateTwice")
        XCTAssertTrue(app.buttons["User Profile"].waitForExistence(timeout: 10), "Route screen not shown")
        app.buttons["User Profile"].tap()
        XCTAssertTrue(app.buttons["Dark"].waitForExistence(timeout: 10), "Profile sheet not shown")

        try audit(app, screen: "Profile sheet")
    }

    @MainActor
    func test_historyAndDetailsScreens_passTheAccessibilityAudit() throws {
        let app = XCUIApplication.launched(scenario: "FailedDelete")
        let historyTab = app.tabBars.buttons["History"]
        XCTAssertTrue(historyTab.waitForExistence(timeout: 10), "History tab button not found")
        historyTab.tap()
        let row = app.buttons["history.activityRow"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "Seeded activity row not found")
        try audit(app, screen: "History")

        row.tap()
        XCTAssertTrue(app.buttons["details.deleteButton"].waitForExistence(timeout: 10), "Details screen not shown")
        try audit(app, screen: "Details")
    }

    @MainActor
    func test_emptyHistory_passesTheAccessibilityAudit() throws {
        let app = XCUIApplication.launched(scenario: "GenerateTwice")
        app.openHistoryTab()
        XCTAssertTrue(app.buttons["Go to Route"].waitForExistence(timeout: 10), "Empty History not shown")

        try audit(app, screen: "Empty History")
    }

    @MainActor
    func test_trackingScreen_passesTheAccessibilityAudit() throws {
        let app = XCUIApplication.launched(scenario: "RestoredPausedSession")
        XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 10), "Tracking screen not shown")
        // With Re-center, which is there only after the map was moved.
        app.panTrackingMap()

        try audit(app, screen: "Tracking")
    }
}
