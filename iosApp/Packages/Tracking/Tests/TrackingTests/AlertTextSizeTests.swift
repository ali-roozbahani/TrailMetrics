//
//  AlertTextSizeTests.swift
//  TrackingTests
//
//  That the size reaches the alert, and goes with it: TrackingStopConfirmsUITests+Landscape.
//

@testable import Tracking
import UIKit
import XCTest

final class AlertTextSizeTests: XCTestCase {

    func test_inLandscape_anAlertHasNoLargerTextThanTheSmallestAccessibilitySize() {
        for chosen in [UIContentSizeCategory.accessibilityLarge, .accessibilityExtraExtraExtraLarge] {
            XCTAssertEqual(
                alertTextSize(isAlertShown: true, isLandscape: true, chosen: chosen), .accessibilityMedium
            )
        }
    }

    func test_aSizeThatFits_staysTheUsersOwn() {
        for chosen in [UIContentSizeCategory.extraSmall, .large, .extraExtraExtraLarge, .accessibilityMedium] {
            XCTAssertNil(alertTextSize(isAlertShown: true, isLandscape: true, chosen: chosen), chosen.rawValue)
        }
    }

    func test_inPortrait_andWithoutAnAlert_theSizeIsTheUsersOwn() {
        let largest = UIContentSizeCategory.accessibilityExtraExtraExtraLarge
        XCTAssertNil(alertTextSize(isAlertShown: true, isLandscape: false, chosen: largest))
        XCTAssertNil(alertTextSize(isAlertShown: false, isLandscape: true, chosen: largest))
    }
}
