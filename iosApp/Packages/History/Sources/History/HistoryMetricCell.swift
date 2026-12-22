//
//  HistoryMetricCell.swift
//  History
//

import DesignSystem
import SwiftUI

/// One metric of the History card and of Detail (design/history/spec.md, "Metric component"): the icon and the label in
/// a row, the value under it, all centred.
struct HistoryMetricCell: View {
    enum Size {
        case card
        case detail

        fileprivate var value: CGFloat {
            switch self {
            case .card: return 18
            case .detail: return 24
            }
        }

        fileprivate var textStyle: Font.TextStyle {
            switch self {
            case .card: return .headline
            case .detail: return .title2
            }
        }
    }

    let label: Text
    let value: String
    let systemImage: String

    // No text style has the design's sizes, so they are scaled as the nearest one.
    @ScaledMetric private var valueSize: CGFloat
    @ScaledMetric(relativeTo: .caption) private var iconSize: CGFloat = 14

    init(label: Text, value: String, systemImage: String, size: Size) {
        self.label = label
        self.value = value
        self.systemImage = systemImage
        _valueSize = ScaledMetric(wrappedValue: size.value, relativeTo: size.textStyle)
    }

    var body: some View {
        VStack(spacing: 2) {
            HStack(spacing: TrailSpacing.space1) {
                Image(systemName: systemImage)
                    .font(.system(size: iconSize))
                    .accessibilityHidden(true)
                label
                    .font(TrailFont.bodySmall)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(TrailColor.onSurfaceVariant)
            Text(value)
                .font(.system(size: valueSize, weight: .bold))
                .foregroundStyle(TrailColor.onSurface)
                .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// Metrics in equal columns, fewer when a metric does not fit its column on one line (`MetricGridLayout`).
struct MetricGrid: Layout {
    let grid: MetricGridLayout

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? naturalWidth(of: subviews)
        return CGSize(width: width, height: frames(width: width, subviews: subviews).map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, frames(width: bounds.width, subviews: subviews)) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    private func frames(width: CGFloat, subviews: Subviews) -> [CGRect] {
        grid.frames(width: width, idealWidths: idealWidths(of: subviews)) { index, width in
            subviews[index].sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        }
    }

    private func idealWidths(of subviews: Subviews) -> [CGFloat] {
        subviews.map { $0.sizeThatFits(.unspecified).width }
    }

    private func naturalWidth(of subviews: Subviews) -> CGFloat {
        let columns = CGFloat(min(grid.maxColumns, subviews.count))
        return (idealWidths(of: subviews).max() ?? 0) * columns + grid.spacing * max(0, columns - 1)
    }
}

#Preview {
    MetricGrid(grid: MetricGridLayout(maxColumns: 2, spacing: TrailSpacing.space4)) {
        HistoryMetricCell(label: Text(verbatim: "Distance"), value: "5.23 km", systemImage: "timer", size: .detail)
        HistoryMetricCell(label: Text(verbatim: "Duration"), value: "31:08", systemImage: "timer", size: .detail)
    }
}
