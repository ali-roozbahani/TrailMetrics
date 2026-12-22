//
//  StreakPill.swift
//  Route
//

import DesignSystem
import SharedKit
import SwiftUI

/// The streak beside the profile button (design/route/spec.md, "Layout (both platforms)"): the count of active days
/// and, on the last two days, the warning under it. One VoiceOver element, nothing to tap.
struct StreakPill: View {
    @ScaledMetric(relativeTo: .subheadline) private var flameSize: CGFloat = 22

    let streak: Streak

    var body: some View {
        HStack(spacing: TrailSpacing.space2) {
            Text(verbatim: "🔥")
                .font(.system(size: flameSize))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(streak.activeDaysText)
                    .font(TrailFont.titleSmall)
                    .foregroundStyle(TrailColor.onSurface)
                if let warningText = streak.warningText {
                    Text(warningText)
                        .font(TrailFont.labelMedium)
                        .foregroundStyle(TrailColor.onWarningContainer)
                        .padding(.horizontal, TrailSpacing.space2)
                        // Fully round on one line; a full radius would cut into the text once it wraps.
                        .background(
                            TrailColor.warningContainer, in: RoundedRectangle(cornerRadius: TrailRadius.radiusLg)
                        )
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, TrailSpacing.space4)
        .padding(.vertical, TrailSpacing.space1)
        .frame(minHeight: TrailSpacing.touchIOS)
        .background {
            // As the warning's background: fully round at the default height, not a tall capsule at large text.
            RoundedRectangle(cornerRadius: TrailRadius.radiusXl)
                .fill(TrailColor.surface)
                .pillElevation()
        }
        .accessibilityShowsLargeContentViewer {
            Text([streak.activeDaysText, streak.warningText].compactMap(\.self).joined(separator: "\n"))
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("route.streakPill")
    }
}

private extension View {
    /// `elevation-1` of design/tokens.json ("0 1px 3px 1px" at 15 %, "0 1px 2px 0" at 30 %), converted as
    /// `panelElevation` is.
    func pillElevation() -> some View {
        shadow(color: TrailColor.scrim.opacity(0.15), radius: 1.5, x: 0, y: 1)
            .shadow(color: TrailColor.scrim.opacity(0.3), radius: 1, x: 0, y: 1)
    }
}

#Preview {
    VStack(alignment: .leading) {
        StreakPill(streak: Streak(activeDays: 1, deadline: .notNear))
        StreakPill(streak: Streak(activeDays: 5, deadline: .endsTomorrow))
        StreakPill(streak: Streak(activeDays: 5, deadline: .endsToday))
    }
    .padding()
}
