//
//  AppearanceSelector.swift
//  Route
//

import DesignSystem
import SharedKit
import SwiftUI

/// The theme choice of the profile sheet (design/route/spec.md#route.profile-settings), hand-drawn because a segmented
/// `Picker` takes no token colors.
struct AppearanceSelector: View {
    let selected: ThemeMode
    let onSelected: (ThemeMode) -> Void

    var body: some View {
        HStack(spacing: TrailSpacing.space1) {
            ForEach(ThemeMode.allCases, id: \.self) { mode in
                segment(for: mode)
            }
        }
        .padding(.horizontal, TrailSpacing.space1)
        .background(TrailColor.surfaceVariant, in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Appearance", bundle: .module))
    }

    private func segment(for mode: ThemeMode) -> some View {
        let isSelected = mode == selected
        return Button {
            onSelected(mode)
        } label: {
            mode.label
                .font(TrailFont.labelMedium)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .foregroundStyle(isSelected ? TrailColor.onPrimary : TrailColor.onSurface)
                .frame(maxWidth: .infinity, minHeight: TrailSpacing.touchIOS - 2 * TrailSpacing.space1)
                .background(isSelected ? TrailColor.primary : Color.clear, in: Capsule())
                // Inside the button, so the track's own padding above and below the segment takes touches too (44 pt).
                .padding(.vertical, TrailSpacing.space1)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private extension ThemeMode {
    var label: Text {
        switch self {
        case .system: return Text("System", bundle: .module)
        case .light: return Text("Light", bundle: .module)
        case .dark: return Text("Dark", bundle: .module)
        }
    }
}

#Preview {
    @Previewable @State var selected = ThemeMode.system
    AppearanceSelector(selected: selected, onSelected: { selected = $0 })
        .padding()
}
