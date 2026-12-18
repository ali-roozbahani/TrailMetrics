//
//  StartTrackingPanel.swift
//  Route
//

import DesignSystem
import SharedKit
import SwiftUI

/// The opacity of the locked type selector (design/route/spec.md#route.generating).
private let lockedSelectorOpacity = 0.5

/// The bottom panel of every state (design/route/spec.md, "Layout (both platforms)"): "Activity type", the type
/// selector, then `content`, the state's own content. A locked selector is dimmed to 50 % and cannot be changed
/// (#route.generating).
struct RoutePanel<Content: View>: View {
    let selectedActivityType: ActivityType?
    let isSelectorLocked: Bool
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
            .opacity(isSelectorLocked ? lockedSelectorOpacity : 1)
            .disabled(isSelectorLocked)
            content
        }
        .padding(TrailSpacing.space4)
        .background(TrailColor.surfaceContainer, in: RoundedRectangle(cornerRadius: TrailRadius.radiusXl))
        .panelElevation()
        // The UI tests check the panel's frame against the map's logo and the zoom buttons (D16).
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("route.panel")
    }
}

/// The panel's content once a route exists (design/route/spec.md#route.routed): Reset, and Start with the play icon.
struct StartTrackingPanel: View {
    let onResetClicked: () -> Void
    let onStartTrackingClicked: () -> Void

    var body: some View {
        PanelButtonRow {
            PanelResetButton(onResetClicked: onResetClicked)
            Button(action: onStartTrackingClicked) {
                Label { Text("Start", bundle: .module) } icon: { Image(systemName: "play.fill") }
            }
            .buttonStyle(PanelButtonStyle(kind: .primary))
            // The Tracking screen has a "Start" too (D6).
            .accessibilityIdentifier("route.startButton")
        }
    }
}

