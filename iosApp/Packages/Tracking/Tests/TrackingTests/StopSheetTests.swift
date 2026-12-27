//
//  StopSheetTests.swift
//  TrackingTests
//

@testable import Tracking
import XCTest

@MainActor
final class StopSheetTests: XCTestCase {

    func test_minimumDistance_isNeverShownBeforeItIsReached() {
        // 200 m is 0.1243 mi: "0.12 mi" would already be on the screen before the session can be saved.
        XCTAssertEqual(StopSheet.minimumDistance(locale: Locale(identifier: "en_US")), "0.13 mi")
        XCTAssertEqual(StopSheet.minimumDistance(locale: Locale(identifier: "en_IE")), "200 m")
    }
}
