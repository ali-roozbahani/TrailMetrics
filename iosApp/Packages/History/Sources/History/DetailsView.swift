//
//  DetailsView.swift
//  History
//

import DesignSystem
import SharedKit
import SwiftUI

public struct DetailsView: View {
    @StateObject private var viewModel: DetailsViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var showDeleteConfirmation = false

    private let onRepeatRoute: () -> Void

    /// `onRepeatRoute` opens the Route screen, which then shows this activity's route.
    public init(activityId: Int64, onRepeatRoute: @escaping () -> Void) {
        self.onRepeatRoute = onRepeatRoute
        _viewModel = StateObject(wrappedValue: DetailsViewModel(activityId: activityId))
    }

    public var body: some View {
        // The error alert sits on this container, one view level above the
        // delete-confirmation alert on `content`, so the two `.alert` modifiers don't
        // compete on the same view.
        ZStack {
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(TrailColor.background)
        .alert(
            Text("error_alert_title", bundle: .module),
            isPresented: Binding(
                get: { viewModel.errorMessage != nil },
                set: { isPresented in if !isPresented { viewModel.onErrorDismissed() } }
            ),
            presenting: viewModel.errorMessage
        ) { _ in
            Button { viewModel.onErrorDismissed() } label: { Text("ok_button", bundle: .module) }
        } message: { message in
            Text(message)
        }
    }

    private var content: some View {
        Group {
            if viewModel.isLoading {
                ProgressView()
                    .tint(TrailColor.onSurfaceVariant)
            } else if let activity = viewModel.activity, let plan = viewModel.mapPlan {
                DetailsContent(
                    activity: activity,
                    plan: plan,
                    onBackClicked: { dismiss() },
                    onDeleteClicked: { showDeleteConfirmation = true },
                    onRepeatRouteClicked: { viewModel.onRepeatRouteClicked(onReady: onRepeatRoute) }
                )
            } else {
                ActivityNotFound(onBackClicked: { dismiss() })
            }
        }
        // No system nav bar here: Back and Delete are both custom circular buttons
        // floating on the map (matching Android's DetailsScreen and this app's own
        // Route topBar), not nav-bar chrome that would push the map down.
        .toolbar(.hidden, for: .navigationBar)
        .alert(Text("delete_activity_title", bundle: .module), isPresented: $showDeleteConfirmation) {
            Button(role: .destructive) {
                viewModel.onDeleteConfirmed {
                    dismiss()
                }
            } label: {
                Text("delete_button", bundle: .module)
            }
            Button(role: .cancel) {} label: { Text("cancel_button", bundle: .module) }
        } message: {
            Text("delete_activity_message", bundle: .module)
        }
    }
}

/// The activity on a full-screen map with the panel over it (design/history/spec.md, "Detail panel").
private struct DetailsContent: View {
    let activity: ActivityRecord
    let plan: DetailsMapPlan
    let onBackClicked: () -> Void
    let onDeleteClicked: () -> Void
    let onRepeatRouteClicked: () -> Void
    /// The map's frame (the whole screen) and the edges of what covers it, all in the global space, for the map's
    /// padding (`DetailsMapInsets`) and the panel's largest height.
    @State private var mapFrame: CGRect = .zero
    @State private var topBarMaxY: CGFloat?
    @State private var panelMinY: CGFloat?
    @State private var safeAreaBottom: CGFloat = 0
    @State private var isMapLoaded = false

    var body: some View {
        ZStack {
            DetailsMapView(
                plan: plan,
                insets: DetailsMapInsets(mapFrame: mapFrame, topBarMaxY: topBarMaxY, panelMinY: panelMinY),
                isMapLoaded: $isMapLoaded
            )
            // Measured inside `ignoresSafeArea`: outside it the frame ends at the safe area.
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { mapFrame = $0 }
            .ignoresSafeArea()
            .accessibilityIdentifier(isMapLoaded ? "details.map.loaded" : "details.map")

            VStack(spacing: 0) {
                DetailsTopBar(onBackClicked: onBackClicked, onDeleteClicked: onDeleteClicked)
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { topBarMaxY = $0 }
                Spacer(minLength: 0)
                DetailsPanel(
                    activity: activity,
                    showsLegend: plan.showsLegend,
                    maxHeight: DetailsPanelLayout.maxHeight(screenHeight: mapFrame.height),
                    onRepeatRouteClicked: onRepeatRouteClicked
                )
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { panelMinY = $0 }
                .padding(.horizontal, TrailSpacing.space3)
                .padding(.bottom, DetailsPanelLayout.bottomPadding(safeAreaBottom: safeAreaBottom))
            }
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { safeAreaBottom = $0 }
        }
    }
}

/// Back and, with an activity, Delete, in one row so that they line up by construction.
private struct DetailsTopBar: View {
    let onBackClicked: () -> Void
    var onDeleteClicked: (() -> Void)?

    var body: some View {
        HStack {
            RoundMapButton(
                label: Text("Back", bundle: .module),
                systemImage: "chevron.left",
                iconColor: TrailColor.onSurface,
                action: onBackClicked
            )
            Spacer()
            if let onDeleteClicked {
                RoundMapButton(
                    label: Text("delete_button", bundle: .module),
                    systemImage: "trash",
                    iconColor: TrailColor.error,
                    action: onDeleteClicked
                )
                .accessibilityIdentifier("details.deleteButton")
            }
        }
        .padding(.horizontal, TrailSpacing.space4)
    }
}

/// The fallback for an activity that cannot be loaded: never a dead end (design/history/spec.md, "Unchanged").
private struct ActivityNotFound: View {
    let onBackClicked: () -> Void

    var body: some View {
        ZStack(alignment: .top) {
            Text("Activity Not Found", bundle: .module)
                .font(.body)
                .foregroundStyle(TrailColor.onSurfaceVariant)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            DetailsTopBar(onBackClicked: onBackClicked)
        }
    }
}
