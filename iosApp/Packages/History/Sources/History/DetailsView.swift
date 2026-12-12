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

    public init(activityId: Int64) {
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
            } else if let activity = viewModel.activity {
                DetailsContent(
                    activity: activity,
                    onBackClicked: { dismiss() },
                    onDeleteClicked: { showDeleteConfirmation = true }
                )
            } else {
                Text("Activity Not Found", bundle: .module)
                    .font(.body)
                    .foregroundStyle(TrailColor.onSurfaceVariant)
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

private struct DetailsContent: View {
    let activity: ActivityRecord
    let onBackClicked: () -> Void
    let onDeleteClicked: () -> Void
    /// The metrics follow the locale SwiftUI hands down (the system's, or the one a scene or a test sets).
    @Environment(\.locale) private var locale

    var body: some View {
        let format = MetricsFormat(locale: locale)
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                DetailsMapView(plan: DetailsMapPlan(activity: activity))
                .frame(height: 280)

                topBar
                    .padding()
            }

            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    HistoryMetricCell(
                        label: Text("metric_distance", bundle: .module),
                        value: format.distance(meters: activity.distanceMeters),
                        systemImage: "point.topleft.down.curvedto.point.bottomright.up"
                    )
                    HistoryMetricCell(
                        label: Text("metric_duration", bundle: .module),
                        value: format.elapsedTime(milliseconds: activity.durationMillis),
                        systemImage: "timer"
                    )
                }
                HStack(spacing: 8) {
                    HistoryMetricCell(
                        label: Text("Avg. Speed", bundle: .module),
                        value: format.speed(
                            metersPerSecond: activity.averageSpeedMetersPerSecond.map { Double($0.floatValue) }
                        ),
                        systemImage: "speedometer"
                    )
                    HistoryMetricCell(
                        label: Text("metric_calories", bundle: .module),
                        value: format.calories(kilocalories: activity.calories?.doubleValue),
                        systemImage: "flame"
                    )
                }
            }
            .padding(12)
            .background(TrailColor.surfaceContainer, in: RoundedRectangle(cornerRadius: 16))
            .padding(12)

            Spacer()
        }
    }

    // Mirrors Route's `topBar` (RouteView.swift): an HStack of circular
    // buttons with a Spacer between, so Back and Delete share one
    // padding value and land in the same row by construction.
    private var topBar: some View {
        HStack {
            Button(action: onBackClicked) {
                Image(systemName: "chevron.left")
                    .foregroundStyle(TrailColor.onSurface)
                    .padding(12)
                    .background(TrailColor.surface, in: Circle())
            }
            .accessibilityLabel(Text("Back", bundle: .module))

            Spacer()

            Button(action: onDeleteClicked) {
                Image(systemName: "trash")
                    .foregroundStyle(TrailColor.error)
                    .padding(12)
                    .background(TrailColor.surface, in: Circle())
            }
            .accessibilityLabel(Text("delete_button", bundle: .module))
            .accessibilityIdentifier("details.deleteButton")
        }
    }
}
