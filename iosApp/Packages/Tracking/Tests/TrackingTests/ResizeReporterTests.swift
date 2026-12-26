//
//  ResizeReporterTests.swift
//  Tracking
//

import UIKit
import XCTest
@testable import Tracking

@MainActor
final class ResizeReporterTests: XCTestCase {

    func test_eachNewSizeOfTheView_isToldOnce_andTheViewHasItAlready() {
        let view = UIView()
        var told: [CGSize] = []
        let reporter = ResizeReporter(in: view) { [weak view] in told.append(view?.bounds.size ?? .zero) }
        let (portrait, landscape) = (CGSize(width: 402, height: 874), CGSize(width: 874, height: 402))

        for size in [portrait, portrait, landscape, portrait] {
            view.frame.size = size
            reporter.setNeedsLayout()
            view.layoutIfNeeded()
        }

        XCTAssertEqual(told, [portrait, landscape, portrait])
    }

    func test_theReporter_takesNoTouches() {
        let view = UIView(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let reporter = ResizeReporter(in: view) {}

        XCTAssertFalse(reporter.isUserInteractionEnabled)
        XCTAssertIdentical(view.hitTest(CGPoint(x: 200, y: 400), with: nil), view)
    }
}
