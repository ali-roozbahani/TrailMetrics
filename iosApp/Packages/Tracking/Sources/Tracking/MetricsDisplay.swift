//
//  MetricsDisplay.swift
//  Tracking
//

import DesignSystem
import SharedKit
import SwiftUI

struct MetricsDisplay: View {
    let metrics: TrackingMetrics
    /// The time to show (`TrackingViewModel.displayedElapsedMillis`), not `metrics.elapsedMillis`. Read again once a
    /// second while this panel is on screen, so the time moves between location events and only this panel
    /// re-renders for it.
    let elapsedMillis: () -> Int64
    /// `domain`'s choice of speed (`TrackingViewModel.shownSpeed`): the last fix's while Tracking, the session's
    /// average while Paused and Finished.
    let speed: ShownSpeed?
    let calories: Double?
    /// The metrics follow the locale SwiftUI hands down (the system's, or the one a scene or a UI test's launch sets).
    @Environment(\.locale) private var locale

    var body: some View {
        let format = MetricsFormat(locale: locale)
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                TrackingMetricCell(
                    label: Text("Distance", bundle: .module),
                    value: format.distance(meters: metrics.distanceMeters),
                    systemImage: "point.topleft.down.curvedto.point.bottomright.up"
                )
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    TrackingMetricCell(
                        label: Text("Time", bundle: .module),
                        value: format.elapsedTime(milliseconds: elapsedMillis()),
                        systemImage: "timer"
                    )
                }
            }
            HStack(spacing: 8) {
                TrackingMetricCell(
                    label: speedLabel,
                    value: format.speed(metersPerSecond: speed?.metersPerSecond.map { Double($0.floatValue) }),
                    systemImage: "speedometer"
                )
                TrackingMetricCell(
                    label: Text("Calories", bundle: .module),
                    value: format.calories(kilocalories: calories),
                    systemImage: "flame"
                )
            }
        }
        .padding(8)
        .background(TrailColor.surfaceContainer, in: RoundedRectangle(cornerRadius: 16))
    }

    private var speedLabel: Text {
        switch speed?.kind {
        case .average: return Text("Avg. Speed", bundle: .module)
        case .current, nil: return Text("Speed", bundle: .module)
        }
    }
}

/// design/tracking/spec.md, tracking.waiting.
struct FindingLocationChip: View {
    var body: some View {
        Text("Finding your location…", bundle: .module)
            .font(TrailFont.labelLarge)
            .foregroundStyle(TrailColor.onWarningContainer)
            .padding(.horizontal, TrailSpacing.space3)
            .padding(.vertical, TrailSpacing.space2)
            .background(TrailColor.warningContainer, in: Capsule())
    }
}

/// Why recording could not start (design/tracking/spec.md, tracking.not-started).
struct StartFailureMessage: View {
    let text: String

    var body: some View {
        Text(text)
            .font(TrailFont.bodyMedium)
            .foregroundStyle(TrailColor.inverseOnSurface)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(TrailSpacing.space4)
            .background(TrailColor.inverseSurface, in: RoundedRectangle(cornerRadius: TrailRadius.radiusSm))
    }
}

private struct TrackingMetricCell: View {
    let label: Text
    let value: String
    let systemImage: String

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: systemImage)
                    .accessibilityHidden(true)
                label
                    .font(.caption)
                    .foregroundStyle(TrailColor.onSurfaceVariant)
            }
            Text(value)
                .font(.headline)
        }
        .foregroundStyle(TrailColor.onSurface)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }
}
