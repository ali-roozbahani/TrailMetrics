//
//  XCUIApplication+TrackingLayout.swift
//  TrailMetricsUITests
//

import XCTest

extension XCUIApplication {
    var trackingMetricsCard: XCUIElement {
        descendants(matching: .any).matching(identifier: "tracking.metricsCard").firstMatch
    }

    /// The Tracking map's Google logo is uncovered on the left, above `controls` (design/tracking/spec.md, "Layout").
    /// The Maps SDK's logo is a button that XCUITest sees ("Google Maps"); the Route screen below has one too, which
    /// nobody can press.
    @MainActor
    func assertTrackingLogoIsAbove(_ controls: CGRect, state: String) {
        let logos = buttons.matching(NSPredicate(format: "label == 'Google Maps'"))
        XCTAssertTrue(logos.firstMatch.waitForExistence(timeout: 10), "The map's Google logo not found (\(state))")
        let isUncovered = NSPredicate { _, _ in
            logos.allElementsBoundByIndex.contains { logo in
                logo.isHittable && logo.frame.maxY <= controls.minY && logo.frame.midX < self.frame.midX
            }
        }
        let expectation = XCTNSPredicateExpectation(predicate: isUncovered, object: nil)
        XCTAssertEqual(
            XCTWaiter().wait(for: [expectation], timeout: 10), .completed,
            "The Google logo is not uncovered above the controls at \(controls) (\(state)): "
                + "\(logos.allElementsBoundByIndex.map(\.frame))"
        )
    }
}
