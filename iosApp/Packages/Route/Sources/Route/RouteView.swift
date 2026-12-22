//
//  RouteView.swift
//  Route
//

import DesignSystem
import GoogleMaps
import SharedKit
import SwiftUI

public struct RouteView: View {
    @StateObject private var viewModel = RouteViewModel()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var showProfileSheet = false
    @State private var errorMessage: String?
    @State private var mapView: GMSMapView?
    @State private var isMapLoaded = false
    /// The map's and the panel's edges in the global space, for the map's bottom padding (`routeMapBottomPadding`).
    @State private var mapMaxY: CGFloat = 0
    /// The map's height, the screen's: the panel is at most half of it (`RoutePanelLayout.maxHeight`).
    @State private var mapHeight: CGFloat = 0
    @State private var panelMinY: CGFloat = 0
    @ScaledMetric private var zoomIconSize: CGFloat = 20

    private let onNavigateToTracking: (Coordinates, [Coordinates], ActivityType) -> Void

    public init(onNavigateToTracking: @escaping (Coordinates, [Coordinates], ActivityType) -> Void) {
        self.onNavigateToTracking = onNavigateToTracking
    }

    public var body: some View {
        if RouteMapConfiguration.isMapAvailable {
            mapScreen
        } else {
            RouteMapUnavailableView()
        }
    }

