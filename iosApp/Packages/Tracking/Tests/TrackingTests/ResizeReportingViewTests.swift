//
//  ResizeReportingViewTests.swift
//  Tracking
//

import UIKit
import XCTest
@testable import Tracking

@MainActor
final class ResizeReportingViewTests: XCTestCase {

    func test_eachNewSize_isToldOnce_andTheContentHasItAlready() {
        var told: [CGSize] = []
        let view = ResizeReportingView(content: UIView()) { told.append($0.bounds.size) }
        let (portrait, landscape) = (CGSize(width: 402, height: 874), CGSize(width: 874, height: 402))

        for size in [portrait, portrait, landscape, portrait] {
            view.frame.size = size
            view.setNeedsLayout()
            view.layoutIfNeeded()
        }

        XCTAssertEqual(told, [portrait, landscape, portrait])
    }
}
