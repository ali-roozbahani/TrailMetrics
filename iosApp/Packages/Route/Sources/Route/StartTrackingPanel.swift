//
//  StartTrackingPanel.swift
//  Route
//

import DesignSystem
import SharedKit
import SwiftUI

struct StartTrackingPanel: View {
    let selectedActivityType: ActivityType
    let onActivityTypeSelected: (ActivityType) -> Void
    let onResetClicked: () -> Void
    let onStartTrackingClicked: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            ActivityTypeControl(
                selectedActivityType: selectedActivityType,
                onActivityTypeSelected: onActivityTypeSelected
            )

            HStack(spacing: 12) {
                Button(action: onResetClicked) {
                    Label { Text("Reset", bundle: .module) } icon: { Image(systemName: "arrow.clockwise") }
                }
                .buttonStyle(.bordered)
                .tint(TrailColor.primary)
                Button(action: onStartTrackingClicked) {
                    Text("Start Tracking", bundle: .module)
                        .foregroundStyle(TrailColor.onPrimary)
                }
                .buttonStyle(.borderedProminent)
                .tint(TrailColor.primary)
            }
        }
        .padding()
        .background(TrailColor.surfaceContainer, in: RoundedRectangle(cornerRadius: 16))
    }
}

/// Replaces a segmented `Picker` here: `Label(_, systemImage:)` doesn't render its icon
/// inside a segmented-style `Picker` on the tested iOS version, so this hand-rolled
/// equivalent shows an icon and text per `ActivityType`, highlighting the selection.
private struct ActivityTypeControl: View {
    let selectedActivityType: ActivityType
    let onActivityTypeSelected: (ActivityType) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(ActivityType.allCases, id: \.self) { activityType in
                segment(for: activityType)
            }
        }
        .padding(4)
        .background(TrailColor.surfaceVariant, in: RoundedRectangle(cornerRadius: 10))
    }

    private func segment(for activityType: ActivityType) -> some View {
        let isSelected = activityType == selectedActivityType
        return Button {
            onActivityTypeSelected(activityType)
        } label: {
            VStack(spacing: 2) {
                Image(systemName: activityType.symbolName)
                    .accessibilityHidden(true)
                Text(activityType.displayName)
                    .font(.caption)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .foregroundStyle(isSelected ? TrailColor.onPrimary : TrailColor.onSurface)
            .background(
                isSelected ? TrailColor.primary : Color.clear,
                in: RoundedRectangle(cornerRadius: 8)
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private extension ActivityType {
    var displayName: String {
        switch self {
        case .running: return String(localized: "Running", bundle: .module)
        case .cycling: return String(localized: "Cycling", bundle: .module)
        case .walking: return String(localized: "Walking", bundle: .module)
        }
    }

    var symbolName: String {
        switch self {
        case .running: return "figure.run"
        case .cycling: return "bicycle"
        case .walking: return "figure.walk"
        }
    }
}
