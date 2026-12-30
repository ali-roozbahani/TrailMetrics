//
//  TrackingStopConfirmsUITests+Map.swift
//  TrailMetricsUITests
//

import XCTest

// The camera of the Tracking map (design/tracking/spec.md, tracking.recording-2d, tracking.recording-3d and
// tracking.map-moved) on the restored session of 200 m due north. The map tells XCUITest nothing about its camera, so
// the tests read the screen: the location's blue where the camera has to keep it, and the recorded line under it, which
// is the longer the closer the zoom.
extension TrackingStopConfirmsUITests {

    @MainActor
    func test_aPan_stopsTheFollowing_untilRecenter() throws {
        let app = launchedWithRestoredSession()
        XCTAssertFalse(app.buttons["Re-center"].exists, "Re-center before the map was moved")

        app.panTrackingMap()
        let recenter = app.buttons["Re-center"]
        XCTAssertLessThanOrEqual(recenter.frame.maxY, app.buttons["Resume"].frame.minY, "Re-center covers the controls")
        app.assertTrackingLogoIsAbove(app.buttons["Resume"].frame, state: "map moved")
        assertLogoIsClearOfRecenter(in: app)
        recenter.tap()

        try expectLocation(at: middleOfFreeMap(in: app), in: app, "after Re-center")
        XCTAssertFalse(recenter.exists, "Re-center is still there")

        app.panTrackingMap()
        XCTAssertFalse(try isLocation(at: middleOfFreeMap(in: app), in: app), "The camera did not stay")
    }

    @MainActor
    func test_theZoomButtons_areAboveTheControls_andKeepFollowingAtTheNewZoom() throws {
        let app = launchedWithRestoredSession()
        app.panTrackingMap()
        let (zoomIn, zoomOut) = (app.trackingZoomInButton, app.trackingZoomOutButton)
        let (first, second, stop) = (zoomIn.frame, zoomOut.frame, app.buttons["Stop"].frame)
        for button in [first, second] {
            XCTAssertEqual(button.width, 44, accuracy: 1)
            XCTAssertEqual(button.height, 44, accuracy: 1)
            XCTAssertEqual(button.maxX, stop.maxX, accuracy: 1, "Not level with the controls' end")
        }
        XCTAssertEqual(first.maxY, second.minY, accuracy: 1, "The two are not one group")
        XCTAssertEqual(second.maxY, stop.minY - 8, accuracy: 1, "Not directly above the controls")
        let recenter = app.buttons["Re-center"]
        XCTAssertEqual(recenter.frame.maxX, first.minX - 8, accuracy: 1, "Re-center is not left of them")
        XCTAssertEqual(recenter.frame.maxY, second.maxY, accuracy: 1, "Re-center's bottom edge")

        zoomOut.tap()
        XCTAssertTrue(recenter.exists, "Zoom out started the following")
        recenter.tap()
        let middle = middleOfFreeMap(in: app)
        try expectLocation(at: middle, in: app, "after Re-center")
        var taps = 0
        while try isLineLong(under: middle, in: app), taps < 5 {
            zoomOut.tap()
            taps += 1
            try expectLocation(at: middle, in: app, "after Zoom out")
        }
        try expectLine(long: false, under: middle, in: app, "Zoom out did not zoom out")
        for _ in 0..<3 { zoomIn.tap() }
        try expectLine(long: true, under: middle, in: app, "Zoom in did not zoom in")
        try expectLocation(at: middle, in: app, "after Zoom in")
        XCTAssertFalse(recenter.exists, "A zoom button stopped the following")
    }

