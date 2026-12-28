//
//  XCUIApplication+Scenario.swift
//  TrailMetricsUITests
//

import XCTest

extension XCUIApplication {
    /// Launches the app on the in-memory fakes of one scenario: `scenario` is the Kotlin `name`
    /// of a `UiTestScenario` entry (for example "FailedDelete"). The fakes start empty on every
    /// launch, so call this once per test (D5 of docs/epics/ios-ui-tests.md).
    ///
    /// With `persistsForLaterLaunches`, the app keeps the scenario's choice for the launches
    /// without arguments that follow (a process the system starts, `XCUIApplication().launch()`),
    /// until a launch with a scenario and without the flag removes it: a test that passes it
    /// removes it in its tear-down (`clearPersistedScenarioAndRoomSessionStore()`).
    ///
    /// The app runs in English and in `locale` (`localeArguments(_:)`), en_IE unless a test asks for another one.
    /// The location disclosure counts as accepted (`disclosureAcceptedArguments`) unless `disclosureAccepted` is false.
    /// With `resetsLocationAuthorization`, the system's location answer for the app is reset before the launch
    /// (`launchedRouteScenario(_:)`). `additionalArguments` go after all the others (the screenshot class of the Route
    /// spec passes `probeHiddenArguments` and a text size there).
    @MainActor
    static func launched(
        scenario: String,
        persistsForLaterLaunches: Bool = false,
        locale: String = defaultLocale,
        disclosureAccepted: Bool = true,
        resetsLocationAuthorization: Bool = false,
        additionalArguments: [String] = []
    ) -> XCUIApplication {
        let app = XCUIApplication()
        if resetsLocationAuthorization {
            app.resetAuthorizationStatus(for: .location)
        }
        app.launchArguments += localeArguments(locale)
        app.launchArguments += disclosureAccepted ? disclosureAcceptedArguments : disclosureNotAcceptedArguments
        app.launchArguments += ["-uiTestScenario", scenario]
        if persistsForLaterLaunches {
            app.launchArguments += ["-uiTestScenarioPersists", "YES"]
        }
        app.launchArguments += additionalArguments
        app.launch()
        return app
    }

    /// Launches the real app (the normal composition root, no fakes). The no-scenario flag makes the launch remove a
    /// scenario choice an earlier test persisted and whose tear-down never ran, which would otherwise make this launch
    /// run that scenario. A Release build has no UI-test seam and ignores the flag.
    @MainActor
    static func launchedWithoutScenario() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += localeArguments()
        app.launchArguments += noScenarioArguments
        app.launchArguments += disclosureAcceptedArguments
        app.launch()
        return app
    }

    /// The location disclosure of the Route screen counts as accepted for this launch, without being stored: the
    /// argument domain answers `UserDefaultsLocationDisclosureConsent`'s key. Every launch passes it except the
    /// disclosure's own tests, so no other test meets the sheet.
    static let disclosureAcceptedArguments = ["-locationDisclosureAccepted", "YES"]

    /// The disclosure counts as not accepted for this launch, whatever an earlier test stored.
    static let disclosureNotAcceptedArguments = ["-locationDisclosureAccepted", "NO"]

    /// The UI-test probe draws nothing (`UITestProbeView`): its elements stay tappable, a screenshot shows the app
    /// alone. Only `RouteSpecScreenshotUITests` passes it (epic route-redesign D20).
    static let probeHiddenArguments = ["-uiTestProbeHidden", "YES"]

    /// The largest accessibility text size.
    static let largestTextArguments = [
        "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
    ]

    /// The launch arguments of `launchedWithoutScenario()`, for a test that launches the app itself.
    static let noScenarioArguments = ["-uiTestNoScenario", "YES"]

    /// The locale every launch gets unless its test asks for another: English and metric, with "." as the decimal
    /// separator, so the metric texts the tests assert ("400 m", "4.8 km/h") do not depend on the simulator's region
    /// (D9 of docs/epics/locale-formatted-metrics.md). `nonisolated`, because a default argument reads it.
    nonisolated static let defaultLocale = "en_IE"

    /// The launch arguments that run the app in English and in `locale` (an identifier such as "en_US"), whatever the
    /// simulator is set to. Every launch passes them, a test that launches the app itself included.
    static func localeArguments(_ locale: String = defaultLocale) -> [String] {
        ["-AppleLanguages", "(en)", "-AppleLocale", locale]
    }

    /// The tear-down of a test on a production (Room) store: a launch of scenario
    /// ClearedRoomSessionStore without the persist flag removes the persisted scenario choice and
    /// clears the session store and the route-draft store; it waits until the probe reports both clears done,
    /// then terminates.
    @MainActor
    static func clearPersistedScenarioAndRoomSessionStore() {
        let app = launched(scenario: "ClearedRoomSessionStore")
        let refresh = app.buttons["uitest.probe.refresh"]
        let probe = app.staticTexts["uitest.probe"]
        XCTAssertTrue(refresh.waitForExistence(timeout: 10), "Probe refresh button not found")
        XCTAssertTrue(probe.waitForExistence(timeout: 10), "Probe text not found")
        // The clear runs at launch, before the app's read of the stored session. The probe shows a value only on a
        // refresh, so the condition refreshes it while `prepared` is not yet 1; the wait is bounded by time (10 s).
        let cleared = NSPredicate { _, _ in
            if ProbeCounters(label: probe.label)?.prepared == 1 { return true }
            refresh.tap()
            return false
        }
        let expectation = XCTNSPredicateExpectation(predicate: cleared, object: nil)
        XCTAssertEqual(
            XCTWaiter().wait(for: [expectation], timeout: 10), .completed,
            "The Room session and route-draft stores were not cleared at launch (probe: \(probe.label))"
        )
        app.terminate()
    }
}
