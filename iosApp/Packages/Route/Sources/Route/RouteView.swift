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
    @State private var showProfileSheet = false
    @State private var errorMessage: String?
    @State private var showNoConnection = false
    @State private var mapView: GMSMapView?
    @State private var isMapLoaded = false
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
                startPoint: viewModel.startPoint,
                waypoints: viewModel.waypoints,
                generatedRoute: viewModel.generatedRoute,
                onMapTapped: viewModel.onMapTapped,
                onWaypointTapped: viewModel.onWaypointRemoved,
                mapView: $mapView,
                isMapLoaded: $isMapLoaded
            )
            .ignoresSafeArea()
            // A performance test waits for the loaded identifier (docs/performance/ios-first-map-frame.md); the UI
            // tests find the map by the prefix.
            .accessibilityIdentifier(isMapLoaded ? "route.map.loaded" : "route.map")

            if viewModel.startPoint == nil, !viewModel.isRoutePlanningOff, !viewModel.isDisclosurePresented {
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
        .alert(Text("No Connection", bundle: .module), isPresented: $showNoConnection) {
            Button(role: .cancel) {} label: { Text("Cancel", bundle: .module) }
            Button { viewModel.onGenerateRouteClicked() } label: { Text("Retry", bundle: .module) }
        } message: {
            Text("no_connection_message", bundle: .module)
        }
        .task {
            for await event in viewModel.makeEventsStream() {
                handle(event)
            }
        }
    }

    private func handle(_ event: RouteUiEvent) {
        switch event {
        case .showError(let error):
            errorMessage = error.message
        case .showNoConnection:
            showNoConnection = true
        case .requestUserProfile:
            showProfileSheet = true
        case .navigateToTracking(let startPoint, let plannedRoutePoints, let activityType):
            onNavigateToTracking(startPoint, plannedRoutePoints, activityType)
        }
    }

    private var topBar: some View {
        HStack {
            Button {
                showProfileSheet = true
            } label: {
                Image(systemName: "person.fill")
                    .foregroundStyle(TrailColor.primary)
                    .padding(12)
                    .background(TrailColor.surface, in: Circle())
            }
            .accessibilityLabel(Text("User Profile", bundle: .module))

            Spacer()

            Button {
                viewModel.onResetClicked()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .foregroundStyle(TrailColor.primary)
                    .padding(12)
                    .background(TrailColor.surface, in: Circle())
            }
            .accessibilityLabel(Text("Reset", bundle: .module))
            .accessibilityIdentifier("route.resetButton")
        }
    }

    private var zoomControls: some View {
        VStack(spacing: 12) {
            Button {
                zoom(by: 1)
            } label: {
                Image(systemName: "plus")
                    .foregroundStyle(TrailColor.primary)
                    .frame(width: zoomIconSize, height: zoomIconSize)
                    .padding(12)
                    .background(TrailColor.surface, in: Circle())
            }
            .accessibilityLabel(Text("Zoom in", bundle: .module))

            Button {
                zoom(by: -1)
            } label: {
                Image(systemName: "minus")
                    .foregroundStyle(TrailColor.primary)
                    .frame(width: zoomIconSize, height: zoomIconSize)
                    .padding(12)
                    .background(TrailColor.surface, in: Circle())
            }
            .accessibilityLabel(Text("Zoom out", bundle: .module))
        }
    }

    private func zoom(by delta: Float) {
        guard let mapView else { return }
        mapView.showZoom(mapView.camera.zoom + delta)
    }

    @ViewBuilder
    private var bottomPanel: some View {
        VStack(spacing: 12) {
            if viewModel.generatedRoute != nil, viewModel.startPoint != nil {
                StartTrackingPanel(
                    selectedActivityType: viewModel.selectedActivityType,
                    onActivityTypeSelected: viewModel.onActivityTypeSelected,
                    onResetClicked: viewModel.onResetClicked,
                    onStartTrackingClicked: viewModel.onStartTrackingClicked
                )
            }

            if viewModel.isRoutePlanningOff {
                routePlanningOffMessage
            } else if viewModel.generatedRoute == nil {
                Button {
                    viewModel.onGenerateRouteClicked()
                } label: {
                    if viewModel.isLoading {
                        ProgressView()
                            .tint(TrailColor.onSurfaceVariant)
                    } else {
                        Text("Generate Route", bundle: .module)
                            .foregroundStyle(
                                viewModel.canGenerateRoute ? TrailColor.onPrimary : TrailColor.onSurfaceVariant
                            )
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(TrailColor.primary)
                .disabled(!viewModel.canGenerateRoute)
                .accessibilityIdentifier("route.generateButton")
            }
        }
    }

    /// After "Not now": why nothing is planned, and the way to the disclosure again.
    private var routePlanningOffMessage: some View {
        VStack(spacing: 8) {
            Text("route_planning_off_message", bundle: .module)
                .font(.callout)
                .foregroundStyle(TrailColor.onSurface)
                .multilineTextAlignment(.center)
            Button {
                viewModel.onTurnOnRoutePlanningClicked()
            } label: {
                Text("route_planning_turn_on", bundle: .module)
                    .foregroundStyle(TrailColor.onPrimary)
            }
            .buttonStyle(.borderedProminent)
            .tint(TrailColor.primary)
        }
        .padding()
        .background(TrailColor.surfaceContainer, in: RoundedRectangle(cornerRadius: 12))
    }
}
