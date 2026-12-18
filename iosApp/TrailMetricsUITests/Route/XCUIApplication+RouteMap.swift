//
//  XCUIApplication+RouteMap.swift
//  TrailMetricsUITests
//

import XCTest

extension XCUIApplication {
    /// Normalized points of the taps, all inside the map area: y 0.42 to 0.6 keeps clear of
    /// the probe overlay and the top-bar buttons (top), the zoom controls and the bottom panel
    /// (bottom), and x stays off the trailing edge where the zoom controls sit. Distinct points,
    /// none at the screen centre (the start marker). The app's `UITestWaypointSeam` has the same
    /// list in the same order.
    private static let waypointPoints: [CGVector] = [
        CGVector(dx: 0.25, dy: 0.42),
        CGVector(dx: 0.75, dy: 0.42),
        CGVector(dx: 0.5, dy: 0.6),
        CGVector(dx: 0.25, dy: 0.6),
        CGVector(dx: 0.7, dy: 0.55)
    ]

    /// Chooses the activity type Running, adds `count` Route waypoints through the probe's
    /// `uitest.probe.addWaypoint` button and waits until `route.generateButton` is enabled. The Route
    /// scenarios of S6 and S7 share it. The button makes the app call the map delegate's
    /// `didTapAt` (`UITestWaypointSeam`), so the coordinator, the view model and the markers run
    /// as for a tap; only the Maps SDK's gesture recognition is skipped. The tests of the real
    /// tap are `RouteMapTapUITests`.
    ///
    /// After each tap it waits (bounded, 10 s, no second tap) until the probe reports as many
    /// waypoints as taps were made. A tap that added none fails right there and names the step, the
    /// probe's count and the timings, with a screenshot and the timings attached; the final check
    /// of the Generate button stays as it was, for a button that does not enable although all
    /// waypoints exist. Timings of a passing run are printed (passing tests drop attachments under
    /// the project's default result-bundle settings).
    @MainActor
    func addRouteWaypoints(count: Int = 3) throws {
        XCTAssertLessThanOrEqual(count, Self.waypointPoints.count, "Not enough distinct map points")
        // `route.map`, or `route.map.loaded` once its tiles are rendered.
        let map = descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "route.map")).firstMatch
        XCTAssertTrue(map.waitForExistence(timeout: 10), "Route map not found")
        let addButton = buttons["uitest.probe.addWaypoint"]
        XCTAssertTrue(addButton.waitForExistence(timeout: 10), "Probe add-waypoint button not found")
        chooseRouteActivityType()

        let probe = UITestProbe(app: self)
        let clock = ContinuousClock()
        let helperStart = clock.now
        var timings: [String] = []

        for index in 0..<count {
            let step = index + 1
            let tapStart = clock.now
            addButton.tap()
            let tapSeconds = Self.seconds(clock.now - tapStart)

            let reported = try Self.waypointCount(atLeast: step, probe: probe)
            let sinceStart = Self.seconds(clock.now - helperStart)
            timings.append(
                "waypoint \(step) of \(count): tap took \(tapSeconds) s, count \(reported), "
                    + "\(sinceStart) s since the helper began"
            )
            if reported < step {
                let message = "waypoint \(step) of \(count) was not added through the seam: count \(reported), "
                    + "expected \(step) (\(sinceStart) s since the helper began)"
                Self.attachFailureEvidence(
                    screenshot: screenshot(), timings: timings,
                    activity: "Route seam diagnostics", imageName: "route-map-at-lost-waypoint",
                    textName: "route-seam-timings"
                )
                XCTFail(message)
                return
            }
        }
        print("addRouteWaypoints timings: " + timings.joined(separator: "; "))
        try Self.expectGenerateEnabled(in: self, count: count)
    }

    /// Chooses the activity type Running, taps `route.map` `count` times and waits until
    /// `route.generateButton` is enabled. Only `RouteMapTapUITests` uses it: it is the real tap path,
    /// with the Maps SDK's gesture recognition.
    ///
    /// After each tap it waits (bounded, 10 s, no second tap) until the probe reports as many
    /// waypoints as taps were made. A tap that added none fails right there and names the
    /// tap, the probe's count and the timings, with a screenshot and the timings attached; the
    /// final check of the Generate button stays as it was (from three waypoints on), for a button
    /// that does not enable although all waypoints exist. Timings of a passing run are printed
    /// (passing tests drop attachments under the project's default result-bundle settings).
    @MainActor
    func tapRouteMapWaypoints(count: Int = 3) throws {
        XCTAssertLessThanOrEqual(count, Self.waypointPoints.count, "Not enough distinct map points")
        let map = routeMap()
        chooseRouteActivityType()

        let probe = UITestProbe(app: self)
        let clock = ContinuousClock()
        let helperStart = clock.now
        var timings: [String] = []

        for (index, point) in Self.waypointPoints.prefix(count).enumerated() {
            let tap = index + 1
            let tapStart = clock.now
            map.coordinate(withNormalizedOffset: point).tap()
            let tapSeconds = Self.seconds(clock.now - tapStart)

            let reported = try Self.waypointCount(atLeast: tap, probe: probe)
            let sinceStart = Self.seconds(clock.now - helperStart)
            timings.append(
                "tap \(tap) of \(count): took \(tapSeconds) s, count \(reported), "
                    + "\(sinceStart) s since the helper began"
            )
            if reported < tap {
                let message = "map tap \(tap) of \(count) did not add a waypoint: count \(reported), "
                    + "expected \(tap) (tap took \(tapSeconds) s, \(sinceStart) s since the helper began)"
                Self.attachFailureEvidence(
                    screenshot: screenshot(), timings: timings,
                    activity: "Route map tap diagnostics", imageName: "route-map-at-lost-tap",
                    textName: "route-map-tap-timings"
                )
                XCTFail(message)
                return
            }
        }
        print("tapRouteMapWaypoints timings: " + timings.joined(separator: "; "))
        // Generate enables from three waypoints (the view model's minimum); fewer leave it disabled.
        if count >= 3 {
            try Self.expectGenerateEnabled(in: self, count: count)
        }
    }

    /// Long-presses `route.map` for 1 s at the first of the waypoint points. A press adds no waypoint (O1); the
    /// caller reads the probe after it.
    @MainActor
    func longPressRouteMap() {
        routeMap().coordinate(withNormalizedOffset: Self.waypointPoints[0]).press(forDuration: 1.0)
    }

    /// Taps the pin of the waypoint that `tapRouteMapWaypoints` added `index`-th (from 0). The pin's tip is on the
    /// point and its image, the hit area, is 44 pt square above it: the tap is at the image's centre.
    @MainActor
    func tapRouteMapWaypointPin(_ index: Int) {
        routeMap().coordinate(withNormalizedOffset: Self.waypointPoints[index])
            .withOffset(CGVector(dx: 0, dy: -22))
            .tap()
    }

    /// `route.map`, or `route.map.loaded` once its tiles are rendered.
    @MainActor
    private func routeMap() -> XCUIElement {
        let map = descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "route.map")).firstMatch
        XCTAssertTrue(map.waitForExistence(timeout: 10), "Route map not found")
        return map
    }

    /// Taps the Route panel's activity type `label` (the selector's segments have no identifier; their text finds
    /// them). No type is chosen at a fresh start, and Generate stays disabled until one is.
    @MainActor
    func chooseRouteActivityType(_ label: String = "Running") {
        let segment = buttons[label]
        XCTAssertTrue(segment.waitForExistence(timeout: 10), "Activity type \(label) not found")
        segment.tap()
    }

    /// The same bounded poll as the Reset test: each read waits for a fresh probe text. Returns the
    /// last count read, which is below `expected` if 10 s passed without it reaching `expected`.
    @MainActor
    private static func waypointCount(atLeast expected: Int, probe: UITestProbe) throws -> Int {
        let deadline = Date().addingTimeInterval(10)
        var reported = try probe.refreshedCounters().waypoints
        while reported < expected, Date() < deadline {
            reported = try probe.refreshedCounters().waypoints
        }
        return reported
    }

    @MainActor
    private static func expectGenerateEnabled(in app: XCUIApplication, count: Int) throws {
        let generateButton = app.buttons["route.generateButton"]
        XCTAssertTrue(generateButton.waitForExistence(timeout: 10), "Generate button not found")
        let isEnabled = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "isEnabled == true"),
            object: generateButton
        )
        XCTAssertEqual(
            XCTWaiter().wait(for: [isEnabled], timeout: 10),
            .completed,
            "Generate button not enabled after \(count) waypoints"
        )
    }

    private static func seconds(_ duration: Duration) -> String {
        let parts = duration.components
        let value = Double(parts.seconds) + Double(parts.attoseconds) / 1e18
        return String(format: "%.2f", value)
    }

    private static func attachFailureEvidence(
        screenshot: XCUIScreenshot, timings: [String], activity: String, imageName: String, textName: String
    ) {
        XCTContext.runActivity(named: activity) { activity in
            let image = XCTAttachment(screenshot: screenshot)
            image.name = imageName
            image.lifetime = .keepAlways
            activity.add(image)
            let text = XCTAttachment(string: timings.joined(separator: "\n"))
            text.name = textName
            text.lifetime = .keepAlways
            activity.add(text)
        }
    }
}