    /// Out with two-finger taps and in with a pinch, whose fingers so begin on the map and not on the card or a button.
    @MainActor
    func test_aZoomAlone_keepsFollowingAtTheNewZoom() throws {
        let app = launchedWithRestoredSession()
        app.panTrackingMap()
        app.buttons["Re-center"].tap()
        let middle = middleOfFreeMap(in: app)
        try expectLocation(at: middle, in: app, "after Re-center")
        XCTAssertTrue(try isLineLong(under: middle, in: app), "The line is short before the zoom")

        var taps = 0
        while try isLineLong(under: middle, in: app), taps < 5 {
            app.twoFingerTap()
            taps += 1
            try expectLocation(at: middle, in: app, "after zooming out")
        }
        try expectLine(long: false, under: middle, in: app, "The taps did not zoom out")
        XCTAssertFalse(app.buttons["Re-center"].exists, "Zooming out stopped the following")

        app.pinch(withScale: 4, velocity: 4)

        try expectLine(long: true, under: middle, in: app, "The pinch did not zoom in")
        try expectLocation(at: middle, in: app, "after the pinch")
        XCTAssertFalse(app.buttons["Re-center"].exists, "The pinch stopped the following")
    }

    @MainActor
    func test_the3DView_hasTheLocationInTheLowerThird_andTheButtonNamesTheOtherView() throws {
        let app = launchedWithRestoredSession()

        app.buttons["Switch to 3D"].tap()

        let backTo2D = app.buttons["Switch to 2D"]
        XCTAssertTrue(backTo2D.waitForExistence(timeout: 10), "The button does not name the other view")
        XCTAssertEqual(backTo2D.frame.width, 44, accuracy: 1)
        XCTAssertEqual(backTo2D.frame.height, 44, accuracy: 1)
        XCTAssertEqual(backTo2D.frame.maxX, app.frame.maxX - 12, accuracy: 1, "The button's margin")
        XCTAssertEqual(backTo2D.frame.midY, app.buttons["Back"].frame.midY, accuracy: 1, "Not level with Back")
        let lowerThird = CGPoint(x: app.frame.midX, y: app.frame.height * 0.68)
        try expectLocation(at: lowerThird, is3D: true, in: app, "in 3D")
        app.assertTrackingLogoIsAbove(app.buttons["Resume"].frame, state: "3D")

        app.panTrackingMap()
        app.buttons["Re-center"].tap()
        try expectLocation(at: lowerThird, is3D: true, in: app, "after Re-center in 3D")

        backTo2D.tap()
        try expectLocation(at: middleOfFreeMap(in: app), in: app, "back in 2D")
    }

