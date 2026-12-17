//
//  PlanningPanelContent.swift
//  Route
//

import DesignSystem
import SwiftUI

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
/// "3 points placed", the hint while no type is chosen, then Reset and Generate. Reset stays while the route is
/// generated.
struct ReadyPanelContent: View {
    let hint: ActivityTypeHint?
    let isLoading: Bool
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
                    isLoading: isLoading,
                    canGenerateRoute: canGenerateRoute,
                    onGenerateRouteClicked: onGenerateRouteClicked
                )
            }
        }
    }
}

/// Generate route: a spinner instead of its text while the route is generated.
struct GenerateRouteButton: View {
    let isLoading: Bool
    let canGenerateRoute: Bool
    let onGenerateRouteClicked: () -> Void

    var body: some View {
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
private struct PanelButtonRow: Layout {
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