    private var mapScreen: some View {
        ZStack {
            RouteMapView(
                startPoint: viewModel.startPointOnMap,
                waypoints: viewModel.waypoints,
                generatedRoute: viewModel.generatedRoute,
                onMapTapped: viewModel.onMapTapped,
                onWaypointTapped: viewModel.onWaypointRemoved,
                bottomPadding: routeMapBottomPadding(mapMaxY: mapMaxY, panelMinY: panelMinY),
                mapView: $mapView,
                isMapLoaded: $isMapLoaded
            )
            // Measured inside `ignoresSafeArea`: outside it the frame ends at the safe area, above the tab bar, and the
            // padding came out short by the tab bar's height, so the panel covered the logo (D16).
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                mapMaxY = frame.maxY
                mapHeight = frame.height
            }
            .ignoresSafeArea()
            // A performance test waits for the loaded identifier (docs/performance/ios-first-map-frame.md); the UI
            // tests find the map by the prefix.
            .accessibilityIdentifier(isMapLoaded ? "route.map.loaded" : "route.map")

            if viewModel.startPoint == nil, !viewModel.isRoutePlanningOff, !viewModel.isDisclosurePresented,
               !viewModel.isLocationPermissionOff {
                ProgressView()
                    .tint(TrailColor.onSurfaceVariant)
            }

            VStack {
                topBar
                Spacer()
                HStack {
                    Spacer()
                    zoomControls
                }
                bottomPanel
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { panelMinY = $0 }
            }
            .padding()
            .sheet(isPresented: Binding(get: { viewModel.isDisclosurePresented }, set: { _ in })) {
                LocationDisclosureSheet(
                    onContinue: viewModel.onDisclosureAccepted,
                    onNotNow: viewModel.onDisclosureDeclined
                )
            }
        }
        .sheet(isPresented: $showProfileSheet, onDismiss: viewModel.onProfileSheetClosed) {
            UserProfileSheet(
                initialWeightKg: viewModel.userProfile?.weightKg,
                themeMode: viewModel.themeMode,
                themeErrorMessage: viewModel.themeModeError?.message,
                onThemeModeSelected: viewModel.onThemeModeSelected,
                onSave: { weightKg in
                    viewModel.saveUserProfile(weightKg: weightKg)
                    showProfileSheet = false
                },
                onDismiss: { showProfileSheet = false }
            )
        }
        .alert(
            Text("Error", bundle: .module),
            isPresented: Binding(get: { errorMessage != nil }, set: { isPresented in
                if !isPresented { errorMessage = nil }
            }),
            presenting: errorMessage
        ) { _ in
            Button { errorMessage = nil } label: { Text("OK", bundle: .module) }
        } message: { message in
            Text(message)
        }
        .task {
            for await event in viewModel.makeEventsStream() {
                handle(event)
            }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await viewModel.observeStreak()
        }
        // Back from Settings, where the user may have turned the location permission on.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { viewModel.onAppBecameActive() }
        }
    }

    /// The app's own page in Settings, where its location permission is.
    private func openAppSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }

    private func handle(_ event: RouteUiEvent) {
        switch event {
        case .showError(let error):
            errorMessage = error.message
        case .requestUserProfile:
            showProfileSheet = true
        case .navigateToTracking(let startPoint, let plannedRoutePoints, let activityType):
            onNavigateToTracking(startPoint, plannedRoutePoints, activityType)
        }
    }

    private var topBar: some View {
        // Top: a pill that grows with the text size leaves the profile button where it is.
        HStack(alignment: .top, spacing: TrailSpacing.space2) {
            Button {
                showProfileSheet = true
            } label: {
                Image(systemName: "person")
                    .foregroundStyle(TrailColor.primary)
                    .padding(12)
                    .background(TrailColor.surface, in: Circle())
            }
            .accessibilityLabel(Text("User Profile", bundle: .module))

            if let streak = viewModel.streak {
                StreakPill(streak: streak)
                    // Above it no room is left between the profile button, the zoom buttons and the half-screen panel:
                    // the pill would leave the screen or cover them. A long press shows its text large instead.
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            }

            // No Reset here: it lives in the panel (design/route/spec.md, "Layout (both platforms)").
            Spacer(minLength: 0)
        }
    }

    private var zoomControls: some View {
        VStack(spacing: 12) {
            zoomButton(systemName: "plus", delta: 1, label: Text("Zoom in", bundle: .module))
            zoomButton(systemName: "minus", delta: -1, label: Text("Zoom out", bundle: .module))
        }
    }

    private func zoomButton(systemName: String, delta: Float, label: Text) -> some View {
        Button {
            zoom(by: delta)
        } label: {
            Image(systemName: systemName)
                .foregroundStyle(TrailColor.primary)
                .frame(width: zoomIconSize, height: zoomIconSize)
                .padding(12)
                .background(TrailColor.surface, in: Circle())
        }
        .accessibilityLabel(label)
    }

    private func zoom(by delta: Float) {
        guard let mapView else { return }
        mapView.showZoom(mapView.camera.zoom + delta)
    }

    /// The panel holds the type selector in every state (design/route/spec.md, "Layout (both platforms)").
    private var bottomPanel: some View {
        RoutePanel(
            selectedActivityType: viewModel.selectedActivityType,
            isSelectorLocked: viewModel.isLoading,
            maxHeight: RoutePanelLayout.maxHeight(screenHeight: mapHeight),
            onActivityTypeSelected: viewModel.onActivityTypeSelected
        ) {
            if viewModel.isLocationPermissionOff {
                LocationPermissionOffBanner(onSettingsClicked: openAppSettings)
            }

            if viewModel.generatedRoute != nil, viewModel.startPoint != nil, !viewModel.isLoading {
                if let routeSummary = viewModel.routeSummary {
                    RouteSummaryStats(summary: routeSummary)
                }
                StartTrackingPanel(
                    onResetClicked: viewModel.onResetClicked,
                    onStartTrackingClicked: viewModel.onStartTrackingClicked
                )
            }

            if viewModel.isRoutePlanningOff {
                routePlanningOffMessage
            } else if viewModel.isLoading {
                GeneratingPanelContent(activityType: viewModel.selectedActivityType)
            } else if let generationError = viewModel.generationError {
                GenerationErrorPanelContent(
                    error: generationError,
                    onResetClicked: viewModel.onResetClicked,
                    onTryAgainClicked: viewModel.onGenerateRouteClicked
                )
            } else if viewModel.generatedRoute == nil {
                planningContent
            }
        }
    }

    /// The content before a route exists, by the number of points (design/route/spec.md, "States").
    @ViewBuilder private var planningContent: some View {
        switch viewModel.planningStep {
        case .empty:
            StartWithoutRoutePanelContent(
                hint: viewModel.activityTypeHint,
                canStart: viewModel.canStartWithoutRoute,
                isLocationPermissionOff: viewModel.isLocationPermissionOff,
                onStartClicked: viewModel.onStartTrackingClicked
            )
        case .placing(let pointCount):
            PlacingPanelContent(
                pointCount: pointCount,
                requiredPointCount: RouteViewModel.minWaypoints,
                onResetClicked: viewModel.onResetClicked
            )
        case .ready:
            ReadyPanelContent(
                hint: viewModel.activityTypeHint,
                canGenerateRoute: viewModel.canGenerateRoute,
                onResetClicked: viewModel.onResetClicked,
                onGenerateRouteClicked: viewModel.onGenerateRouteClicked
            )
        }
    }

    /// After "Not now": why nothing is planned, and the way to the disclosure again.
    private var routePlanningOffMessage: some View {
        VStack(spacing: TrailSpacing.space2) {
            Text("route_planning_off_message", bundle: .module)
                .font(.callout)
                .foregroundStyle(TrailColor.onSurface)
                .multilineTextAlignment(.center)
            Button {
                viewModel.onTurnOnRoutePlanningClicked()
            } label: {
                Text("route_planning_turn_on", bundle: .module)
            }
            .buttonStyle(PanelButtonStyle(kind: .primary))
            .accessibilityIdentifier("route.turnOnRoutePlanningButton")
        }
        .frame(maxWidth: .infinity)
    }
}

