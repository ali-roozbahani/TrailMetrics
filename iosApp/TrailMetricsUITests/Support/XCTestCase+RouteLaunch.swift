//
//  XCTestCase+RouteLaunch.swift
//  TrailMetricsUITests
//

import XCTest

extension XCTestCase {
    /// Launches a Route scenario on the UI-test fakes so that the test does not depend on which test ran before it.
    /// The fakes never ask the system for location; only a launch of the real app does (`LaunchUITests`,
    /// `AppInfoPlistUITests`, the real-app case of `LocationDisclosureUITests`), and an answer or an alert it leaves
    /// behind would otherwise reach the next Route test. So the location authorization is reset before the launch,
    /// and a system alert that still comes up is handled explicitly: the interruption monitor puts its label in the
    /// failure message, answers "Don’t Allow" so the run goes on, and fails the test.
    @MainActor
    func launchedRouteScenario(
        _ scenario: String,
        persistsForLaterLaunches: Bool = false,
        disclosureAccepted: Bool = true,
        additionalArguments: [String] = []
    ) -> XCUIApplication {
        addUIInterruptionMonitor(withDescription: "a system alert in a Route test on fakes") { alert in
            XCTFail(
                "A system alert came up in a Route test on fakes, which never ask for location: '\(alert.label)'"
            )
            let dontAllow = alert.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Don'")).firstMatch
            if dontAllow.exists {
                dontAllow.tap()
            }
            return true
        }
        return XCUIApplication.launched(
            scenario: scenario,
            persistsForLaterLaunches: persistsForLaterLaunches,
            disclosureAccepted: disclosureAccepted,
            resetsLocationAuthorization: true,
            additionalArguments: additionalArguments
        )
    }
}
