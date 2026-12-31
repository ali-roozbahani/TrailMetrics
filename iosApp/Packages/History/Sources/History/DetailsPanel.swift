//
//  DetailsPanel.swift
//  History
//

import DesignSystem
import SharedKit
import SwiftUI

/// The panel over Detail's map (design/history/spec.md, "Detail panel"): the type and the date, the four values, the
/// legend and "Repeat route". Taller than `maxHeight` (half of the screen), as with large text, it scrolls.
struct DetailsPanel: View {
    let activity: ActivityRecord
    let showsLegend: Bool
    let maxHeight: CGFloat
    let onRepeatRouteClicked: () -> Void

    /// The content's own height, measured inside the scroll view: the panel is as tall, up to `maxHeight`.
    @State private var contentHeight: CGFloat = 0
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar

    var body: some View {
        ScrollView {
            content
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(contentHeight, maxHeight))
        .clipShape(RoundedRectangle(cornerRadius: TrailRadius.radiusXl))
        .background {
            RoundedRectangle(cornerRadius: TrailRadius.radiusXl)
                .fill(TrailColor.surfaceContainer)
                .trailElevation(.elevation2)
        }
        // The UI tests check the panel's frame against the map's logo.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("details.panel")
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: TrailSpacing.space4) {
            header
            values
            if showsLegend {
                legend
            }
            Button(action: onRepeatRouteClicked) { Text("Repeat route", bundle: .module) }
                .buttonStyle(PrimaryPillButtonStyle(width: .full))
                .disabled(!activity.canBeRepeated)
        }
        .padding(TrailSpacing.space4)
    }

    /// The type at the start and the date at the end of one row, or the date under the type when they do not fit.
    private var header: some View {
        let chip = ActivityTypeChip(activityType: activity.activityType, style: .panel)
        let date = Text(ActivityDateFormat(locale: locale, calendar: calendar).detailText(activity.startedAtDate))
            .font(TrailFont.titleMedium)
            .foregroundStyle(TrailColor.onSurface)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: TrailSpacing.space3) {
                chip
                Spacer(minLength: 0)
                date
            }
            VStack(alignment: .leading, spacing: TrailSpacing.space2) {
                chip
                date
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    private var values: some View {
        let format = MetricsFormat(locale: locale)
        return MetricGrid(grid: MetricGridLayout(maxColumns: 2, spacing: TrailSpacing.space4)) {
            HistoryMetricCell(
                label: Text("metric_distance", bundle: .module),
                value: format.distance(meters: activity.distanceMeters),
                systemImage: "point.topleft.down.curvedto.point.bottomright.up",
                size: .detail
            )
            HistoryMetricCell(
                label: Text("metric_duration", bundle: .module),
                value: format.elapsedTime(milliseconds: activity.durationMillis),
                systemImage: "timer",
                size: .detail
            )
            HistoryMetricCell(
                label: Text("Avg. Speed", bundle: .module),
                value: format.speed(
                    metersPerSecond: activity.averageSpeedMetersPerSecond.map { Double($0.floatValue) }
                ),
                systemImage: "speedometer",
                size: .detail
            )
            HistoryMetricCell(
                label: Text("metric_calories", bundle: .module),
                value: format.calories(kilocalories: activity.calories?.doubleValue),
                systemImage: "flame",
                size: .detail
            )
        }
    }

    private var legend: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: TrailSpacing.space4) { legendEntries }
            VStack(alignment: .leading, spacing: TrailSpacing.space2) { legendEntries }
        }
    }

    @ViewBuilder private var legendEntries: some View {
        LegendEntry(label: Text("Your path", bundle: .module), color: TrailColor.primary)
        LegendEntry(
            label: Text("Planned route", bundle: .module),
            color: TrailColor.onSurfaceVariant.opacity(DetailsMapColors.plannedLineOpacity)
        )
    }
}

private struct LegendEntry: View {
    // design/history/index.html, `.legend`.
    private static let lineSize = CGSize(width: 20, height: 4)
    private static let spacing: CGFloat = 6

    let label: Text
    let color: Color

    var body: some View {
        HStack(spacing: Self.spacing) {
            Capsule()
                .fill(color)
                .frame(width: Self.lineSize.width, height: Self.lineSize.height)
                .accessibilityHidden(true)
            label
                .font(TrailFont.bodySmall)
                .foregroundStyle(TrailColor.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
