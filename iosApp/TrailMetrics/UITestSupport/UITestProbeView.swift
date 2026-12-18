#if UITEST_SEAM
//
//  UITestProbeView.swift
//  TrailMetrics
//

import DesignSystem
import SharedKit
import SwiftUI

// UI-TEST SUPPORT ONLY. Compiled only in the Debug-UITest build configuration (UITEST_SEAM).

/// The UI-test probe: a small overlay at the top centre that shows the fakes' call counters and
/// the Route map's waypoint count, so a test can check "one request" or "one deletion", which the
/// UI itself cannot tell apart from two identical calls, or how many waypoints a map press added,
/// and whether a scenario on the production session store has seeded or cleared it (`prepared`).
/// The counters are read only on a tap of `uitest.probe.refresh`, never on a timer or when SwiftUI
/// re-creates the view, so nothing depends on timing; until the first tap the text says so. Every
/// refresh increments `refreshes`, which is the first pair of the text, so a test can tell a text
/// written by its own tap from an older one. `uitest.probe.release` only completes the held calls
/// and leaves the text alone. `uitest.probe.addWaypoint` adds the next Route waypoint through
/// `UITestWaypointSeam` and returns at once; it leaves the text, the generation and the counters
/// alone, so a test reads its result with a refresh. Only the three buttons take touches; the text
/// and the background let them through to the app underneath.
///
/// A launch with `-uiTestProbeHidden YES` draws nothing of the probe: the text and the buttons are clear and there is
/// no background, so a screenshot shows the app alone, while the elements stay where they are, in the accessibility
/// tree and tappable. Only the screenshot class of the Route screen's spec (`RouteSpecScreenshotUITests`, epic
/// route-redesign D20) passes it; every other test sees the probe as before.
struct UITestProbeView: View {
    /// The launch argument's key; `-<key> <value>` launch arguments land in UserDefaults' argument domain.
    private static let hiddenKey = "uiTestProbeHidden"

    let controls: UiTestControls
    @State private var counters = "not read yet: tap Refresh"
    @State private var refreshCount = 0
    private let isHidden = UserDefaults.standard.bool(forKey: Self.hiddenKey)

    var body: some View {
        VStack(spacing: 2) {
            Text(counters)
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(isHidden ? Color.clear : TrailColor.onSurface)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 160)
                .allowsHitTesting(false)
                .accessibilityIdentifier("uitest.probe")
            HStack(spacing: 8) {
                Button("Refresh") {
                    refreshCount += 1
                    counters = Self.describe(controls, refreshes: refreshCount)
                }
                .accessibilityIdentifier("uitest.probe.refresh")
                Button("Release") {
                    controls.releaseHeldCalls()
                }
                .accessibilityIdentifier("uitest.probe.release")
                Button("Add waypoint") {
                    UITestWaypointSeam.addNext()
                }
                .accessibilityIdentifier("uitest.probe.addWaypoint")
            }
            .font(.system(size: 10))
            .tint(isHidden ? Color.clear : nil)
        }
        .padding(4)
        .background {
            RoundedRectangle(cornerRadius: 6)
                .fill(isHidden ? Color.clear : TrailColor.surfaceContainer)
                .allowsHitTesting(false)
        }
    }

    private static func describe(_ controls: UiTestControls, refreshes: Int) -> String {
        "refreshes=\(refreshes) directions=\(controls.directionsRequestCount) "
            + "directionsDone=\(controls.directionsCompletedCount) "
            + "saves=\(controls.saveCount) deletes=\(controls.deleteCount) "
            + "waypoints=\(UITestWaypointCount.current()) "
            + "warning=\(controls.isSessionWarningRaised ? 1 : 0) "
            + "prepared=\(controls.isSessionStorePrepared ? 1 : 0)"
    }
}
#endif
