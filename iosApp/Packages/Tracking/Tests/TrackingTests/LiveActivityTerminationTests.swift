//
//  LiveActivityTerminationTests.swift
//  TrackingTests
//
//  The wait of `LiveActivityTermination` (what `applicationWillTerminate(_:)` runs): the ends run off the main actor
//  and are waited for, and a wait that runs out returns instead of holding the terminating main thread. The ends
//  through ActivityKit, and whether iOS calls `applicationWillTerminate(_:)` at all, are a human check on a device.
//

@testable import Tracking
import XCTest

final class LiveActivityTerminationTests: XCTestCase {

    @MainActor
    func test_endsThatFinish_areWaitedFor_fromTheMainThread() {
        let ended = Counter()

        let finished = LiveActivityTermination.endAll(ending: { ended.increment() }, waitSeconds: 5)

        XCTAssertTrue(finished)
        XCTAssertEqual(ended.value, 1, "The return came before the ends ran")
    }

    @MainActor
    func test_endsThatDoNotFinish_returnFalseOnceTheWaitRunsOut() {
        let gate = Gate()
        let started = Date()

        let finished = LiveActivityTermination.endAll(ending: { await gate.wait() }, waitSeconds: 0.2)

        XCTAssertFalse(finished)
        XCTAssertLessThan(Date().timeIntervalSince(started), 4, "The wait held the main thread past its limit")
        gate.open()
    }

    func test_theWaitStaysWithinTheTimeUIKitGivesTheTermination() {
        XCTAssertLessThan(LiveActivityTermination.waitSeconds, 5)
    }
}

/// A count written from the detached task and read by the test after the wait.
private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    var value: Int { lock.withLock { count } }

    func increment() { lock.withLock { count += 1 } }
}

/// Holds the ends until `open()`, so the test can make them outlast the wait and still release them at its end.
private final class Gate: @unchecked Sendable {
    private let lock = NSLock()
    private var isOpen = false
    private var waiter: CheckedContinuation<Void, Never>?

    func wait() async {
        await withCheckedContinuation { continuation in
            let resumeNow: Bool = lock.withLock {
                if isOpen { return true }
                waiter = continuation
                return false
            }
            if resumeNow { continuation.resume() }
        }
    }

    func open() {
        let continuation: CheckedContinuation<Void, Never>? = lock.withLock {
            isOpen = true
            defer { waiter = nil }
            return waiter
        }
        continuation?.resume()
    }
}
