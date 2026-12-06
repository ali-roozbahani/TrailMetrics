//
//  WaitUntilCancellationTests.swift
//  HistoryTests
//

import TestSupport
import XCTest

/// `waitUntil` lives in `TestSupport`, which has no test target of its own; History's tests link it.
@MainActor
final class WaitUntilCancellationTests: XCTestCase {

    func test_waitUntil_cancelledTask_stopsPromptlyAndReportsTheUnmetCondition() async {
        let clock = ContinuousClock()
        let started = clock.now
        let wait = Task { @MainActor in
            await waitUntil(timeout: .seconds(30)) { false }
        }
        wait.cancel()

        // Only the wait's own cancellation failure is expected; the timing assertion below stays strict.
        let options = XCTExpectedFailure.Options()
        options.issueMatcher = { $0.compactDescription.contains("cancelled") }
        XCTExpectFailure("a cancelled wait reports that its condition was not met", options: options)
        await wait.value

        // A spinning wait runs to its 30 s deadline; 10 s leaves room for a loaded runner (a local run took 0.9 s).
        XCTAssertLessThan(clock.now - started, .seconds(10))
    }

    func test_waitUntil_cancelledTask_conditionAlreadyTrue_returnsWithoutFailure() async {
        let wait = Task { @MainActor in
            await waitUntil { true }
        }
        wait.cancel()

        await wait.value
    }
}
