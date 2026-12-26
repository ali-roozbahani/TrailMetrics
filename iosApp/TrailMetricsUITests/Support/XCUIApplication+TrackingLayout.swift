//
//  XCUIApplication+TrackingLayout.swift
//  TrailMetricsUITests
//

import XCTest

extension XCUIApplication {
    var trackingMetricsCard: XCUIElement {
        descendants(matching: .any).matching(identifier: "tracking.metricsCard").firstMatch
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
