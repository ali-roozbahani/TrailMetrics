//
//  LogErrorNameTests.swift
//  TrackingTests
//

import Foundation
@testable import Tracking
import XCTest

final class LogErrorNameTests: XCTestCase {

    private enum PlannedError: Error {
        case second
        case first
    }

    func testAFoundationErrorIsNamedByItsDomainAndCodeAndNotItsMessage() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
        let error: Error
        do {
            try FileManager.default.removeItem(atPath: path)
            return XCTFail("removing a missing file did not fail")
        } catch let caught {
            error = caught
        }

        let name = logName(of: error)

        XCTAssertEqual(name, "NSCocoaErrorDomain \(CocoaError.fileNoSuchFile.rawValue)")
        XCTAssertFalse(name.contains(path))
        XCTAssertTrue(error.localizedDescription.contains((path as NSString).lastPathComponent))
    }

    func testASwiftErrorIsNamedByItsTypeAndCase() {
        XCTAssertTrue(logName(of: PlannedError.first).hasSuffix("PlannedError 1"))
    }
}
