//
//  TrailMetricsApp.swift
//  TrailMetrics
//
//  Created by Ali Roozbahani on 07.09.26.
//

import os
import Route
import SharedKit
import SwiftUI
import Tracking

@main
struct TrailMetricsApp: App {
    @UIApplicationDelegateAdaptor(TrailMetricsAppDelegate.self) private var appDelegate

    #if UITEST_SEAM
    // Set when a UI test launched the app with `-uiTestScenario <name>`; read by the probe.
    private let uiTestControls: UiTestControls?
    #endif

    init() {
        let signposter = StartupSignposts.signposter
        // First, so an uncaught Kotlin exception during the Koin start is reported too (off without the config file).
        signposter.withIntervalSignpost("CrashReportingStart") {
            CrashReporting.startIfConfigured()
        }

        #if UITEST_SEAM
        // Debug-UITest only (the test-only framework variant): a UI test's scenario replaces the
        // production bindings with in-memory fakes; without the argument the app starts as usual.
        if let scenario = UITestScenarioArgument.scenario() {
            uiTestControls = doInitKoinIosForUiTest(scenario: scenario)
            UIView.setAnimationsEnabled(false)
        } else {
            uiTestControls = nil
            signposter.withIntervalSignpost("KoinStart") {
                KoinInitIosKt.doInitKoinIos()
            }
        }
        #else
        signposter.withIntervalSignpost("KoinStart") {
            KoinInitIosKt.doInitKoinIos()
        }
        #endif

        // The Live Activity's Stop (`StopTrackingIntent`) runs in this process, the running one or one the system
        // launches for it; either way this `init` runs first, so the intent gets this composition root's manager.
        StopTrackingIntent.trackingSessionManager = KoinHelper().trackingSessionManager()

        signposter.withIntervalSignpost("MapsConfigure") {
            RouteMapConfiguration.configureIfKeyPresent()
        }

        StartupSignposts.beginFirstScreen()
    }

    var body: some Scene {
        WindowGroup {
            #if UITEST_SEAM
            ContentView()
                .overlay(alignment: .top) {
                    if let uiTestControls {
                        UITestProbeView(controls: uiTestControls)
                    }
                }
            #else
            ContentView()
            #endif
        }
    }
}

/// The app's `UIApplicationDelegate`, for the one callback SwiftUI's scene life cycle has no equivalent of.
final class TrailMetricsAppDelegate: NSObject, UIApplicationDelegate {
    private static let logger = Logger(subsystem: "dev.roozbahani.TrailMetrics", category: "LiveActivity")

    /// Called when the user swipes a Tracking session's app away (background location keeps it running, so it is
    /// not suspended; a suspended app gets no call): its Live Activity is ended here, so it does not stay on the
    /// lock screen until iOS re-renders it on its own schedule. The session itself stays stored, and the next
    /// launch offers it.
    func applicationWillTerminate(_ application: UIApplication) {
        let finished = LiveActivityTermination.endAllBeforeTermination()
        Self.logger.notice("applicationWillTerminate: Live Activities ended, finished in time: \(finished)")
    }
}
