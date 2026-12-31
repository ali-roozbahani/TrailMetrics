//
//  TrackingMapButtons.swift
//  Tracking
//
//  The buttons over the map (design/tracking/spec.md, "Layout").
//

import DesignSystem
import SwiftUI

/// "Re-center" (tracking.map-moved), at the right end of the space above the controls.
struct RecenterButton: View {
    /// The map's Google logo is at the left end of the same line; large text gets smaller instead of covering it.
    private static let logoWidth: CGFloat = 108
    private static let smallestScale = 0.5

    let action: () -> Void
    @ScaledMetric(relativeTo: .subheadline) private var scaledIconSize: CGFloat = 20

    var body: some View {
        let iconSize = TrackingLayout.recenterIconSize(scaled: scaledIconSize)
        HStack(spacing: 0) {
            Spacer(minLength: Self.logoWidth)
            Button(action: action) {
                HStack(spacing: TrailSpacing.space2) {
                    Image(systemName: "scope")
                        .resizable()
                        .scaledToFit()
                        .frame(width: iconSize, height: iconSize)
                        .accessibilityHidden(true)
                    Text("Re-center", bundle: .module)
                        .font(TrailFont.labelLarge)
                        .lineLimit(1)
                        .minimumScaleFactor(Self.smallestScale)
                }
                .foregroundStyle(TrailColor.primary)
                .padding(.horizontal, TrailSpacing.space4)
                .frame(minHeight: TrackingLayout.recenterHeight)
                .background { Capsule().fill(TrailColor.surface).trailElevation(.elevation2) }
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }
}

/// Which buttons stand above the controls or the finish card, and what they do.
struct MapButtons {
    /// Nil while the map follows.
    let onRecenter: (() -> Void)?
    /// Nil in tracking.not-started.
    let onZoom: ((_ levels: Float) -> Void)?
    let isZoomEnabled: Bool

    @ViewBuilder fileprivate var zoom: some View {
        if let onZoom { ZoomButtons(identifierPrefix: "tracking", onZoom: onZoom).disabled(!isZoomEnabled) }
    }
}

extension View {
    /// Puts `buttons` over the map at the top edge of this view, `inset` from its right end, or the zoom buttons at its
    /// right side (`isZoomBeside`). Overlays: this view's size, and so the map's padding, stays as it is when one
    /// appears.
    func mapButtons(_ buttons: MapButtons, inset: CGFloat, isZoomBeside: Bool) -> some View {
        overlay(alignment: .top) {
            HStack(alignment: .bottom, spacing: TrackingLayout.spacing) {
                if let onRecenter = buttons.onRecenter {
                    RecenterButton(action: onRecenter)
                } else {
                    Spacer(minLength: 0)
                }
                if !isZoomBeside { buttons.zoom }
            }
            .padding(.trailing, inset)
            .padding(.bottom, TrackingLayout.spacing)
            .frame(height: 0, alignment: .bottom)
        }
        .overlay(alignment: .bottomTrailing) {
            if isZoomBeside { buttons.zoom.offset(x: TrailSpacing.touchIOS + TrackingLayout.spacing) }
        }
    }
}
