//
//  LocationDisclosureSheet.swift
//  Route
//

import DesignSystem
import SwiftUI

/// What the app does with location and which route points leave the device, with the explicit choice: shown once,
/// before the first location request and the first route request, and again from the Route screen after "Not now".
struct LocationDisclosureSheet: View {
    let onContinue: () -> Void
    let onNotNow: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("location_disclosure_title", bundle: .module)
                .font(.title2.bold())
                .foregroundStyle(TrailColor.onSurface)
                .accessibilityAddTraits(.isHeader)

            ScrollView {
                Text("location_disclosure_text", bundle: .module)
                    .font(.body)
                    .foregroundStyle(TrailColor.onSurface)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Button(action: onContinue) {
                Text("location_disclosure_continue", bundle: .module)
                    .foregroundStyle(TrailColor.onPrimary)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(TrailColor.primary)

            Button(action: onNotNow) {
                Text("location_disclosure_not_now", bundle: .module)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .tint(TrailColor.primary)
        }
        .padding()
        .presentationDetents([.large])
        .presentationBackground(TrailColor.surface)
        .interactiveDismissDisabled()
    }
}
