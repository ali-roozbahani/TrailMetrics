//
//  HistoryMetricCell.swift
//  History
//

import DesignSystem
import SwiftUI

/// Mirrors `Tracking`'s private `TrackingMetricCell` layout (icon + label + value), shared
/// here between the History row and Details screen rather than duplicated between them.
struct HistoryMetricCell: View {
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
