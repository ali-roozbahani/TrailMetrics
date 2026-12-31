//
//  ZoomButtons.swift
//  DesignSystem
//

import SwiftUI

/// Zoom in and Zoom out, one group (design/tracking/spec.md, "Layout"), on every map that has zoom buttons: as wide as
/// one round button and as high as two.
public struct ZoomButtons: View {
    private let identifierPrefix: String
    private let onZoom: (_ levels: Float) -> Void

    /// `identifierPrefix` is the screen's name: a screen can lie over another that has these buttons too. `onZoom` gets
    /// the levels of a press, 1 or -1.
    public init(identifierPrefix: String, onZoom: @escaping (_ levels: Float) -> Void) {
        self.identifierPrefix = identifierPrefix
        self.onZoom = onZoom
    }

    public var body: some View {
        VStack(spacing: 0) {
            button("plus", label: Text("Zoom in", bundle: .module), levels: 1)
                .accessibilityIdentifier("\(identifierPrefix).zoomInButton")
            // The line is on the second button, so each has its whole height.
            button("minus", label: Text("Zoom out", bundle: .module), levels: -1)
                .accessibilityIdentifier("\(identifierPrefix).zoomOutButton")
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

extension View {
    /// `elevation-1` of design/tokens.json: SwiftUI's radius is about half a CSS blur, and a shadow has no spread.
    public func buttonElevation() -> some View {
        shadow(color: TrailColor.scrim.opacity(0.15), radius: 1.5, x: 0, y: 1)
            .shadow(color: TrailColor.scrim.opacity(0.3), radius: 1, x: 0, y: 1)
    }
}

#Preview {
    ZoomButtons(identifierPrefix: "preview") { _ in }
}
