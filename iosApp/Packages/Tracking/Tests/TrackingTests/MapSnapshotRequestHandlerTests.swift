//
//  MapSnapshotRequestHandlerTests.swift
//  TrackingTests
//
//  The Finish snapshot request of the tracking map (`MapSnapshotRequestHandler`, owner decision of 2026-12-08): a
//  request id is handled once, `cancel()` drops a result still being written, a result whose request is no longer
//  current is dropped, and the request is reset only after the write, right before the delivery. The writes are the
//  test's (`HeldSnapshotWrites`): each waits until the test releases it with a path.
//

@testable import Tracking
import UIKit
import XCTest

@MainActor
final class MapSnapshotRequestHandlerTests: XCTestCase {

    private let writes = HeldSnapshotWrites()
    private var renders = 0
    /// What the handler did, in order: `reset`, `deliver <path>`, `discard <path>`.
    private var log: [String] = []

    private func makeHandler() -> MapSnapshotRequestHandler {
        MapSnapshotRequestHandler(
            write: { [writes] _ in await writes.write() },
            discard: { [weak self] path in await self?.record("discard \(path ?? "nil")") }
        )
    }

    private func record(_ entry: String) {
        log.append(entry)
    }

    private func handle(
        _ requestID: UUID?,
        on handler: MapSnapshotRequestHandler,
        prepare: @escaping @MainActor () async -> Void = {}
    ) {
        handler.handle(
            requestID: requestID,
            prepare: prepare,
            render: { [weak self] in
                self?.renders += 1
                return UIImage()
            },
            resetRequest: { [weak self] in self?.record("reset") },
            deliver: { [weak self] path in self?.record("deliver \(path ?? "nil")") }
        )
    }

    /// Waits for `task` (a write and its delivery or drop) for at most 2 s: a handler that starts a write the test
    /// never releases fails the test here instead of hanging the run.
    private func finish(_ task: Task<Void, Never>?) async {
        guard let task else { return }
        let finished = expectation(description: "the snapshot request finished")
        Task {
            await task.value
            finished.fulfill()
        }
        await fulfillment(of: [finished], timeout: 2)
    }

    /// Lets the handler's tasks run until `condition` holds (a bounded number of yields).
    private func settle(until condition: () -> Bool) async {
        for _ in 0..<200 where !condition() {
            await Task.yield()
        }
    }

    func test_aRequestID_isHandledOnce_however_oftenTheViewUpdates() async {
        let handler = makeHandler()
        let request = UUID()

        handle(request, on: handler)
        handle(request, on: handler)
        await settle { writes.waiting == 1 }
        handle(request, on: handler)
        writes.release(path: "a.png")
        await finish(handler.task)

        XCTAssertEqual(renders, 1, "The map was rendered again for a request already handled")
        XCTAssertEqual(writes.started, 1, "A request already handled was written again")
        XCTAssertEqual(log, ["reset", "deliver a.png"])
    }

    func test_theMap_isRendered_onlyAfterItsPreparation() async {
        let handler = makeHandler()
        let drawn = MapDrawnWait()

        handle(UUID(), on: handler, prepare: { await drawn.wait(atMost: .seconds(60)) })
        await settle { false }
        XCTAssertEqual(renders, 0, "The picture was taken before the map had drawn its new view")

        drawn.mapWasDrawn()
        await settle { writes.waiting == 1 }
        writes.release(path: "a.png")
        await finish(handler.task)
        XCTAssertEqual(renders, 1)
        XCTAssertEqual(log, ["reset", "deliver a.png"])
    }

    func test_cancel_duringThePreparation_endsIt_andRendersNothing() async {
        let handler = makeHandler()
        let drawn = MapDrawnWait()
        handle(UUID(), on: handler, prepare: { await drawn.wait(atMost: .seconds(60)) })
        await settle { false }

        handler.cancel()
        await finish(handler.task)

        XCTAssertEqual(renders, 0)
        XCTAssertEqual(log, [], "A cancelled request delivered a result or reset the request")
    }

    func test_noRequest_doesNothing() {
        let handler = makeHandler()

        handle(nil, on: handler)

        XCTAssertEqual(renders, 0)
        XCTAssertNil(handler.task, "A nil request started a write")
    }

    func test_cancel_onTeardown_dropsTheResult_andRemovesItsFile() async {
        let handler = makeHandler()
        handle(UUID(), on: handler)
        await settle { writes.waiting == 1 }

        handler.cancel()
        writes.release(path: "a.png")
        await finish(handler.task)

        XCTAssertEqual(log, ["discard a.png"], "A cancelled request delivered its result or reset the request")
    }

    func test_aResult_whoseRequestIsNoLongerCurrent_isDropped_andTheCurrentOneIsDelivered() async {
        let handler = makeHandler()
        handle(UUID(), on: handler)
        await settle { writes.waiting == 1 }
        let first = handler.task

        handle(UUID(), on: handler)
        await settle { writes.waiting == 2 }
        writes.release(path: "old.png")
        await finish(first)
        XCTAssertEqual(log, ["discard old.png"], "The replaced request's result was not dropped")

        writes.release(path: "new.png")
        await finish(handler.task)
        XCTAssertEqual(log, ["discard old.png", "reset", "deliver new.png"])
        XCTAssertEqual(renders, 2)
    }

    func test_theRequest_isResetOnlyAfterTheWrite_rightBeforeTheDelivery() async {
        let handler = makeHandler()
        handle(UUID(), on: handler)
        await settle { writes.waiting == 1 }

        XCTAssertEqual(log, [], "The request was reset before the snapshot was written")

        writes.release(path: nil)
        await finish(handler.task)
        XCTAssertEqual(
            log,
            ["reset", "deliver nil"],
            "A write that stored nothing is delivered as nil, after the reset"
        )
    }
}

/// The snapshot writes, released by the test: each `write()` waits until `release(path:)`, oldest first.
@MainActor
final class HeldSnapshotWrites {
    private var continuations: [CheckedContinuation<String?, Never>] = []
    private(set) var started = 0
    var waiting: Int { continuations.count }

    func write() async -> String? {
        started += 1
        return await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
            // The body runs at once, on the caller's actor: the main actor.
            MainActor.assumeIsolated { continuations.append(continuation) }
        }
    }

    func release(path: String?) {
        guard !continuations.isEmpty else {
            XCTFail("No write is waiting")
            return
        }
        continuations.removeFirst().resume(returning: path)
    }
}
