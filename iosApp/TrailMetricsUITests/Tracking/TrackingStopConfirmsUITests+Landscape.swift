//
//  TrackingStopConfirmsUITests+Landscape.swift
//  TrailMetricsUITests
//

import XCTest

// The landscape layout of the Tracking screen (design/tracking/spec.md, "Layout", Landscape and Margins), what a turn
// of the phone keeps, and that every other screen stays portrait.
extension TrackingStopConfirmsUITests {

    private static let margin: CGFloat = 16
    private static let topMargin: CGFloat = 12

    // MARK: - The layout

    @MainActor
    func test_landscape_hasTheCardInTheMiddle_theControlsOnTheRight_andNothingUnderTheDynamicIsland() {
        let app = launchedWithRestoredSession()

        for orientation in [UIDeviceOrientation.landscapeLeft, .landscapeRight] {
            turn(app, to: orientation)
            let screen = app.frame
            let card = app.trackingMetricsCard.frame
            XCTAssertEqual(card.midX, screen.midX, accuracy: 1, "The card is not centred")
            XCTAssertEqual(card.width, 420, accuracy: 1, "The card's width")
            XCTAssertEqual(card.minY, Self.topMargin, accuracy: 1, "The card's top margin")
            XCTAssertLessThan(card.height, 80, "The card has more than one row")

            let (back, mapView) = (app.buttons["Back"].frame, app.buttons["Switch to 3D"].frame)
            XCTAssertEqual(back.minX, Self.margin, accuracy: 1, "Back's margin")
            XCTAssertEqual(back.minY, card.minY, accuracy: 1, "Back is not level with the card")
            XCTAssertEqual(mapView.maxX, screen.maxX - Self.margin, accuracy: 1, "The 2D/3D button's margin")
            XCTAssertEqual(mapView.minY, card.minY, accuracy: 1, "The 2D/3D button is not level with the card")
            let chip = app.staticTexts["Paused"].frame
            XCTAssertEqual(chip.midX, screen.midX, accuracy: 1, "The chip is not centred")
            XCTAssertGreaterThan(chip.minY, card.maxY, "The chip is not under the card")

            let (resume, stop) = (app.buttons["Resume"].frame, app.buttons["Stop"].frame)
            XCTAssertEqual(stop.maxX, screen.maxX - Self.margin, accuracy: 1, "The controls' right margin")
            XCTAssertEqual(stop.maxY, screen.maxY - Self.margin, accuracy: 1, "The controls' bottom margin")
            XCTAssertEqual(stop.maxX - resume.minX, 320, accuracy: 1, "The controls' width")
            XCTAssertEqual(resume.minY, stop.minY, accuracy: 1, "The controls are not side by side")
            let zoom = [app.trackingZoomInButton.frame, app.trackingZoomOutButton.frame]
            XCTAssertEqual(zoom[1].maxY, stop.minY - 8, accuracy: 1, "The zoom buttons are not above the controls")
            XCTAssertGreaterThan(zoom[0].minY, mapView.maxY, "The zoom buttons reach the 2D/3D button")
            assertLogoIsInTheBottomLeftCorner(in: app)
            let parts = [card, back, mapView, chip, resume, stop, logo(in: app)] + zoom
            assertNothingIsUnderTheDynamicIsland(parts, in: app)
        }
    }

    @MainActor
    func test_landscape_atTheLargestTextSize_nothingCoversAnything() {
        let app = launchedWithRestoredSession(additionalArguments: XCUIApplication.largestTextArguments)
        app.panTrackingMap()
        turn(app, to: .landscapeRight)

        let parts = [
            app.trackingMetricsCard, app.buttons["Back"], app.buttons["Switch to 3D"], app.staticTexts["Paused"],
            app.buttons["Re-center"], app.buttons["Resume"], app.buttons["Stop"], app.buttons["Google Maps"].firstMatch,
            app.trackingZoomInButton, app.trackingZoomOutButton
        ]
        for (index, part) in parts.enumerated() {
            XCTAssertTrue(app.frame.contains(part.frame), "\(part) leaves the screen: \(part.frame)")
            for other in parts[(index + 1)...] {
                XCTAssertFalse(
                    part.frame.intersects(other.frame), "\(part) at \(part.frame), \(other) at \(other.frame)"
                )
            }
        }
        assertNothingIsUnderTheDynamicIsland(parts.map(\.frame), in: app)
    }

