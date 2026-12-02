//
//  SessionEndedNotificationDelegateTests.swift
//  TrackingTests
//
//  The notification delegate called the way UIKit calls it: through the Objective-C protocol requirement with a
//  completion handler. UIKit's own work after `didReceive` (`_updateSnapshotAndStateRestorationWithAction:`) needs the
//  main thread, and an `async` delegate method completes on the thread where it returns.
//

import Foundation
import ObjectiveC
@testable import Tracking
import UserNotifications
import XCTest

/// A coder with nothing in it: the stubs below override what the delegate reads, so `init(coder:)` decodes nothing.
private func emptyCoder() -> NSCoder {
    // swiftlint:disable:next force_try - a failure here is a broken test setup
    let data = try! NSKeyedArchiver.archivedData(withRootObject: NSNull(), requiringSecureCoding: false)
    // swiftlint:disable:next force_try - same
    let coder = try! NSKeyedUnarchiver(forReadingFrom: data)
    coder.requiresSecureCoding = false
    return coder
}

/// A `UNUserNotificationCenter` the delegate can be handed: `current()` needs an app bundle, which a package test
/// has not, and the delegate does not use the center. An allocated instance with no state does.
private func makeCenter() -> UNUserNotificationCenter {
    let instance = class_createInstance(UNUserNotificationCenter.self, 0) as AnyObject
    return unsafeDowncast(instance, to: UNUserNotificationCenter.self)
}

/// A `UNNotification` with a request of the test's choice: the class has no public initializer.
private final class StubNotification: UNNotification {
    private let stubRequest: UNNotificationRequest

    init(identifier: String) {
        let content = UNMutableNotificationContent()
        stubRequest = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        // swiftlint:disable:next force_unwrapping - the coder is the stub's own, `init(coder:)` accepts it
        super.init(coder: emptyCoder())!
    }

    required init?(coder: NSCoder) {
        fatalError("not used")
    }

    override var request: UNNotificationRequest { stubRequest }
}

/// A `UNNotificationResponse` over a stub notification.
private final class StubResponse: UNNotificationResponse {
    private let stubNotification: UNNotification

    init(identifier: String) {
        stubNotification = StubNotification(identifier: identifier)
        // swiftlint:disable:next force_unwrapping - the coder is the stub's own, `init(coder:)` accepts it
        super.init(coder: emptyCoder())!
    }

    required init?(coder: NSCoder) {
        fatalError("not used")
    }

    override var notification: UNNotification { stubNotification }
}

/// The counts and threads the delegate's callbacks were seen on.
private final class TapRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var taps = 0

    var tapCount: Int { lock.withLock { taps } }
    func record() { lock.withLock { taps += 1 } }
}

@MainActor
final class SessionEndedNotificationDelegateTests: XCTestCase {
    private let center = makeCenter()
    private let sessionEnded = SessionEndedNotifier.notificationIdentifier

    private func makeDelegate(_ recorder: TapRecorder) -> any UNUserNotificationCenterDelegate {
        SessionEndedNotificationDelegate(onTap: { recorder.record() })
    }

    /// Calls `didReceive` with its completion handler; returns whether the handler ran on the main thread.
    private func didReceiveCompletesOnMain(
        _ delegate: any UNUserNotificationCenterDelegate,
        identifier: String
    ) async -> Bool {
        await withCheckedContinuation { continuation in
            delegate.userNotificationCenter?(
                center,
                didReceive: StubResponse(identifier: identifier)
            ) {
                continuation.resume(returning: Thread.isMainThread)
            }
        }
    }

    func testDidReceiveCompletesOnTheMainThread() async {
        let isMain = await didReceiveCompletesOnMain(makeDelegate(TapRecorder()), identifier: sessionEnded)
        XCTAssertTrue(isMain, "UIKit's completion of didReceive needs the main thread")
    }

    func testDidReceiveForAnotherIdentifierCompletesOnTheMainThread() async {
        let isMain = await didReceiveCompletesOnMain(makeDelegate(TapRecorder()), identifier: "other")
        XCTAssertTrue(isMain)
    }

    func testWillPresentCompletesOnTheMainThread() async {
        let delegate = makeDelegate(TapRecorder())
        let isMain: Bool = await withCheckedContinuation { continuation in
            delegate.userNotificationCenter?(
                center,
                willPresent: StubNotification(identifier: sessionEnded)
            ) { _ in
                continuation.resume(returning: Thread.isMainThread)
            }
        }
        XCTAssertTrue(isMain)
    }

    func testWillPresentShowsOnlyTheSessionEndedNotification() async {
        let delegate = makeDelegate(TapRecorder())
        let shown: UNNotificationPresentationOptions = await withCheckedContinuation { continuation in
            delegate.userNotificationCenter?(center, willPresent: StubNotification(identifier: sessionEnded)) {
                continuation.resume(returning: $0)
            }
        }
        let hidden: UNNotificationPresentationOptions = await withCheckedContinuation { continuation in
            delegate.userNotificationCenter?(center, willPresent: StubNotification(identifier: "other")) {
                continuation.resume(returning: $0)
            }
        }
        XCTAssertEqual(shown, [.banner, .list, .sound])
        XCTAssertEqual(hidden, [])
    }

    func testDidReceiveForTheSessionEndedNotificationRequestsTheTapOnce() async {
        let recorder = TapRecorder()
        _ = await didReceiveCompletesOnMain(makeDelegate(recorder), identifier: sessionEnded)
        XCTAssertEqual(recorder.tapCount, 1)
    }

    func testDidReceiveForAnotherNotificationRequestsNoTap() async {
        let recorder = TapRecorder()
        _ = await didReceiveCompletesOnMain(makeDelegate(recorder), identifier: "other")
        XCTAssertEqual(recorder.tapCount, 0)
    }
}
