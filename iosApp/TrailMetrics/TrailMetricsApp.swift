//
//  TrailMetricsApp.swift
//  TrailMetrics
//
//  Created by Ali Roozbahani on 07.09.26.
//

import DesignSystem
import os
import Route
import SharedKit
import SwiftUI
import Tracking
import UserNotifications

@main
struct TrailMetricsApp: App {
    @UIApplicationDelegateAdaptor(TrailMetricsAppDelegate.self) private var appDelegate

    #if UITEST_SEAM
    // Set when a UI test launched the app with `-uiTestScenario <name>`; read by the probe.
    private let uiTestControls: UiTestControls?
    #endif

    /// The app's theme; it lives as long as the process, as its repository.
    private let theme: AppThemeModel
    /// The notification client, chosen once at launch: the notifier and every Tracking screen use this one.
    private let notificationCenter: any NotificationCenterClient
    /// The app-scope collector of the "session ended by itself" event; held for the process' lifetime.
    private let sessionEndedNotifier: SessionEndedNotifier

    init() {
        // first_map_frame_ms begins here (docs/performance/ios-first-map-frame.md).
        FirstMapFrameSignpost.begin()
        let signposter = StartupSignposts.signposter
        // First, so an uncaught Kotlin exception during the Koin start is reported too (off without the config file).
        signposter.withIntervalSignpost("CrashReportingStart") {
            CrashReporting.startIfConfigured()
        }

        #if UITEST_SEAM
        // Debug-UITest only (the test-only framework variant): a UI test's scenario replaces the
        // production bindings with in-memory fakes; without the argument the app starts as usual.
        let scenario = UITestScenarioArgument.scenario()
        if let scenario {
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

        // As early as possible: creating it starts the read of the stored theme, which the first screen waits for.
        theme = AppThemeModel()

        // The Live Activity's Stop (`StopTrackingIntent`) runs in this process, the running one or one the system
        // launches for it, and asks with the stop sheet; either way this `init` runs first, so the intent gets this
        // composition root's manager.
        StopTrackingIntent.trackingSessionManager = KoinHelper().trackingSessionManager()

        #if UITEST_SEAM
        // A UI-test scenario gets a client that never calls the system (no permission alert covers the screen),
        // except RouteEndReached, whose test shows the real notification.
        let client: any NotificationCenterClient
        if let scenario, scenario.name != "RouteEndReached" {
            client = UITestNotificationCenterClient()
        } else {
            client = UserNotificationCenterClient()
        }
        #else
        let client: any NotificationCenterClient = UserNotificationCenterClient()
        #endif
        notificationCenter = client
        sessionEndedNotifier = SessionEndedNotifier(notificationCenter: client)
        sessionEndedNotifier.start()

        signposter.withIntervalSignpost("MapsConfigure") {
            RouteMapConfiguration.configureIfKeyPresent()
        }

        // SwiftUI has no modifier for the color of a navigation title; without this it is the system's label color.
        let titleAttributes: [NSAttributedString.Key: Any] = [.foregroundColor: TrailColorRole.onSurface.uiColor]
        UINavigationBar.appearance().titleTextAttributes = titleAttributes
        UINavigationBar.appearance().largeTitleTextAttributes = titleAttributes

        StartupSignposts.beginFirstScreen()
    }

    var body: some Scene {
        WindowGroup {
            #if UITEST_SEAM
            ContentView(theme: theme, notificationCenter: notificationCenter)
                .overlay(alignment: .top) {
                    if let uiTestControls {
                        UITestProbeView(controls: uiTestControls)
                    }
                }
            #else
            ContentView(theme: theme, notificationCenter: notificationCenter)
            #endif
        }
    }
}

/// The app's `UIApplicationDelegate`, for the callbacks SwiftUI's scene life cycle has no equivalent of.
final class TrailMetricsAppDelegate: NSObject, UIApplicationDelegate {
    /// The notification center's delegate holds it weakly, so the app delegate owns it.
    private let sessionEndedNotifications = SessionEndedNotificationDelegate {
        SessionEndedNotificationTap.shared.request()
    }
    private static let logger = Logger(subsystem: "dev.roozbahani.TrailMetrics", category: "LiveActivity")

    /// The notification delegate is set before this returns, so a tap that launches the app is delivered.
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = sessionEndedNotifications
        return true
    }

    /// Info.plist allows portrait only, which is what the launch reads, so the app starts in portrait however the phone
    /// is held. Once it runs, this answer counts: landscape while the Tracking screen is shown.
    func application(
        _ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        ScreenOrientations.shared.allowed
    }

    /// Called when the user swipes a Tracking session's app away (background location keeps it running, so it is
    /// not suspended; a suspended app gets no call): its Live Activity is ended here, so it does not stay on the
    /// lock screen until iOS re-renders it on its own schedule. The session itself stays stored, and the next
    /// launch offers it.
    func applicationWillTerminate(_ application: UIApplication) {
        let finished = LiveActivityTermination.endAllBeforeTermination()
        Self.logger.notice("applicationWillTerminate: Live Activities ended, finished in time: \(finished)")
    }
}

#if UITEST_SEAM
/// The client of a UI-test scenario: never calls the system, so no permission alert covers the screen. It reports
/// "not determined" and refuses a request, as a user who has not answered yet, and posts nothing.
@MainActor
private struct UITestNotificationCenterClient: NotificationCenterClient {
    // swiftlint:disable:next async_without_await - `NotificationCenterClient.authorizationStatus()` is async
    func authorizationStatus() async -> NotificationAuthorizationStatus { .notDetermined }
    // swiftlint:disable:next async_without_await - `NotificationCenterClient.requestAuthorization()` is async
    func requestAuthorization() async -> Bool { false }
    // swiftlint:disable:next async_without_await - `NotificationCenterClient.add` is async throws
    func add(identifier: String, title: String, body: String) async throws {}
    func removeDelivered(identifiers: [String]) {}
}
#endif
