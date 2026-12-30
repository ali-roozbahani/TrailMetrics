//
//  XCUIApplication+TrackingLayout.swift
//  TrailMetricsUITests
//

import XCTest

extension XCUIApplication {
    var trackingMetricsCard: XCUIElement {
        descendants(matching: .any).matching(identifier: "tracking.metricsCard").firstMatch
    }

    /// By their identifiers: the Route screen below the pushed Tracking screen has a Zoom in and a Zoom out too.
    var trackingZoomInButton: XCUIElement { buttons["tracking.zoomInButton"] }
    var trackingZoomOutButton: XCUIElement { buttons["tracking.zoomOutButton"] }

    /// Drags the Tracking map down and to the right, clear of the card and the controls, and waits for Re-center.
    @MainActor
    func panTrackingMap() {
        coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.45))
            .press(forDuration: 0.05, thenDragTo: coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.62)))
        XCTAssertTrue(buttons["Re-center"].waitForExistence(timeout: 10), "No Re-center after the map was moved")
    }

    /// The Tracking map's Google logo is on the left, above `controls` and under Back, so nothing covers it
    /// (design/tracking/spec.md, "Layout"). The Maps SDK's logo is a button that XCUITest sees ("Google Maps") and
    /// never reports as hittable, so the frames are compared; the wait is for the map to take over its padding.
    @MainActor
    func assertTrackingLogoIsAbove(_ controls: CGRect, state: String) {
        let logo = buttons["Google Maps"].firstMatch
        XCTAssertTrue(logo.waitForExistence(timeout: 10), "The map's Google logo not found (\(state))")
        let backMaxY = buttons["Back"].frame.maxY
        let isUncovered = NSPredicate { _, _ in
            logo.frame.maxY <= controls.minY && logo.frame.minY >= backMaxY && logo.frame.midX < self.frame.midX
        }
        let expectation = XCTNSPredicateExpectation(predicate: isUncovered, object: nil)
        XCTAssertEqual(
            XCTWaiter().wait(for: [expectation], timeout: 10), .completed,
            "The Google logo at \(logo.frame) is not between Back and the controls at \(controls) (\(state))"
        )
    }
}
