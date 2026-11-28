//
//  ContentView.swift
//  TrailMetrics
//
//  Created by Ali Roozbahani on 07.09.26.
//

import DesignSystem
import History
import Route
import SharedKit
import SwiftUI
import Tracking

struct ContentView: View {
    @State private var selectedTab: AppTab = .route
    @StateObject private var savedSessionOffer = SavedSessionOfferModel()

    var body: some View {
        TabView(selection: $selectedTab) {
            RouteTab(savedSessionOffer: savedSessionOffer)
                .tabItem {
                    Label { Text("Route", bundle: .main) } icon: { Image(systemName: "map") }
                }
                .tag(AppTab.route)

            HistoryTab()
                .tabItem {
                    Label { Text("History", bundle: .main) } icon: { Image(systemName: "clock.arrow.circlepath") }
                }
                .tag(AppTab.history)
        }
        .tint(Color.trailGreen)
        .onAppear { StartupSignposts.endFirstScreen() }
        .onOpenURL(perform: handleOpenURL)
        // Once per launch: the model ignores a later run of this task.
        .task { await savedSessionOffer.restoreOnce() }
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

    // Tapping the Live Activity opens the app via this URL (system-handled —
    // no code needed for that part) and delivers it here. A cold launch is
    // handled by `SavedSessionOfferModel` (it offers the stored session), so
    // this only needs to work while the app process is already alive: whenever
    // a tracking session is genuinely live, TrackingView is already the top of
    // RouteTab's NavigationPath (it only pops on Stop), so opening the app is
    // enough on its own. The one thing this handler adds is switching back to
    // the Route tab, covering the case where the user had switched to History
    // while tracking continued in the background.
    private func handleOpenURL(_ url: URL) {
        guard url.scheme == TrackingLiveActivityConstants.urlScheme,
              url.host == TrackingLiveActivityConstants.trackingHost else { return }

        switch onEnum(of: KoinHelper().trackingSessionManager().currentState.value) {
        case .tracking, .paused:
            selectedTab = .route
        case .idle, .finished:
            break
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
                    opensRestoredSession: destination.opensRestoredSession
                )
                .toolbar(.hidden, for: .tabBar)
            }
            .onChange(of: savedSessionOffer.offer, initial: true) { _, offer in
                // Not for a session discarded since the offer was published (the Live Activity's Stop).
                guard offer != nil, let route = savedSessionOffer.takeOffer() else { return }
                path.append(TrackingDestination(route: route, opensRestoredSession: true))
            }
        }
    }
}

/// Pairs an `AppRouteTracking` payload with a UUID so each push gets a distinguishing
/// identity independent of the payload's own value equality. `AppRouteTracking` (Kotlin's
/// `AppRoute.Tracking`, bridged) has structural Equatable/Hashable conformance — pushing
/// it directly meant a second "Start Tracking" tap with unchanged Route state (same
/// startPoint/plannedRoutePoints/activityType) produced a value-identical path element to
/// the one just popped, which NavigationPath's diffing silently treated as no change,
/// never invoking `.navigationDestination(for:)`'s builder again. Hashable/Equatable here
/// are keyed on `id` alone, so two pushes are never mistaken for the same path element
/// regardless of what the underlying route data looks like.
private struct TrackingDestination: Hashable {
    let id = UUID()
    let route: AppRouteTracking
    /// Opened for the restored session the app offered, not with Start: its screen leaves when that session is
    /// gone by its first look (`TrackingViewModel.opensRestoredSession`).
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

    var body: some View {
        NavigationStack(path: $path) {
            HistoryView { activityId in
                path.append(
                    ActivityDetailsDestination(
                        route: AppRouteActivityDetails(activityId: activityId)
                    )
                )
            }
            .navigationDestination(for: ActivityDetailsDestination.self) { destination in
                DetailsView(activityId: destination.route.activityId)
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
    ContentView()
}