    /// The picture of a save moves the camera; after the save failed the map follows as before it.
    @MainActor
    func test_afterAFailedSaveAndResume_theMapHasItsZoomAgain() throws {
        let app = launchedWithRestoredSession(scenario: "FailedSavesAtStop")
        // Re-center before Resume keeps the zoom of the whole path; Resume alone would follow at the usual one.
        app.panTrackingMap()
        app.buttons["Re-center"].tap()
        resumeRestoredSession(in: app)
        let middle = middleOfFreeMap(in: app)
        try expectLocation(at: middle, in: app, "after Re-center and Resume")
        XCTAssertTrue(try isLineLong(under: middle, in: app), "The line is short before the save")

        app.buttons["Stop"].tap()
        confirmAlert("Your recording may not be saved. Finish and save it before you close the app.", in: app)
        expectStopSheet(in: app)
        app.buttons["Save"].tap()
        confirmAlert("Something went wrong. Please try again.", in: app)
        app.buttons["tracking.stopSheetResumeButton"].tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 10), "The session did not resume")

        try expectLocation(at: middle, in: app, "after the failed save")
        XCTAssertTrue(try isLineLong(under: middle, in: app), "The map kept the picture's zoom")
    }

    @MainActor
    func test_recenter_atTheLargestTextSize_isClearOfTheLogoAndTheControls() {
        let app = launchedWithRestoredSession(additionalArguments: XCUIApplication.largestTextArguments)

        app.panTrackingMap()

        let recenter = app.buttons["Re-center"].frame
        XCTAssertTrue(app.frame.contains(recenter), "Re-center leaves the screen: \(recenter)")
        XCTAssertLessThanOrEqual(recenter.maxY, app.buttons["Resume"].frame.minY, "Re-center covers the controls")
        assertLogoIsClearOfRecenter(in: app)
        let (zoomIn, zoomOut) = (app.trackingZoomInButton.frame, app.trackingZoomOutButton.frame)
        XCTAssertLessThanOrEqual(recenter.maxX, zoomOut.minX, "Re-center covers the zoom buttons")
        XCTAssertGreaterThan(zoomIn.minY, app.buttons["Switch to 3D"].frame.maxY, "They reach the 2D/3D button")
    }

    // MARK: - Helpers

    @MainActor
    private func assertLogoIsClearOfRecenter(in app: XCUIApplication) {
        let (logo, recenter) = (app.buttons["Google Maps"].firstMatch.frame, app.buttons["Re-center"].frame)
        XCTAssertFalse(logo.intersects(recenter), "Re-center at \(recenter) covers the logo at \(logo)")
    }

    /// Where 2D keeps the location: the middle between the Back row and the logo's gap above the controls.
    @MainActor
    func middleOfFreeMap(in app: XCUIApplication, above control: String = "Stop") -> CGPoint {
        // The map's Start, not those of the Route screen under this one.
        let button = control == "Start" ? app.trackingStartButton : app.buttons[control]
        return CGPoint(x: app.frame.midX, y: (app.buttons["Back"].frame.maxY + button.frame.minY - 8) / 2)
    }

    @MainActor
    func isLocation(at point: CGPoint, in app: XCUIApplication) throws -> Bool {
        try ScreenPixels(uprightScreen: .main).isLocation(at: point)
    }

    @MainActor
    private func isTiltedLocation(at point: CGPoint) throws -> Bool {
        try ScreenPixels(uprightScreen: .main).isTiltedLocation(at: point)
    }

    @MainActor
    func expectLocation(
        at point: CGPoint, is3D: Bool = false, in app: XCUIApplication, _ step: String
    ) throws {
        let deadline = Date().addingTimeInterval(10)
        while try !(is3D ? isTiltedLocation(at: point) : isLocation(at: point, in: app)) {
            guard Date() < deadline else {
                let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                picture.lifetime = .keepAlways
                add(picture)
                XCTFail("The location is not at \(point) \(step)")
                return
            }
        }
    }

    @MainActor
    private func expectLine(
        long: Bool, under location: CGPoint, in app: XCUIApplication, _ message: String
    ) throws {
        let deadline = Date().addingTimeInterval(10)
        while try isLineLong(under: location, in: app) != long {
            guard Date() < deadline else {
                XCTFail(message)
                return
            }
        }
    }

    /// Whether the recorded line goes on for 120 points under the location: 200 m at the restored path's zoom do, at
    /// the zoom of a picture (15 at most) they end after 70.
    @MainActor
    private func isLineLong(under location: CGPoint, in app: XCUIApplication) throws -> Bool {
        let pixels = try ScreenPixels(uprightScreen: .main)
        let end = CGPoint(x: location.x, y: location.y + 160)
        return pixels.coverage(of: .primary(dark: false), from: location, to: end) > 0.9
    }
}

extension ScreenPixels {
    /// Whether the pixel at `point` (points) has the color of the location, `location` of design/tokens.json, light.
    func isLocation(at point: CGPoint) -> Bool {
        matches(
            column: Int(point.x * scale), row: Int(point.y * scale), color: TokenColor(hex: "#1a73e8"), tolerance: 24
        )
    }

    /// Whether the 3D arrow points up at `point`: its light face (`location` with white at .28) is on the left of the
    /// point and its dark one (black at .16) on the right.
    func isTiltedLocation(at point: CGPoint) -> Bool {
        let row = Int(point.y * scale)
        return matches(column: Int((point.x - 4) * scale), row: row, color: TokenColor(hex: "#5a9aee"), tolerance: 24)
            && matches(column: Int((point.x + 4) * scale), row: row, color: TokenColor(hex: "#1661c3"), tolerance: 24)
    }
}
