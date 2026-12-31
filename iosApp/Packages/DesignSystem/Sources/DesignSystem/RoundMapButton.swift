//
//  RoundMapButton.swift
//  DesignSystem
//

import SwiftUI

/// The round button over a map, on Route, History detail and Tracking.
public struct RoundMapButton: View {
    public enum Face {
        /// An SF Symbol.
        case symbol(String)
        case text(Text)
    }

    private let face: Face
    private let label: Text
    private let color: Color
    private let action: () -> Void

    /// `label` is what VoiceOver reads and a long press shows large. `color` is the face's.
    public init(face: Face, label: Text, color: Color = TrailColor.onSurface, action: @escaping () -> Void) {
        self.face = face
        self.label = label
        self.color = color
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            faceView
                .mapButtonFace(color: color)
                .background { Circle().fill(TrailColor.surface).trailElevation(.elevation1) }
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

extension View {
    /// The face of a button over a map: the button keeps its 44 pt at large text; a long press shows it large instead.
    func mapButtonFace(color: Color) -> some View {
        dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .foregroundStyle(color)
            .frame(width: TrailSpacing.touchIOS, height: TrailSpacing.touchIOS)
    }
}

#Preview {
    HStack {
        RoundMapButton(face: .symbol("chevron.left"), label: Text(verbatim: "Back")) {}
        RoundMapButton(face: .symbol("trash"), label: Text(verbatim: "Delete"), color: TrailColor.error) {}
        RoundMapButton(face: .text(Text(verbatim: "3D")), label: Text(verbatim: "3D")) {}
    }
}
