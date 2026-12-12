//
//  RouteMapUnavailableView.swift
//  Route
//

import DesignSystem
import SwiftUI

/// Shown on the Route tab instead of the map when the build has no Google Maps key.
struct RouteMapUnavailableView: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "map")
                .font(.largeTitle)
                .foregroundStyle(TrailColor.onSurfaceVariant)
                .accessibilityHidden(true)
            Text("map_unavailable_message", bundle: .module)
                .foregroundStyle(TrailColor.onBackground)
                .multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(TrailColor.background)
    }
}

#Preview {
    RouteMapUnavailableView()
}
