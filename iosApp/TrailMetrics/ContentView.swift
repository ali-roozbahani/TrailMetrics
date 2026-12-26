//
//  ContentView.swift
//  TrailMetrics
//
//  Created by Ali Roozbahani on 07.09.26.
//

import History
import Route
import SharedKit
import SwiftUI
import Tracking

struct ContentView: View {
    @State private var selectedTab: AppTab = .route
    @StateObject private var savedSessionOffer = SavedSessionOfferModel()
    @ObservedObject private var sessionEndedTap = SessionEndedNotificationTap.shared
    @ObservedObject private var theme: AppThemeModel
    private let liveActivityLink: LiveActivityLink
    private let notificationCenter: any NotificationCenterClient

    init(
        theme: AppThemeModel,
        liveActivityLink: LiveActivityLink = LiveActivityLink(),
        notificationCenter: any NotificationCenterClient = UserNotificationCenterClient()
    ) {
        self.theme = theme
        self.liveActivityLink = liveActivityLink
        self.notificationCenter = notificationCenter
    }

    var body: some View {
        // The modifiers below are on the container, so a URL or a notification tap that arrives before the stored
        // theme is known is not lost.
        ZStack {
            if theme.shownMode == nil {
                // The window's own background, as the launch screen: it has the system's theme, the only one known yet.
                Color.clear
            } else {
                tabs
            }
        }
        .background(WindowTheme(style: theme.interfaceStyle))
        .task { await theme.observe() }
        .onOpenURL(perform: handleOpenURL)
        // The Live Activity's Stop opens the Tracking screen for the stop sheet, when none is open.
        .task { await savedSessionOffer.observeStopRequests() }
        // A tap on the session-ended notification: the Route tab, where the session's Tracking screen is (or is
        // offered by the restore below, after a cold launch).
        .onChange(of: sessionEndedTap.isPending, initial: true) { _, isPending in
            if isPending, sessionEndedTap.take() { selectedTab = .route }
        }
        .onChange(of: savedSessionOffer.offer) { _, offer in
            if offer != nil { selectedTab = .route }
        }
        .alert(
            Text("Error", bundle: .main),
            isPresented: Binding(
                get: { savedSessionOffer.restoreFailed },
                set: { isPresented in
                    if !isPresented { savedSessionOffer.restoreFailureAcknowledged() }
                }
            )
        ) {
            Button { savedSessionOffer.restoreFailureAcknowledged() } label: { Text("OK", bundle: .main) }
        } message: {
            Text("Could not restore your saved session.", bundle: .main)
        }
    }

    private var tabs: some View {
        TabView(selection: $selectedTab) {
            RouteTab(savedSessionOffer: savedSessionOffer, notificationCenter: notificationCenter)
                .tabItem {
                    Label { Text("Route", bundle: .main) } icon: { Image(systemName: "map") }
                }
                .tag(AppTab.route)

            HistoryTab(onGoToRoute: { selectedTab = .route })
                .tabItem {
                    Label { Text("History", bundle: .main) } icon: { Image(systemName: "clock.arrow.circlepath") }
                }
                .tag(AppTab.history)
        }
        .onAppear { StartupSignposts.endFirstScreen() }
        // Once per launch: the model ignores a later run of this task.
        .task { await savedSessionOffer.restoreOnce() }
    }

    // Tapping the Live Activity opens the app via this URL (system-handled —
    // no code needed for that part) and delivers it here. Whenever a tracking
    // session is genuinely live, TrackingView is already the top of RouteTab's
    // NavigationPath (it only pops on Save or Discard), so opening the app is enough on its
    // own; the one thing added here is showing the Route tab
    // (`LiveActivityLink` decides, from the session's state).
    private func handleOpenURL(_ url: URL) {
        if liveActivityLink.showsTrackingTab(for: url) {
            selectedTab = .route
        }
    }
}

private enum AppTab: Hashable {
    case route
    case history
}

