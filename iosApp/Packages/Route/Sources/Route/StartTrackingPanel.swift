//
//  StartTrackingPanel.swift
//  Route
//

import DesignSystem
import SharedKit
import SwiftUI

/// The bottom panel of every state (design/route/spec.md, "Layout (both platforms)"): "Activity type", the type
/// selector, then `content`, the state's own content.
struct RoutePanel<Content: View>: View {
    let selectedActivityType: ActivityType?
    let onActivityTypeSelected: (ActivityType) -> Void
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: TrailSpacing.space3) {
            VStack(alignment: .leading, spacing: TrailSpacing.space2) {
                Text("Activity type", bundle: .module)
                    .font(TrailFont.bodySmall)
                    .foregroundStyle(TrailColor.onSurfaceVariant)
                ActivityTypeControl(
                    selectedActivityType: selectedActivityType,
                    onActivityTypeSelected: onActivityTypeSelected
                )
            }
            content
        }
        .padding(TrailSpacing.space4)
        .background(TrailColor.surfaceContainer, in: RoundedRectangle(cornerRadius: TrailRadius.radiusXl))
        .panelElevation()
    }
}

/// The panel's content once a route exists: Reset and Start Tracking.
struct StartTrackingPanel: View {
    let onResetClicked: () -> Void
    let onStartTrackingClicked: () -> Void

    var body: some View {
        HStack(spacing: TrailSpacing.space3) {
            Button(action: onResetClicked) {
                Label { Text("Reset", bundle: .module) } icon: { Image(systemName: "arrow.clockwise") }
            }
            .buttonStyle(PanelButtonStyle(kind: .tonal))
            Button(action: onStartTrackingClicked) {
                Text("Start Tracking", bundle: .module)
            }
            .buttonStyle(PanelButtonStyle(kind: .primary))
        }
    }
}

/// The panel's content with a type and no point (design/route/spec.md#route.empty-type): the hint, then Start, which
/// starts tracking from the current location with no planned route (D4). Disabled until that location is known.
struct StartWithoutRoutePanelContent: View {
    let canStart: Bool
    let onStartClicked: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: TrailSpacing.space3) {
            Text("Tap the map to plan a route, or start right away.", bundle: .module)
                .font(TrailFont.bodyMedium)
                .foregroundStyle(TrailColor.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: onStartClicked) {
                Label { Text("Start", bundle: .module) } icon: { Image(systemName: "play.fill") }
            }
            .buttonStyle(PanelButtonStyle(kind: .primary))
            .disabled(!canStart)
            // The Tracking screen has a "Start" too (D6).
            .accessibilityIdentifier("route.startWithoutRouteButton")
        }
    }
}

/// The panel's content before a route exists: the hint while no type is chosen, then Generate.
struct GenerateRoutePanelContent: View {
    let hint: ActivityTypeHint?
    let isLoading: Bool
    let canGenerateRoute: Bool
    let onGenerateRouteClicked: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: TrailSpacing.space3) {
            if let hint {
                hintText(hint)
                    .font(TrailFont.bodyMedium)
                    .foregroundStyle(TrailColor.onSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(action: onGenerateRouteClicked) {
                if isLoading {
                    ProgressView()
                        .tint(TrailColor.onSurfaceVariant)
                } else {
                    Text("Generate Route", bundle: .module)
                }
            }
            .buttonStyle(PanelButtonStyle(kind: .primary))
            .disabled(!canGenerateRoute)
            .accessibilityIdentifier("route.generateButton")
        }
    }

    private func hintText(_ hint: ActivityTypeHint) -> Text {
        switch hint {
        case .chooseToStart: Text("Choose an activity type to start.", bundle: .module)
        case .chooseFirst: Text("Choose an activity type first.", bundle: .module)
        }
    }
}

/// A panel button: `radius-full`, at least 50 pt tall (it grows with the text), the full width it is given.
struct PanelButtonStyle: ButtonStyle {
    enum Kind {
        /// `primary`: the main action.
        case primary
        /// `secondary-container`: Reset.
        case tonal
    }

    let kind: Kind

    func makeBody(configuration: Configuration) -> some View {
        PanelButtonLabel(configuration: configuration, kind: kind)
    }
}

private struct PanelButtonLabel: View {
    private static let minHeight: CGFloat = 50
    // The disabled look of design/route/index.html: `on-surface` at 12 % behind, at 38 % for the text.
    private static let disabledContainerOpacity = 0.12
    private static let disabledContentOpacity = 0.38
    private static let pressedOpacity = 0.8

    @Environment(\.isEnabled) private var isEnabled

    let configuration: ButtonStyle.Configuration
    let kind: PanelButtonStyle.Kind

    var body: some View {
        configuration.label
            .font(TrailFont.titleMedium)
            .multilineTextAlignment(.center)
            .foregroundStyle(contentColor)
            .padding(.horizontal, TrailSpacing.space4)
            .padding(.vertical, TrailSpacing.space2)
            .frame(maxWidth: .infinity, minHeight: Self.minHeight)
            .background(containerColor, in: Capsule())
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? Self.pressedOpacity : 1)
    }

    private var containerColor: Color {
        guard isEnabled else { return TrailColor.onSurface.opacity(Self.disabledContainerOpacity) }
        switch kind {
        case .primary: return TrailColor.primary
        case .tonal: return TrailColor.secondaryContainer
        }
    }

    private var contentColor: Color {
        guard isEnabled else { return TrailColor.onSurface.opacity(Self.disabledContentOpacity) }
        switch kind {
        case .primary: return TrailColor.onPrimary
        case .tonal: return TrailColor.onSecondaryContainer
        }
    }
}

private extension View {
    /// `elevation-2` of design/tokens.json ("0 2px 6px 2px" at 15 %, "0 1px 2px 0" at 30 %). SwiftUI's radius is
    /// about half a CSS blur, and a shadow has no spread.
    func panelElevation() -> some View {
        shadow(color: TrailColor.scrim.opacity(0.15), radius: 3, x: 0, y: 2)
            .shadow(color: TrailColor.scrim.opacity(0.3), radius: 1, x: 0, y: 1)
    }
}

/// Replaces a segmented `Picker` here: `Label(_, systemImage:)` doesn't render its icon
/// inside a segmented-style `Picker` on the tested iOS version, so this hand-rolled
/// equivalent shows an icon and text per `ActivityType`, highlighting the selection.
/// With no type chosen, no segment is highlighted.
private struct ActivityTypeControl: View {
    let selectedActivityType: ActivityType?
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
