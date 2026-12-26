//
//  ScreenOrientationsTests.swift
//  TrackingTests
//
//  Only the Tracking screen turns with the phone (design/tracking/spec.md, "Layout").
//

import SwiftUI
import TestSupport
@testable import Tracking
import XCTest

@MainActor
final class ScreenOrientationsTests: XCTestCase {

    func test_onlyTheTrackingScreen_mayTurnToLandscape_andNeverUpsideDown() {
        XCTAssertEqual(allowedOrientations(isTrackingShown: false), .portrait)
        XCTAssertEqual(allowedOrientations(isTrackingShown: true), [.portrait, .landscapeLeft, .landscapeRight])
    }

    func test_theApp_startsInPortrait() {
        XCTAssertEqual(ScreenOrientations { _ in }.allowed, .portrait)
    }

    func test_theDirections_changeWithTheScreen_andTheSystemIsToldEachTime() {
        var told: [UIInterfaceOrientationMask] = []
        let orientations = ScreenOrientations { told.append($0) }
        let screen = TurningScreen(orientations: orientations)

        screen.appeared()
        XCTAssertEqual(orientations.allowed, .allButUpsideDown)
        screen.disappeared()

        XCTAssertEqual(orientations.allowed, .portrait)
        XCTAssertEqual(told, [.allButUpsideDown, .portrait])
    }

    func test_aSecondAppearance_doesNotKeepTheAppTurningForGood() {
        var told = 0
        let orientations = ScreenOrientations { _ in told += 1 }
        let screen = TurningScreen(orientations: orientations)
        screen.disappeared()
        screen.appeared()
        screen.appeared()

        screen.disappeared()
        screen.disappeared()

        XCTAssertEqual(orientations.allowed, .portrait)
        XCTAssertEqual(told, 2, "The system is asked again only when something changed")
    }

    /// SwiftUI can report the new screen before the old one went.
    func test_aTrackingScreenThatReplacesAnother_mayStillTurn() {
        let orientations = ScreenOrientations { _ in }
        let (old, new) = (TurningScreen(orientations: orientations), TurningScreen(orientations: orientations))
        old.appeared()
        new.appeared()

        old.disappeared()
        XCTAssertEqual(orientations.allowed, .allButUpsideDown)
        new.disappeared()

        XCTAssertEqual(orientations.allowed, .portrait)
    }

    func test_aViewThatTurns_doesSoFromItsAppearanceToItsDisappearance() async {
        let orientations = ScreenOrientations { _ in }
        let host = UIHostingController(rootView: Text(verbatim: "Tracking").turnsWithThePhone(orientations))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        window.rootViewController = host
        window.isHidden = false
        host.view.layoutIfNeeded()
        await waitUntil { orientations.allowed == .allButUpsideDown }

        window.rootViewController = UIViewController()

        await waitUntil { orientations.allowed == .portrait }
    }
}
