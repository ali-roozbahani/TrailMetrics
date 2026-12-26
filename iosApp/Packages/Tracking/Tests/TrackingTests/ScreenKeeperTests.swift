//
//  ScreenKeeperTests.swift
//  TrackingTests
//
//  The screen stays on only while the Tracking screen is shown (design/tracking/spec.md, "Owner decisions").
//

import SwiftUI
import TestSupport
@testable import Tracking
import XCTest

@MainActor
private final class FakeIdleTimer: IdleTimer {
    var isIdleTimerDisabled: Bool

    init(isIdleTimerDisabled: Bool = false) {
        self.isIdleTimerDisabled = isIdleTimerDisabled
    }
}

@MainActor
final class ScreenKeeperTests: XCTestCase {

    func test_theIdleTimer_isOffWhileTheScreenIsShown_andOnAgainAfter() {
        let idleTimer = FakeIdleTimer()
        let keeper = ScreenKeeper(idleTimer: idleTimer)
        XCTAssertFalse(idleTimer.isIdleTimerDisabled, "Changed before the screen is shown")

        keeper.screenAppeared()
        XCTAssertTrue(idleTimer.isIdleTimerDisabled)

        keeper.screenDisappeared()
        XCTAssertFalse(idleTimer.isIdleTimerDisabled)
    }

    func test_aSecondAppearance_doesNotKeepTheScreenOnForGood() {
        let idleTimer = FakeIdleTimer()
        let keeper = ScreenKeeper(idleTimer: idleTimer)
        keeper.screenAppeared()
        keeper.screenAppeared()

        keeper.screenDisappeared()

        XCTAssertFalse(idleTimer.isIdleTimerDisabled)
    }

    func test_aTimerThatWasOffBefore_staysOff_andADisappearanceAloneChangesNothing() {
        let idleTimer = FakeIdleTimer(isIdleTimerDisabled: true)
        let keeper = ScreenKeeper(idleTimer: idleTimer)
        keeper.screenDisappeared()
        XCTAssertTrue(idleTimer.isIdleTimerDisabled)

        keeper.screenAppeared()
        keeper.screenDisappeared()

        XCTAssertTrue(idleTimer.isIdleTimerDisabled)
    }

    func test_aViewThatKeepsTheScreenOn_doesSoFromItsAppearanceToItsDisappearance() async {
        let idleTimer = FakeIdleTimer()
        let host = UIHostingController(rootView: Text(verbatim: "Tracking").keepsScreenOn(idleTimer: idleTimer))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        window.rootViewController = host
        window.isHidden = false
        host.view.layoutIfNeeded()
        await waitUntil { idleTimer.isIdleTimerDisabled }

        window.rootViewController = UIViewController()

        await waitUntil { !idleTimer.isIdleTimerDisabled }
    }
}
