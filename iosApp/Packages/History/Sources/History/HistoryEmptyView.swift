//
//  HistoryEmptyView.swift
//  History
//

import DesignSystem
import SwiftUI

/// History without an activity (design/history/spec.md#history.empty).
struct HistoryEmptyView: View {
    // design/history/index.html, `.empty`.
    private static let ringSize: CGFloat = 96
    private static let iconSize: CGFloat = 44
    private static let topPadding = 2 * TrailSpacing.space7

    let onGoToRoute: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: TrailSpacing.space3) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: Self.iconSize))
                    .foregroundStyle(TrailColor.onPrimaryContainer)
                    .frame(width: Self.ringSize, height: Self.ringSize)
                    .background(TrailColor.primaryContainer, in: Circle())
                    .accessibilityHidden(true)
                Text("No activities yet", bundle: .module)
                    .font(TrailFont.titleLarge)
                    .foregroundStyle(TrailColor.onSurface)
                    .padding(.top, TrailSpacing.space2)
                Text("Your runs, rides and walks appear here after you finish them.", bundle: .module)
                    .font(TrailFont.bodyMedium)
                    .foregroundStyle(TrailColor.onSurfaceVariant)
                Button(action: onGoToRoute) {
                    Text("Go to Route", bundle: .module)
                }
                .buttonStyle(PrimaryPillButtonStyle(width: .text))
                .padding(.top, TrailSpacing.space3)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, TrailSpacing.space6)
            .padding(.top, Self.topPadding)
            .padding(.bottom, TrailSpacing.space4)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

#Preview {
    HistoryEmptyView {}
}
