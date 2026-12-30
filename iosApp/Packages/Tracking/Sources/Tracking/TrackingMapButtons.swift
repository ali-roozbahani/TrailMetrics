//
//  TrackingMapButtons.swift
//  Tracking
//
//  The buttons over the map (design/tracking/spec.md, "Layout").
//

import DesignSystem
import SwiftUI

/// A round button over the map: Back, and the 2D/3D button.
struct RoundMapButton: View {
    enum Face {
        case symbol(String)
        case text(Text)
    }

    let face: Face
    let label: Text
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            faceView
                // The button keeps its 44 pt; a long press shows it large instead.
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .foregroundStyle(TrailColor.onSurface)
                .frame(width: TrailSpacing.touchIOS, height: TrailSpacing.touchIOS)
                .background { Circle().fill(TrailColor.surface).buttonElevation() }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityShowsLargeContentViewer {
            switch face {
            case .symbol(let name): Label { label } icon: { Image(systemName: name) }
            case .text: label
            }
        }
    }

    @ViewBuilder private var faceView: some View {
        switch face {
        case .symbol(let name): Image(systemName: name).font(TrailFont.titleMedium)
        case .text(let text): text.font(TrailFont.labelLarge.weight(.bold))
        }
    }
}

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
                .background { Capsule().fill(TrailColor.surface).cardElevation() }
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }
}

/// Zoom in and Zoom out, one group: as wide as one round button and as high as two.
struct ZoomButtons: View {
    let onZoom: (_ levels: Float) -> Void

    var body: some View {
        VStack(spacing: 0) {
            // The Route screen below this one has buttons of the same names.
            button("plus", label: Text("Zoom in", bundle: .module), levels: 1)
                .accessibilityIdentifier("tracking.zoomInButton")
            // The line is on the second button, so each has its whole height.
            button("minus", label: Text("Zoom out", bundle: .module), levels: -1)
                .accessibilityIdentifier("tracking.zoomOutButton")
                .overlay(alignment: .top) { TrailColor.outline.frame(height: 1) }
        }
        .background {
            RoundedRectangle(cornerRadius: TrailSpacing.touchIOS / 2).fill(TrailColor.surface).buttonElevation()
        }
    }

    private func button(_ symbol: String, label: Text, levels: Float) -> some View {
        Button { onZoom(levels) } label: {
            Image(systemName: symbol)
                .font(TrailFont.titleMedium)
                // The button keeps its 44 pt; a long press shows it large instead.
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .foregroundStyle(TrailColor.onSurface)
                .frame(width: TrailSpacing.touchIOS, height: TrailSpacing.touchIOS)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityShowsLargeContentViewer { Label { label } icon: { Image(systemName: symbol) } }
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
        if let onZoom { ZoomButtons(onZoom: onZoom).disabled(!isZoomEnabled) }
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
