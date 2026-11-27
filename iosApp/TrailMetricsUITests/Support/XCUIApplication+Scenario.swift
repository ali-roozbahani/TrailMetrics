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
    @MainActor
    static func launched(scenario: String, persistsForLaterLaunches: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-uiTestScenario", scenario]
        if persistsForLaterLaunches {
            app.launchArguments += ["-uiTestScenarioPersists", "YES"]
        }
        app.launch()
        return app
    }

    /// The tear-down of a test on the production (Room) session store: a launch of scenario
    /// ClearedRoomSessionStore without the persist flag removes the persisted scenario choice and
    /// clears the session store; it waits until the probe reports the clear done, then terminates.
    @MainActor
    static func clearPersistedScenarioAndRoomSessionStore() throws {
        let app = launched(scenario: "ClearedRoomSessionStore")
        let probe = UITestProbe(app: app)
        // The clear runs at launch, before the app's read of the stored session; a few reads cover a slow one.
        var counters = try probe.refreshedCounters()
        var reads = 1
        while counters.prepared == 0 && reads < 5 {
            counters = try probe.refreshedCounters()
            reads += 1
        }
        XCTAssertEqual(counters.prepared, 1, "The Room session store was not cleared at launch")
        app.terminate()
    }
}
