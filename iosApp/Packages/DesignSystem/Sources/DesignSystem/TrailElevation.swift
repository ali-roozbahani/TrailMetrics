//
//  TrailElevation.swift
//  DesignSystem
//

import SwiftUI

/// The shadow tokens of design/tokens.json that a screen uses.
public enum TrailElevation {
    case elevation1
    case elevation2

    /// One shadow of a token, in CSS's measures. SwiftUI has no spread, so a token's spread is left out.
    struct Layer: Equatable {
        let offsetY: CGFloat
        let blur: CGFloat
        let opacity: Double
    }

    var ambient: Layer {
        switch self {
        case .elevation1: return Layer(offsetY: 1, blur: 3, opacity: 0.15)
        case .elevation2: return Layer(offsetY: 2, blur: 6, opacity: 0.15)
        }
    }

    var key: Layer { Layer(offsetY: 1, blur: 2, opacity: 0.3) }
}

extension View {
    public func trailElevation(_ elevation: TrailElevation) -> some View {
        shadow(elevation.ambient).shadow(elevation.key)
    }

    private func shadow(_ layer: TrailElevation.Layer) -> some View {
        // SwiftUI's radius is about half a CSS blur.
        shadow(color: TrailColor.scrim.opacity(layer.opacity), radius: layer.blur / 2, x: 0, y: layer.offsetY)
    }
}
