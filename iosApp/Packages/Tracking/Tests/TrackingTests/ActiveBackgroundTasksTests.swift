//
//  ActiveBackgroundTasksTests.swift
//  TrackingTests
//
//  The "end a background task only once" bookkeeping, apart from UIApplication.
//

@testable import Tracking
import XCTest

@MainActor
final class ActiveBackgroundTasksTests: XCTestCase {
    func testAnActiveIdentifierEndsOnce() {
        let tasks = ActiveBackgroundTasks()
        tasks.insert(7)

        XCTAssertTrue(tasks.remove(7))
        XCTAssertFalse(tasks.remove(7))
    }

    func testAnUnknownIdentifierDoesNotEnd() {
        let tasks = ActiveBackgroundTasks()

        XCTAssertFalse(tasks.remove(3))
    }

    func testIdentifiersEndIndependently() {
        let tasks = ActiveBackgroundTasks()
        tasks.insert(1)
        tasks.insert(2)

        XCTAssertTrue(tasks.remove(1))
        XCTAssertTrue(tasks.remove(2))
    }
}
