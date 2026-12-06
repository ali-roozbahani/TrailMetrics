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
        let report = FirstReport()
        let wait = Task { @MainActor in
            await waitUntil(timeout: .seconds(30)) { false }
        }
        wait.cancel()

        // Only the wait's own cancellation failure is expected; the timing assertion below stays strict.
        // The matcher runs when the wait calls XCTFail, so it notes the moment the wait reported. XCTest
        // records the issue after the matcher, and that once took 30 s on a CI runner (run 47703345786:
        // matched at +0.2 ms, recorded at +30.4 s), so the clock stops at the report, not at the recording.
        let options = XCTExpectedFailure.Options()
        options.issueMatcher = { issue in
            guard issue.compactDescription.contains("cancelled") else { return false }
            report.note(clock.now)
            return true
        }
        XCTExpectFailure("a cancelled wait reports that its condition was not met", options: options)
        await wait.value

        // A spinning wait reports "Condition not met" at its 30 s deadline, which the matcher rejects, so no
        // time is noted and the test fails. 10 s leaves room for a loaded runner (a local run took 0.9 s).
        guard let reportedAt = report.time else {
            XCTFail("the cancelled wait did not report its cancellation")
            return
        }
        XCTAssertLessThan(reportedAt - started, .seconds(10))
    }

    func test_waitUntil_cancelledTask_conditionAlreadyTrue_returnsWithoutFailure() async {
        let wait = Task { @MainActor in
            await waitUntil { true }
        }
        wait.cancel()

        await wait.value
    }
}

/// The time of the first accepted issue. The matcher is a plain closure that XCTest may call on any
/// thread, so the time is kept behind a lock rather than on an assumed actor.
private final class FirstReport: @unchecked Sendable {
    private let lock = NSLock()
    private var noted: ContinuousClock.Instant?

    var time: ContinuousClock.Instant? {
        lock.withLock { noted }
    }

    func note(_ instant: ContinuousClock.Instant) {
        lock.withLock {
            if noted == nil {
                noted = instant
            }
        }
    }
}