/// The panel's content with no point (design/route/spec.md#route.empty-no-type, #route.empty-type): the hint, then
/// Start, which starts tracking from the current location with no planned route (D4). Disabled while no type is chosen
/// (`hint` is then `.chooseToStart`) and until that location is known; while the permission is off, a line under it
/// says why ("Edge cases").
struct StartWithoutRoutePanelContent: View {
    let hint: ActivityTypeHint?
    let canStart: Bool
    let isLocationPermissionOff: Bool
    let onStartClicked: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: TrailSpacing.space3) {
            Group {
                if let hint {
                    hint.text
                } else {
                    Text("Tap the map to plan a route, or start right away.", bundle: .module)
                }
            }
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
            if isLocationPermissionOff {
                Text("route_start_needs_location", bundle: .module)
                    .font(TrailFont.bodySmall)
                    .foregroundStyle(TrailColor.onSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Reset in the panel: tonal, it clears the points and the route and keeps the type (O2).
struct PanelResetButton: View {
    let onResetClicked: () -> Void

    var body: some View {
        Button(action: onResetClicked) {
            Label { Text("Reset", bundle: .module) } icon: { Image(systemName: "arrow.counterclockwise") }
        }
        .buttonStyle(PanelButtonStyle(kind: .tonal))
        // The identifier of the top bar's Reset it replaces: the UI tests find Reset by it.
        .accessibilityIdentifier("route.resetButton")
    }
}

extension ActivityTypeHint {
    var text: Text {
        switch self {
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
        .background(TrailColor.surfaceVariant, in: Capsule())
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
                in: Capsule()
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

/// The panel's content with 1 or 2 points (design/route/spec.md#route.placing), with or without a type (D8): the
/// counter and the hint, the progress bar, Reset.
struct PlacingPanelContent: View {
    let pointCount: Int
    let requiredPointCount: Int
    let onResetClicked: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: TrailSpacing.space3) {
            HStack(alignment: .firstTextBaseline, spacing: TrailSpacing.space2) {
                Text("route_points_counter \(pointCount)", bundle: .module)
                    .font(TrailFont.titleMedium)
                    .foregroundStyle(TrailColor.onSurface)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Text("Tap a point to remove it", bundle: .module)
                    .font(TrailFont.bodySmall)
                    .foregroundStyle(TrailColor.onSurfaceVariant)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
            }
            PointsProgressBar(filled: pointCount, total: requiredPointCount)
            PanelResetButton(onResetClicked: onResetClicked)
        }
    }
}

/// The panel's content with enough points and no route yet (design/route/spec.md#route.ready, #route.ready-no-type):
/// "3 points placed", the hint while no type is chosen, then Reset and Generate. While the route is generated
/// `GeneratingPanelContent` replaces it.
struct ReadyPanelContent: View {
    let hint: ActivityTypeHint?
    let canGenerateRoute: Bool
    let onResetClicked: () -> Void
    let onGenerateRouteClicked: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: TrailSpacing.space3) {
            Text("3 points placed", bundle: .module)
                .font(TrailFont.titleMedium)
                .foregroundStyle(TrailColor.onSurface)
            if let hint {
                hint.text
                    .font(TrailFont.bodyMedium)
                    .foregroundStyle(TrailColor.onSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)
            }
            PanelButtonRow {
                PanelResetButton(onResetClicked: onResetClicked)
                GenerateRouteButton(
                    canGenerateRoute: canGenerateRoute,
                    onGenerateRouteClicked: onGenerateRouteClicked
                )
            }
        }
    }
}

/// Generate route. Shown from the third point only, not even disabled before it (D10).
struct GenerateRouteButton: View {
    let canGenerateRoute: Bool
    let onGenerateRouteClicked: () -> Void

    var body: some View {
        Button(action: onGenerateRouteClicked) {
            Text("Generate route", bundle: .module)
        }
        .buttonStyle(PanelButtonStyle(kind: .primary))
        .disabled(!canGenerateRoute)
        .accessibilityIdentifier("route.generateButton")
    }
}

/// `total` segments, the first `filled` in `primary`, the rest in `outline-variant`. Hidden from VoiceOver: the counter
/// says the same.
private struct PointsProgressBar: View {
    private static let height: CGFloat = 4
    private static let spacing: CGFloat = 6

    let filled: Int
    let total: Int

    var body: some View {
        HStack(spacing: Self.spacing) {
            ForEach(0..<total, id: \.self) { index in
                RoundedRectangle(cornerRadius: TrailRadius.radiusXs)
                    .fill(index < filled ? TrailColor.primary : TrailColor.outlineVariant)
                    .frame(height: Self.height)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Reset and the main action side by side, the first a third of the width and the second two thirds
/// (design/route/index.html, `.row`); the row is as tall as the taller one.
struct PanelButtonRow: Layout {
    private static let spacing = TrailSpacing.space2

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? naturalWidth(of: subviews)
        let height = zip(subviews, columnWidths(total: width, count: subviews.count))
            .map { subview, columnWidth in
                subview.sizeThatFits(ProposedViewSize(width: columnWidth, height: nil)).height
            }
            .max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var originX = bounds.minX
        for (subview, columnWidth) in zip(subviews, columnWidths(total: bounds.width, count: subviews.count)) {
            subview.place(
                at: CGPoint(x: originX, y: bounds.minY),
                proposal: ProposedViewSize(width: columnWidth, height: bounds.height)
            )
            originX += columnWidth + Self.spacing
        }
    }

    /// The first column has weight 1, every other one weight 2.
    private func columnWidths(total: CGFloat, count: Int) -> [CGFloat] {
        guard count > 0 else { return [] }
        let available = max(0, total - Self.spacing * CGFloat(count - 1))
        let unit = available / CGFloat(2 * count - 1)
        return (0..<count).map { $0 == 0 ? unit : 2 * unit }
    }

    private func naturalWidth(of subviews: Subviews) -> CGFloat {
        let widths = subviews.map { $0.sizeThatFits(.unspecified).width }
        return widths.reduce(0, +) + Self.spacing * CGFloat(max(0, widths.count - 1))
    }
}
