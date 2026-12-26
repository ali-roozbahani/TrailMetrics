//
//  XCTestCase+Orientation.swift
//  TrailMetricsUITests
//

import XCTest

extension XCTestCase {
    /// Holds the simulator in `orientation`. The tear-down turns it back to portrait, also after a failure: the next
    /// class runs on the same simulator.
    @MainActor
    func holdPhone(_ orientation: UIDeviceOrientation) {
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = orientation
    }

    /// Holds the simulator in `orientation` and waits until the app has turned with it.
    @MainActor
    func turn(_ app: XCUIApplication, to orientation: UIDeviceOrientation) {
        holdPhone(orientation)
        expect(app, inLandscape: orientation.isLandscape, "after turning the phone")
    }

    @MainActor
    func expect(_ app: XCUIApplication, inLandscape isLandscape: Bool, _ step: String) {
        let isTurned = NSPredicate { _, _ in (app.frame.width > app.frame.height) == isLandscape }
        let turned = XCTNSPredicateExpectation(predicate: isTurned, object: nil)
        XCTAssertEqual(
            XCTWaiter().wait(for: [turned], timeout: 10), .completed,
            "The app is not in \(isLandscape ? "landscape" : "portrait") \(step): \(app.frame)"
        )
    }
}
