//
//  HistoryCard.swift
//  History
//

import DesignSystem
import SharedKit
import SwiftUI

/// One activity of the History list (design/history/spec.md, "History card"): the map image under the type, the date
/// and the values. It grows with its text.
struct HistoryCard: View {
    private static let shape = RoundedRectangle(cornerRadius: TrailRadius.radiusLg)

    let activity: ActivitySummary
    let snapshotURL: URL?
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(TrailSpacing.space2)
            Spacer(minLength: 0)
            values
        }
        .frame(maxWidth: .infinity, minHeight: HistoryCardLayout.minHeight)
        .background { HistoryCardImage(snapshotURL: snapshotURL) }
        .clipShape(Self.shape)
        // Outside the clip, which would cut the shadow, and on a plain shape, which is cheaper to cast one from.
        .background { Self.shape.fill(TrailColor.surfaceContainerHighest).trailElevation(.elevation1) }
        .contentShape(Self.shape)
    }

    /// The type at the start and the date at the end of one row, or the date under the type when they do not fit.
    private var header: some View {
        let chip = ActivityTypeChip(activityType: activity.activityType, style: .card)
        let date = DateChip(
            text: ActivityDateFormat(locale: locale, calendar: calendar).cardText(activity.startedAtDate)
        )
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: TrailSpacing.space2) {
                chip
                Spacer(minLength: 0)
                date
            }
            VStack(alignment: .leading, spacing: TrailSpacing.space2) {
                chip
                date
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var values: some View {
        let format = MetricsFormat(locale: locale)
        return MetricGrid(grid: MetricGridLayout(maxColumns: 3, spacing: TrailSpacing.space2)) {
            HistoryMetricCell(
                label: Text("metric_distance", bundle: .module),
                value: format.distance(meters: activity.distanceMeters),
                systemImage: "point.topleft.down.curvedto.point.bottomright.up",
                size: .card
            )
            HistoryMetricCell(
                label: Text("metric_duration", bundle: .module),
                value: format.elapsedTime(milliseconds: activity.durationMillis),
                systemImage: "timer",
                size: .card
            )
            HistoryMetricCell(
                label: Text("metric_calories", bundle: .module),
                value: format.calories(kilocalories: activity.calories?.doubleValue),
                systemImage: "flame",
                size: .card
            )
        }
        .padding(.horizontal, TrailSpacing.space2)
        .padding(.top, HistoryCardLayout.overlayTopPadding)
        .padding(.bottom, HistoryCardLayout.overlayBottomPadding)
        .background {
            GeometryReader { proxy in
                overlayGradient(height: proxy.size.height)
            }
        }
    }

    private func overlayGradient(height: CGFloat) -> LinearGradient {
        let color = TrailColor.surfaceContainerHighest
        return LinearGradient(
            stops: [
                .init(color: color.opacity(0), location: 0),
                .init(
                    color: color.opacity(HistoryCardLayout.overlayFadeOpacity),
                    location: HistoryCardLayout.overlayFadeLocation(overlayHeight: height)
                ),
                .init(color: color, location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

/// The map image that fills the card, or a map icon when there is none or it cannot be read.
private struct HistoryCardImage: View {
    // design/history/index.html, `.nomap`.
    private static let noImageIconSize: CGFloat = 32
    private static let noImageIconTop: CGFloat = 34

    let snapshotURL: URL?

    var body: some View {
        if let snapshotURL {
            GeometryReader { proxy in
                let frame = HistoryCardLayout.imageFrame(cardSize: proxy.size)
                AsyncImage(url: snapshotURL) { phase in
                    switch phase {
                    case .success(let image):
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
                    case .failure:
                        noImage
                    default:
                        Color.clear
                    }
                }
                .frame(width: frame.width, height: frame.height)
                .offset(y: frame.minY)
            }
        } else {
            noImage
        }
    }

    private var noImage: some View {
        Image(systemName: "map")
            .font(.system(size: Self.noImageIconSize))
            .foregroundStyle(TrailColor.onSurfaceVariant)
            .padding(.top, Self.noImageIconTop)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .accessibilityHidden(true)
    }
}
