//
//  LiveActivityTerminationTests.swift
//  TrackingTests
//
//  What `applicationWillTerminate(_:)` runs (`LiveActivityTermination`): every Live Activity is ended, off the main
//  actor, and the result says whether that finished in time; a wait that runs out returns instead of holding the
//  terminating main thread. Device-only (the owner's measurement of 2026-11-29): whether iOS calls
//  `applicationWillTerminate(_:)`, and the end through ActivityKit (`ActivityKitTerminationClient`).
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

    @MainActor
    func test_termination_endsEveryLiveActivity_andReportsThatItFinishedInTime() {
        let client = FakeTerminationClient(existingIDs: ["own", "orphan"])

        let finished = LiveActivityTermination.endAllBeforeTermination(client: client, waitSeconds: 5)

        XCTAssertEqual(client.endedIDs, ["own", "orphan"], "Not every Live Activity was ended at termination")
        XCTAssertTrue(finished, "The ends were not reported as finished in time")
    }

    @MainActor
    func test_termination_whoseEndsOutlastTheWait_reportsThatItDidNotFinishInTime() {
        let gate = Gate()
        let client = FakeTerminationClient(existingIDs: ["own"], beforeEachEnd: { await gate.wait() })

        let finished = LiveActivityTermination.endAllBeforeTermination(client: client, waitSeconds: 0.2)

        XCTAssertFalse(finished, "Ends still held past the wait were reported as finished in time")
        gate.open()
    }
}

/// A `LiveActivityTerminationClient` that records the ids it ends, optionally holding each end first.
private final class FakeTerminationClient: LiveActivityTerminationClient, @unchecked Sendable {
    private let lock = NSLock()
    private let ids: [String]
    private let beforeEachEnd: @Sendable () async -> Void
    private var ended: [String] = []

    init(existingIDs: [String], beforeEachEnd: @escaping @Sendable () async -> Void = {}) {
        self.ids = existingIDs
        self.beforeEachEnd = beforeEachEnd
    }

    var endedIDs: [String] { lock.withLock { ended } }

    func existingIDs() -> [String] { ids }

    func endImmediately(id: String) async {
        await beforeEachEnd()
        lock.withLock { ended.append(id) }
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