    @MainActor
    func test_landscape_theStopSheet_isCentredAndAtMost420Wide_andEveryAnswerCanBeReached() {
        let app = launchedWithRestoredSession()
        turn(app, to: .landscapeLeft)
        app.buttons["Stop"].tap()
        expectStopSheet(in: app)

        let (save, discard) = (app.buttons["Save"], app.buttons["Discard"])
        XCTAssertEqual(save.frame.midX, app.frame.midX, accuracy: 1, "The sheet is not centred")
        XCTAssertLessThanOrEqual(save.frame.width, 420 - 2 * 16 + 1, "The sheet is too wide")
        XCTAssertTrue(save.isHittable, "Save cannot be reached")
        XCTAssertTrue(discard.isHittable, "Discard cannot be reached")
        XCTAssertGreaterThan(app.staticTexts["Stop tracking?"].frame.minY, 0, "The sheet leaves the screen")
        XCTAssertLessThanOrEqual(discard.frame.maxY, app.frame.maxY, "Discard leaves the screen")
    }

    @MainActor
    func test_landscape_atTheLargestTextSize_theDiscardQuestionShowsAllOfItsText() {
        let app = launchedWithRestoredSession(additionalArguments: XCUIApplication.largestTextArguments)
        app.buttons["Stop"].tap()
        expectStopSheet(in: app)
        turn(app, to: .landscapeRight)
        let discard = app.buttons["Discard"]
        if !discard.isHittable { app.buttons["Save"].swipeUp() }
        let largestHeight = discard.frame.height
        discard.tap()

        let question = expectDiscardQuestion(in: app)
        let (text, answers) = (question.scrollViews.element(boundBy: 0), question.scrollViews.element(boundBy: 1))
        for part in question.staticTexts.allElementsBoundByIndex {
            XCTAssertTrue(text.frame.contains(part.frame), "\(part.label) at \(part.frame) is cut at \(text.frame)")
        }
        for answer in ["Cancel", "Discard"] {
            let button = question.buttons[answer].frame
            XCTAssertTrue(answers.frame.contains(button), "\(answer) at \(button) is cut at \(answers.frame)")
        }

        question.buttons["Cancel"].tap()
        expectStopSheet(in: app)
        let isLargeAgain = NSPredicate { _, _ in abs(discard.frame.height - largestHeight) < 1 }
        XCTAssertEqual(
            XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: isLargeAgain, object: nil)], timeout: 10),
            .completed, "The sheet did not get the user's text size back"
        )
    }

    @MainActor
    func test_landscape_theFinishCard_isCentredAndAtMost420Wide() throws {
        let app = XCUIApplication.launched(scenario: "FinishTwice")
        try app.addRouteWaypoints(count: 3)
        app.buttons["route.generateButton"].tap()
        XCTAssertTrue(app.routeStartButton.waitForExistence(timeout: 10), "The route's Start not shown")
        app.routeStartButton.tap()
        XCTAssertTrue(app.buttons["Finish"].waitForExistence(timeout: 10), "The route was not completed")

        turn(app, to: .landscapeLeft)

        let (discard, finish) = (app.buttons["Discard"].frame, app.buttons["Finish"].frame)
        XCTAssertEqual((discard.minX + finish.maxX) / 2, app.frame.midX, accuracy: 1, "The card is not centred")
        XCTAssertEqual(finish.maxX - discard.minX, 420 - 2 * 16, accuracy: 1, "The card's width")
        XCTAssertEqual(finish.maxY, app.frame.maxY - 2 * Self.margin, accuracy: 1, "The card's bottom margin")
        let title = app.staticTexts["Route completed"].frame
        XCTAssertGreaterThan(title.minY, app.trackingMetricsCard.frame.maxY, "The two cards meet")
        XCTAssertLessThan(logo(in: app).maxX, discard.minX, "The card covers the logo")
        let (zoomIn, zoomOut) = (app.trackingZoomInButton.frame, app.trackingZoomOutButton.frame)
        XCTAssertEqual(zoomOut.maxX, finish.maxX + Self.margin, accuracy: 1, "Not level with the card's end")
        XCTAssertLessThan(zoomOut.maxY, title.minY, "The zoom buttons cover the card")
        XCTAssertGreaterThan(zoomIn.minY, app.trackingMetricsCard.frame.maxY, "They cover the metrics card")
        assertNothingIsUnderTheDynamicIsland([logo(in: app)], in: app)
        app.buttons["Back"].tap()
        expect(app, inLandscape: false, "after Back from a completed route")
    }

    // MARK: - What a turn keeps

    @MainActor
    func test_aTurn_keepsTheSession_theView_andTheFollowing() throws {
        let app = launchedWithRestoredSession()
        resumeRestoredSession(in: app)
        try expectLocation(at: middleOfFreeMap(in: app), in: app, "in portrait")

        turn(app, to: .landscapeLeft)
        XCTAssertTrue(app.buttons["Pause"].exists, "The session does not record any more")
        try expectLocation(at: middleOfFreeLandscapeMap(in: app), in: app, "in landscape")

        app.buttons["Switch to 3D"].tap()
        let lowerThird = CGPoint(x: app.frame.midX, y: app.frame.height * 0.68)
        try expectLocation(at: lowerThird, is3D: true, in: app, "in 3D in landscape")
        app.buttons["Pause"].tap()
        XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 10), "The session did not pause")
        try expectLocation(at: lowerThird, is3D: true, in: app, "paused in landscape")

        turn(app, to: .portrait)
        XCTAssertTrue(app.buttons["Switch to 2D"].exists, "The turn changed the view")
        XCTAssertTrue(app.buttons["Resume"].exists, "The turn resumed the session")
        try expectLocation(
            at: CGPoint(x: app.frame.midX, y: app.frame.height * 0.68), is3D: true, in: app, "in 3D back in portrait"
        )
    }

    @MainActor
    func test_aTurn_keepsAStoppedFollowing_andRecenterFollowsInTheNewLayout() throws {
        let app = launchedWithRestoredSession()
        app.panTrackingMap()

        turn(app, to: .landscapeRight)
        XCTAssertTrue(app.buttons["Re-center"].waitForExistence(timeout: 10), "The turn started the following again")
        XCTAssertFalse(try isLocation(at: middleOfFreeLandscapeMap(in: app), in: app), "The turn moved the map")
        let recenter = app.buttons["Re-center"].frame
        XCTAssertLessThanOrEqual(recenter.maxY, app.buttons["Resume"].frame.minY, "Re-center covers the controls")
        assertNothingIsUnderTheDynamicIsland([recenter], in: app)

        app.buttons["Re-center"].tap()
        try expectLocation(at: middleOfFreeLandscapeMap(in: app), in: app, "after Re-center in landscape")
    }

    @MainActor
    func test_afterEveryTurn_theFollowedLocationIsInItsPlace() throws {
        let app = launchedWithRestoredSession()
        resumeRestoredSession(in: app)

        // The SDK loses the new layout's centre only now and then.
        for round in 1...6 {
            turn(app, to: round.isMultiple(of: 2) ? .landscapeRight : .landscapeLeft)
            try expectLocation(at: middleOfFreeLandscapeMap(in: app), in: app, "in landscape, turn \(round)")
            turn(app, to: .portrait)
            try expectLocation(at: middleOfFreeMap(in: app), in: app, "back in portrait, turn \(round)")
        }
    }

    @MainActor
    func test_aTurn_keepsTheOpenSheet_andLeavingInLandscapeBringsPortraitBack() {
        let app = launchedWithRestoredSession()
        app.buttons["Stop"].tap()
        expectStopSheet(in: app)

        turn(app, to: .landscapeLeft)
        expectStopSheet(in: app)
        turn(app, to: .portrait)
        expectStopSheet(in: app)
        turn(app, to: .landscapeRight)
        app.buttons["Discard"].tap()
        expectDiscardQuestion(in: app).buttons["Discard"].tap()

        expectRouteScreenWithNoSession(in: app, after: "Discard")
        expect(app, inLandscape: false, "after Discard")
    }

    // MARK: - The other screens

    @MainActor
    func test_saveInLandscape_bringsPortraitBack_andHistoryAndDetailStayPortrait() {
        let app = launchedWithRestoredSession()
        turn(app, to: .landscapeLeft)
        app.buttons["Stop"].tap()
        expectStopSheet(in: app)

        app.buttons["Save"].tap()

        expectRouteScreenWithNoSession(in: app, after: "Save")
        expect(app, inLandscape: false, "after Save")
        app.openHistoryDetail(at: 0)
        holdPhone(.landscapeRight)
        XCTAssertTrue(app.buttons["details.deleteButton"].isHittable, "Detail cannot be used")
        expect(app, inLandscape: false, "on Detail")
    }

    /// The phone is held sideways from before the launch on.
    @MainActor
    func test_theAppStartsInPortrait_routeAndHistoryStayThere_andTrackingTurnsAtOnce() {
        holdPhone(.landscapeLeft)
        let app = XCUIApplication.launched(scenario: "NoLocationAtFirst")
        app.chooseRouteActivityType("Running")
        expect(app, inLandscape: false, "at the start, on Route")
        app.openHistoryTab()
        XCTAssertTrue(app.buttons["Go to Route"].waitForExistence(timeout: 10), "History not shown")
        holdPhone(.landscapeRight)
        app.buttons["Go to Route"].tap()
        XCTAssertTrue(app.buttons["route.startWithoutRouteButton"].waitForExistence(timeout: 10), "Route not shown")
        expect(app, inLandscape: false, "on Route after History")

        app.buttons["route.startWithoutRouteButton"].tap()

        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 10), "The session did not start")
        expect(app, inLandscape: true, "on a Tracking screen opened with the phone sideways")

        // Back leaves without a sheet when recording could not start.
        app.buttons["uitest.probe.release"].tap()
        XCTAssertTrue(app.trackingStartButton.waitForExistence(timeout: 10), "Start is not offered")
        let message = app.staticTexts["Unable to determine your current location."].frame
        XCTAssertGreaterThan(message.minY, app.buttons["Back"].frame.maxY, "The error is not under Back")
        assertNothingIsUnderTheDynamicIsland([message, app.trackingStartButton.frame], in: app)
        app.buttons["Back"].tap()
        expect(app, inLandscape: false, "after Back")
    }

    // MARK: - Helpers

    @MainActor
    private func logo(in app: XCUIApplication) -> CGRect { app.buttons["Google Maps"].firstMatch.frame }

    /// Waits for the map to take over its padding.
    @MainActor
    private func assertLogoIsInTheBottomLeftCorner(in app: XCUIApplication) {
        let isInTheCorner = NSPredicate { _, _ in
            let logo = self.logo(in: app)
            return logo.minX >= 0 && logo.maxX < 160 && logo.maxY > app.frame.maxY - 30
                && logo.maxY <= app.frame.maxY - 8
        }
        let expectation = XCTNSPredicateExpectation(predicate: isInTheCorner, object: nil)
        XCTAssertEqual(
            XCTWaiter().wait(for: [expectation], timeout: 10), .completed,
            "The Google logo at \(logo(in: app)) is not in the bottom left corner"
        )
    }

    /// The Dynamic Island of the pinned iPhone 17, as if it were on both sides: the tests cannot ask where it is.
    @MainActor
    private func assertNothingIsUnderTheDynamicIsland(_ frames: [CGRect], in app: XCUIApplication) {
        let screen = app.frame
        let island = CGRect(x: 0, y: screen.midY - 63, width: 52, height: 126)
        for frame in frames {
            XCTAssertFalse(frame.intersects(island), "\(frame) is under the Dynamic Island on the left")
            XCTAssertFalse(
                frame.intersects(island.offsetBy(dx: screen.width - island.width, dy: 0)),
                "\(frame) is under the Dynamic Island on the right"
            )
        }
    }

    /// Where 2D keeps the location in landscape: between the card and the bottom margin, as the controls are beside it.
    @MainActor
    private func middleOfFreeLandscapeMap(in app: XCUIApplication) -> CGPoint {
        CGPoint(x: app.frame.midX, y: (app.trackingMetricsCard.frame.maxY + app.frame.maxY - Self.margin) / 2)
    }
}
