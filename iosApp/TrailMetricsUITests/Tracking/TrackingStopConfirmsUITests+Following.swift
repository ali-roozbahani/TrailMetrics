//
//  TrackingStopConfirmsUITests+Following.swift
//  TrailMetricsUITests
//

import XCTest

// Whether the camera reaches the location (design/tracking/spec.md, tracking.recording-2d), and that the map shows no
// location while there is none (tracking.waiting, tracking.not-started).
extension TrackingStopConfirmsUITests {

    /// The fix comes at once, so the first path the screen sees has two points already, as a restored one has.
    @MainActor
    func test_aSessionWhoseFirstFixComesAtOnce_isFollowed_andStaysInItsPlaceWhilePaused() throws {
        let app = launchedRecordingWithoutARoute(scenario: "LocationIssueThenFailedSessionSave")
        let enabled = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "isEnabled == true"), object: app.buttons["Pause"]
        )
        XCTAssertEqual(XCTWaiter().wait(for: [enabled], timeout: 10), .completed, "The first fix did not come")
        let middle = middleOfFreeMap(in: app)

        try expectLocation(at: middle, in: app, "while recording")
        app.buttons["Pause"].tap()
        XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 10), "The session did not pause")
        try expectLocation(at: middle, in: app, "while paused")
        app.buttons["Resume"].tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 10), "The session did not resume")
        try expectLocation(at: middle, in: app, "after Resume")
    }

    @MainActor
    func test_aRestoredSession_showsItsWholePath_andResumeFollowsTheLocationWithoutAFix() throws {
        let app = launchedWithRestoredSession()
        let middle = middleOfFreeMap(in: app)
        // The path goes 200 m north, so its middle is in the middle and the location at its upper end.
        let northOfTheMiddle = try locationAbove(middle, in: app)
        XCTAssertLessThan(northOfTheMiddle, middle.y - 40, "The restored path is not shown whole")

        resumeRestoredSession(in: app)

        try expectLocation(at: middle, in: app, "after Resume")
    }

    @MainActor
    func test_aMapMovedByHand_staysWhereItIsOnResume() throws {
        let app = launchedWithRestoredSession()
        app.panTrackingMap()

        resumeRestoredSession(in: app)

        XCTAssertTrue(app.buttons["Re-center"].exists, "Resume took Re-center away")
        app.buttons["Re-center"].tap()
        try expectLocation(at: middleOfFreeMap(in: app), in: app, "after Re-center")
        app.panTrackingMap()
        app.buttons["Pause"].tap()
        resumeRestoredSession(in: app)
        XCTAssertFalse(try isLocation(at: middleOfFreeMap(in: app), in: app), "Resume moved the map back")
    }

    /// Scenario GenerateTwice: no fix comes.
    @MainActor
    func test_whileWaitingForTheFirstFix_theMapShowsNoLocation_inEitherView() throws {
        let app = launchedRecordingWithoutARoute(scenario: "GenerateTwice")
        XCTAssertTrue(app.staticTexts["Finding your location…"].exists, "The session does not wait for a fix")

        // The map has drawn itself for the other view by the time the button names this one.
        app.buttons["Switch to 3D"].tap()
        XCTAssertTrue(app.buttons["Switch to 2D"].waitForExistence(timeout: 10))
        try expectNoLocation(around: CGPoint(x: app.frame.midX, y: app.frame.height * 0.68), in: app, "in 3D")
        app.buttons["Switch to 2D"].tap()
        XCTAssertTrue(app.buttons["Switch to 3D"].waitForExistence(timeout: 10))
        try expectNoLocation(around: middleOfFreeMap(in: app), in: app, "in 2D")

        // Paused before its first fix, under the sheet: still no location.
        app.buttons["Stop"].tap()
        expectStopSheet(in: app)
        app.staticTexts["Stop tracking?"].swipeDown(velocity: .fast)
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 10), "Closing the sheet did not record on")
        try expectNoLocation(around: middleOfFreeMap(in: app), in: app, "after the stop sheet")
    }

    @MainActor
    func test_whenRecordingCouldNotStart_theMapShowsNoLocation() throws {
        let app = launchedRecordingWithoutARoute(scenario: "NoLocationAtFirst")
        app.buttons["uitest.probe.release"].tap()
        XCTAssertTrue(app.trackingStartButton.waitForExistence(timeout: 10), "Start is not offered")
        XCTAssertFalse(app.trackingZoomInButton.exists, "The zoom buttons are there without a session")

        try expectNoLocation(around: middleOfFreeMap(in: app, above: "Start"), in: app, "in tracking.not-started")

        app.trackingStartButton.tap()
        XCTAssertTrue(app.buttons["Stop"].waitForExistence(timeout: 10), "Start did not record")
        try expectLocation(at: middleOfFreeMap(in: app), in: app, "after the first fix")
    }

    // MARK: - Helpers

    /// Starts a session from Route without a route, with one activity type.
    @MainActor
    func launchedRecordingWithoutARoute(scenario: String) -> XCUIApplication {
        let app = XCUIApplication.launched(scenario: scenario)
        app.chooseRouteActivityType("Running")
        let routeStart = app.buttons["route.startWithoutRouteButton"]
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: routeStart)
        XCTAssertEqual(XCTWaiter().wait(for: [enabled], timeout: 10), .completed, "Start not enabled on Route")
        routeStart.tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 10), "The session did not start")
        return app
    }

    /// The y of the location on the vertical line through `point`, somewhere above it.
    @MainActor
    private func locationAbove(_ point: CGPoint, in app: XCUIApplication) throws -> CGFloat {
        let deadline = Date().addingTimeInterval(10)
        let top = app.buttons["Back"].frame.maxY
        while Date() < deadline {
            let pixels = try ScreenPixels(uprightScreen: .main)
            if let found = stride(from: top, to: point.y, by: 2).first(where: {
                pixels.isLocation(at: CGPoint(x: point.x, y: $0))
            }) { return found }
        }
        XCTFail("No location above \(point)")
        return point.y
    }

    /// Nothing within the marker's size of `point` has the location's color. The Google logo is there, so the map is
    /// drawn.
    @MainActor
    private func expectNoLocation(around point: CGPoint, in app: XCUIApplication, _ step: String) throws {
        XCTAssertTrue(app.buttons["Google Maps"].firstMatch.waitForExistence(timeout: 10), "No map \(step)")
        let pixels = try ScreenPixels(uprightScreen: .main)
        for offsetX in stride(from: -12.0, through: 12, by: 4) {
            for offsetY in stride(from: -12.0, through: 12, by: 4) {
                let place = CGPoint(x: point.x + offsetX, y: point.y + offsetY)
                XCTAssertFalse(pixels.isLocation(at: place), "The map shows a location at \(place) \(step)")
            }
        }
    }
}
