#if UITEST_SEAM
//
//  UITestScenarioArgument.swift
//  TrailMetrics
//

import Foundation
import SharedKit

// UI-TEST SUPPORT ONLY. Compiled only in the Debug-UITest build configuration (UITEST_SEAM),
// which links the test-only variant of TrailMetricsShared (ADR-002, "Amendment").

/// The `-uiTestScenario <name>` launch argument a UI test passes to start the app on the
/// in-memory fakes of one `UiTestScenario`, and the choice a launch with
/// `-uiTestScenarioPersists YES` keeps for the launches without arguments that follow it (the
/// process the system starts for the Live Activity's Stop, a relaunch).
enum UITestScenarioArgument {
    /// `-<key> <value>` launch arguments land in UserDefaults' argument domain, which no launch writes.
    private static let argumentKey = "uiTestScenario"
    private static let persistsKey = "uiTestScenarioPersists"
    /// The app's own UserDefaults domain, which outlives the process; only this file writes the key.
    private static let persistedKey = "uiTestPersistedScenario"

    /// The scenario whose Kotlin `name` equals the argument's value. Without the argument, the
    /// scenario an earlier launch persisted, or nil when there is none (the normal composition root
    /// then runs). A launch with the argument persists its `scenarioForLaterLaunches` when it also has
    /// the persist flag, and removes a persisted choice otherwise. An unknown name is a mistake in
    /// the test, so it stops the app instead of silently running the real one.
    static func scenario() -> UiTestScenario? {
        let defaults = UserDefaults.standard
        guard let name = defaults.string(forKey: argumentKey) else {
            guard let persisted = defaults.string(forKey: persistedKey) else { return nil }
            return named(persisted)
        }
        let scenario = named(name)
        if defaults.bool(forKey: persistsKey) {
            defaults.set(scenario.scenarioForLaterLaunches.name, forKey: persistedKey)
        } else {
            defaults.removeObject(forKey: persistedKey)
        }
        return scenario
    }

    private static func named(_ name: String) -> UiTestScenario {
        guard let scenario = UiTestScenario.allCases.first(where: { $0.name == name }) else {
            preconditionFailure("Unknown UI test scenario: \(name)")
        }
        return scenario
    }
}
#endif
