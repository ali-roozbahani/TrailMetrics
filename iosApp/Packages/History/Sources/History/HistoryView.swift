//
//  HistoryView.swift
//  History
//
//  Created by Ali Roozbahani on 09.09.26.
//

import DesignSystem
import SharedKit
import SwiftUI

public struct HistoryView: View {
    @StateObject private var viewModel = HistoryViewModel()
    @State private var activityPendingDelete: ActivitySummary?

    let onActivitySelected: (Int64) -> Void

    public init(onActivitySelected: @escaping (Int64) -> Void) {
        self.onActivitySelected = onActivitySelected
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
            } else if viewModel.isEmpty {
                Text("No Activities yet", bundle: .module)
                    .font(.body)
                    .foregroundStyle(TrailColor.onSurfaceVariant)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(viewModel.activities, id: \.id) { activity in
                            Button {
                                onActivitySelected(activity.id)
                            } label: {
                                ActivityRow(
                                    activity: activity,
                                    snapshotURL: viewModel.snapshotURL(for: activity),
                                    onDeleteClicked: { activityPendingDelete = activity }
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("history.activityRow")
                        }
                    }
                    .padding(16)
                }
            }
        }
        .task {
            await viewModel.observe()
        }
        .alert(
            Text("delete_activity_title", bundle: .module),
            isPresented: Binding(
                get: { activityPendingDelete != nil },
                set: { isPresented in if !isPresented { activityPendingDelete = nil } }
            )
        ) {
            Button(role: .destructive) {
                if let activity = activityPendingDelete {
                    viewModel.onDeleteActivity(activity)
                }
                activityPendingDelete = nil
            } label: {
                Text("delete_button", bundle: .module)
            }
            Button(role: .cancel) {} label: { Text("cancel_button", bundle: .module) }
        } message: {
            Text("delete_activity_message", bundle: .module)
        }
    }
}

private struct ActivityRow: View {
    let activity: ActivitySummary
    let snapshotURL: URL?
    let onDeleteClicked: () -> Void
    /// The metrics follow the locale SwiftUI hands down (the system's, or the one a scene or a test sets).
    @Environment(\.locale) private var locale

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                snapshot
                    .frame(height: 160)
                    .frame(maxWidth: .infinity)
                    .clipped()

                activityTypeBadge
                    .padding(8)

                HStack(spacing: 6) {
                    dateBadge
                    deleteButton
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .trailing)
            }

            let format = MetricsFormat(locale: locale)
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
                HistoryMetricCell(
                    label: Text("metric_calories", bundle: .module),
                    value: format.calories(kilocalories: activity.calories?.doubleValue),
                    systemImage: "flame"
                )
            }
            .padding(8)
        }
        .background(TrailColor.surfaceContainer)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder
    private var snapshot: some View {
        if let url = snapshotURL {
            AsyncImage(url: url) { phase in
                if case .success(let image) = phase {
                    image
                        .resizable()
                        .scaledToFill()
                        // Disables Live Text/Image Analysis interaction on the map
                        // snapshot (it auto-attaches to images with recognizable text,
                        // like street labels, and was intercepting taps meant for this
                        // row's Button).
                        .allowsHitTesting(false)
                        // Only a loaded image has it: the UI test that shows the row's snapshot waits for it.
                        .accessibilityIdentifier("history.activityRow.snapshot")
                } else {
                    TrailColor.surfaceContainerHigh
                }
            }
        } else {
            TrailColor.surfaceContainerHigh
        }
    }

    private var activityTypeBadge: some View {
        HStack(spacing: 4) {
            Image(systemName: activity.activityType.iconName)
                .foregroundStyle(TrailColor.primary)
                .accessibilityHidden(true)
            Text(activity.activityType.displayName)
                .font(.caption.weight(.medium))
                .foregroundStyle(TrailColor.onSurface)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(TrailColor.surface, in: RoundedRectangle(cornerRadius: 8))
    }

    private var dateBadge: some View {
        Text(Self.dateFormatter.string(from: activity.startedAtDate))
            .font(.caption2)
            .foregroundStyle(TrailColor.onSurface)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(TrailColor.surface, in: RoundedRectangle(cornerRadius: 8))
    }

    private var deleteButton: some View {
        Button(action: onDeleteClicked) {
            Image(systemName: "trash")
                .font(.caption2)
                .foregroundStyle(TrailColor.error)
                .padding(6)
                .background(TrailColor.surface, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("delete_button", bundle: .module))
    }
}

extension ActivitySummary {
    var startedAtDate: Date {
        Date(timeIntervalSince1970: Double(startedAtEpochMillis) / 1000)
    }
}

extension ActivityType {
    var iconName: String {
        switch self {
        case .running: return "figure.run"
        case .cycling: return "figure.outdoor.cycle"
        case .walking: return "figure.walk"
        }
    }

    var displayName: String {
        switch self {
        case .running: return String(localized: "Running", bundle: .module)
        case .cycling: return String(localized: "Cycling", bundle: .module)
        case .walking: return String(localized: "Walking", bundle: .module)
        }
    }
}
