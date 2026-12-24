//
//  PanelBanners.swift
//  Route
//

import DesignSystem
import SwiftUI

/// The location permission is off (design/route/spec.md#route.error-offline, "Edge cases"): the error banner, then
/// Settings, which opens the app's page in the Settings app.
struct LocationPermissionOffBanner: View {
    let onSettingsClicked: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: TrailSpacing.space3) {
            PanelErrorBanner(text: Text("route_error_location_permission_off", bundle: .module))
            Button(action: onSettingsClicked) {
                Text("Settings", bundle: .module)
            }
            .buttonStyle(PanelButtonStyle(kind: .primary))
            .accessibilityIdentifier("route.settingsButton")
        }
    }
}

/// The panel's error banner: `error-container`, `radius-lg`. No line limit: the texts fit in two lines at the default
/// size (the spec's "two lines at most"), and with large text the whole text wraps, never cut short (D21).
struct PanelErrorBanner: View {
    let text: Text

    var body: some View {
        text
            .font(TrailFont.bodyMedium)
            .foregroundStyle(TrailColor.onErrorContainer)
            // The panel scrolls when it grows past half of the screen, so the banner takes the height its text needs.
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, TrailSpacing.space4)
            .padding(.vertical, TrailSpacing.space3)
            .background(TrailColor.errorContainer, in: RoundedRectangle(cornerRadius: TrailRadius.radiusLg))
    }
}

/// Why Start is disabled for a repeated route (design/repeat-route/spec.md, "Layout"). No line limit: with large text
/// the panel scrolls and the text is never cut off.
struct RepeatRouteNoticeView: View {
    let notice: RepeatRouteNotice

    var body: some View {
        switch notice {
        case .locating:
            Text("Finding your location…", bundle: .module)
                .font(TrailFont.bodyMedium)
                .foregroundStyle(TrailColor.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
        case .tooFar:
            Text("You're too far from this route. Move closer to start.", bundle: .module)
                .font(TrailFont.bodyMedium)
                .foregroundStyle(TrailColor.onWarningContainer)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, TrailSpacing.space4)
                .padding(.vertical, TrailSpacing.space3)
                .background(TrailColor.warningContainer, in: RoundedRectangle(cornerRadius: TrailRadius.radiusLg))
        }
    }
}
