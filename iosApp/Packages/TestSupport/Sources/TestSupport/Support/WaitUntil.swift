//
//  WaitUntil.swift
//  TestSupport
//

import XCTest

/// The timeout of the first `waitUntil` in a test process, used instead of a shorter `timeout`.
/// The first test after a freshly booted CI simulator has stalled once for 52.9 s (it usually
/// takes under 1.1 s, later tests under 0.1 s), so the first wait gets a little over twice
/// that. Every later wait keeps its own `timeout`, so a hung wait still fails fast there.
private let coldStartTimeout: Duration = .seconds(120)

/// The default `timeout` of `waitUntil` and `waitUntilOnlyReference`: 10 s, the bound `tm-testing`
/// gives every UI-test wait (D5, `waitForExistence(timeout: 10)`). The old 2 s failed on loaded CI
/// runners ("Condition not met within 2.0 seconds", 14.3 s and 29.9 s tests) with no code change.
/// A wait that succeeds returns as soon as its condition holds, so only a failing wait is slower.
public let defaultWaitTimeout: Duration = .seconds(10)

/// Whether a `waitUntil` has started in this test process. Each package's `xcodebuild test`
/// is its own process, so each package's first wait gets `coldStartTimeout`.
@MainActor private var hasWaitStarted = false

/// Suspends until `condition` is true, polling on the main actor, or fails the test after
/// `timeout` (at least `coldStartTimeout` for the first wait in the process). A cancelled task ends
/// the wait at once and fails the test if the condition does not hold yet. For ViewModel
/// work started in a fire-and-forget `Task { }` that a test can't `await` directly. Wait on an
/// observable outcome (published state, a fake's recorded calls), never on a fixed delay.
@MainActor
public func waitUntil(
    timeout: Duration = defaultWaitTimeout,
    file: StaticString = #filePath,
    line: UInt = #line,
    _ condition: () -> Bool
) async {
    let effectiveTimeout = hasWaitStarted ? timeout : max(timeout, coldStartTimeout)
    hasWaitStarted = true
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: effectiveTimeout)
    while !condition() {
        guard clock.now < deadline else {
            XCTFail("Condition not met within \(effectiveTimeout)", file: file, line: line)
            return
        }
        do {
            try await Task.sleep(for: .milliseconds(10))
        } catch {
            // Task.sleep throws only when the task is cancelled; polling on would spin without a pause.
            XCTFail("Wait cancelled before the condition was met", file: file, line: line)
            return
        }
    }
}

/// Suspends until the caller's reference is the only strong one left to `object`, or fails like
/// `waitUntil`. A ViewModel's fire-and-forget `Task { }`s (the loads in `init`, a save) capture
/// `self` strongly until they finish, so this waits until each one has run its last line, for
/// example the `emit` in its `catch`, when nothing else can be observed yet (no events consumer).
/// The caller must hold no other reference (not a subject struct that keeps the object too).
@MainActor
public func waitUntilOnlyReference<Object: AnyObject>(
    _ object: inout Object,
    timeout: Duration = defaultWaitTimeout,
    file: StaticString = #filePath,
    line: UInt = #line
) async {
    await waitUntil(timeout: timeout, file: file, line: line) { isKnownUniquelyReferenced(&object) }
}