/// The panel's content while the route is generated (design/route/spec.md#route.generating): a spinner and "Generating
/// your {type} route…", nothing to tap (no Reset, no Generate). Without a type, which the screen never generates for,
/// the spinner alone. At the accessibility text sizes the text is under the spinner, at the panel's whole width (D22).
struct GeneratingPanelContent: View {
    private static let minHeight: CGFloat = 52

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let activityType: ActivityType?

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: TrailSpacing.space3))
            : AnyLayout(HStackLayout(spacing: TrailSpacing.space3))
        layout {
            ProgressView()
                .tint(TrailColor.primary)
            if let activityType {
                activityType.generatingRouteText
                    .font(TrailFont.bodyLarge)
                    .foregroundStyle(TrailColor.onSurface)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: Self.minHeight, alignment: .leading)
    }
}

/// The panel's content after a failed generation (design/route/spec.md#route.error-offline): the banner in
/// `error-container`, at most two lines, then Reset and a primary Try again, which generates again. The points and the
/// dashed preview stay on the map.
struct GenerationErrorPanelContent: View {
    let error: RouteGenerationError
    let onResetClicked: () -> Void
    let onTryAgainClicked: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: TrailSpacing.space3) {
            PanelErrorBanner(text: error.bannerText)
            PanelButtonRow {
                PanelResetButton(onResetClicked: onResetClicked)
                Button(action: onTryAgainClicked) {
                    Text("Try again", bundle: .module)
                }
                .buttonStyle(PanelButtonStyle(kind: .primary))
                .accessibilityIdentifier("route.tryAgainButton")
            }
        }
    }
}

/// The location permission is off (design/route/spec.md#route.error-offline, "Edge cases"): the error banner, then
/// Settings, which opens the app's page in the Settings app.
struct LocationPermissionOffBanner: View {
    let onSettingsClicked: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: TrailSpacing.space3) {
            PanelErrorBanner(text: Text("route_error_location_permission_off", bundle: .module))
            Button(action: onSettingsClicked) {
                Text("Settings", bundle: .module)
            }
            .buttonStyle(PanelButtonStyle(kind: .primary))
            .accessibilityIdentifier("route.settingsButton")
        }
    }
}

/// The panel's error banner: `error-container`, `radius-lg`. No line limit: the texts fit in two lines at the default
/// size (the spec's "two lines at most"), and with large text the whole text wraps, never cut short (D21).
struct PanelErrorBanner: View {
    let text: Text

    var body: some View {
        text
            .font(TrailFont.bodyMedium)
            .foregroundStyle(TrailColor.onErrorContainer)
            // The panel scrolls when it grows past half of the screen, so the banner takes the height its text needs.
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, TrailSpacing.space4)
            .padding(.vertical, TrailSpacing.space3)
            .background(TrailColor.errorContainer, in: RoundedRectangle(cornerRadius: TrailRadius.radiusLg))
    }
}

/// The routed panel's figures above Reset and Start (design/route/spec.md#route.routed): the distance, then the
/// estimated time, each a value over its label and one VoiceOver element; one under the other at the accessibility
/// text sizes (D22).
struct RouteSummaryStats: View {
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let summary: RouteSummary

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: TrailSpacing.space3))
            : AnyLayout(HStackLayout(alignment: .top, spacing: TrailSpacing.space6))
        layout {
            stat(value: summary.distanceText(locale: locale), label: Text("Distance", bundle: .module))
            stat(
                value: summary.estimatedTimeText(locale: locale),
                label: Text(summary.estimatedTimeLabel(locale: locale))
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func stat(value: String, label: Text) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value)
                .font(TrailFont.headlineMedium.weight(.medium))
                .foregroundStyle(TrailColor.onSurface)
            label
                .font(TrailFont.bodySmall)
                .foregroundStyle(TrailColor.onSurfaceVariant)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}