private struct RouteTab: View {
    @State private var path = NavigationPath()
    /// The restored session to offer as the Tracking screen and whether it is still being read; the
    /// Tracking screen offers no Start until it has been.
    @ObservedObject var savedSessionOffer: SavedSessionOfferModel
    let notificationCenter: any NotificationCenterClient

    var body: some View {
        NavigationStack(path: $path) {
            RouteView { startPoint, plannedRoutePoints, activityType in
                path.append(
                    TrackingDestination(
                        route: AppRouteTracking(
                            startPoint: startPoint,
                            plannedRoutePoints: plannedRoutePoints,
                            selectedActivityType: activityType
                        )
                    )
                )
            }
            .navigationDestination(for: TrackingDestination.self) { destination in
                TrackingView(
                    activityType: destination.route.selectedActivityType,
                    plannedRoutePoints: destination.route.plannedRoutePoints,
                    startPoint: destination.route.startPoint,
                    savedSessionOffer: savedSessionOffer,
                    opensRestoredSession: destination.opensRestoredSession,
                    notificationCenter: notificationCenter
                )
                .toolbar(.hidden, for: .tabBar)
            }
            .onChange(of: savedSessionOffer.offer, initial: true) { _, offer in
                // The stack holds Tracking screens only. One that is open shows the session and its stop sheet itself.
                guard offer != nil,
                      let route = savedSessionOffer.takeOffer(isTrackingOpen: !path.isEmpty) else { return }
                path.append(TrackingDestination(route: route, opensRestoredSession: true))
            }
        }
    }
}

/// Pairs an `AppRouteTracking` payload with a UUID so each push gets a distinguishing
/// identity independent of the payload's own value equality. `AppRouteTracking` (Kotlin's
/// `AppRoute.Tracking`, bridged) has structural Equatable/Hashable conformance — pushing
/// it directly meant a second tap on the routed "Start" with unchanged Route state (same
/// startPoint/plannedRoutePoints/activityType) produced a value-identical path element to
/// the one just popped, which NavigationPath's diffing silently treated as no change,
/// never invoking `.navigationDestination(for:)`'s builder again. Hashable/Equatable here
/// are keyed on `id` alone, so two pushes are never mistaken for the same path element
/// regardless of what the underlying route data looks like.
private struct TrackingDestination: Hashable {
    let id = UUID()
    let route: AppRouteTracking
    /// Opened for the held session the app offered (restored, or stopped from the Live Activity), not with Start: its
    /// screen leaves when that session is gone by its first look (`TrackingViewModel.opensRestoredSession`).
    var opensRestoredSession = false

    static func == (lhs: TrackingDestination, rhs: TrackingDestination) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

private struct HistoryTab: View {
    @State private var path = NavigationPath()
    let onGoToRoute: () -> Void

    var body: some View {
        NavigationStack(path: $path) {
            HistoryView(
                onActivitySelected: { activityId in
                    path.append(
                        ActivityDetailsDestination(
                            route: AppRouteActivityDetails(activityId: activityId)
                        )
                    )
                },
                onGoToRoute: onGoToRoute
            )
            .navigationDestination(for: ActivityDetailsDestination.self) { destination in
                // Only the tab changes: History keeps its place, with this Detail open.
                DetailsView(activityId: destination.route.activityId, onRepeatRoute: onGoToRoute)
                    .toolbar(.hidden, for: .tabBar)
            }
        }
    }
}

/// Same UUID-keyed wrapper pattern as `TrackingDestination` above, for the same reason:
/// `AppRouteActivityDetails` (Kotlin's `AppRoute.ActivityDetails`, bridged) has structural
/// Equatable/Hashable conformance, so pushing it directly would make a second tap on the
/// same activity row (after popping back) a value-identical, silently-ignored path element.
private struct ActivityDetailsDestination: Hashable {
    let id = UUID()
    let route: AppRouteActivityDetails

    static func == (lhs: ActivityDetailsDestination, rhs: ActivityDetailsDestination) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

#Preview {
    ContentView(theme: AppThemeModel())
}
