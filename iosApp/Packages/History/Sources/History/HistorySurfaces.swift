//
//  HistorySurfaces.swift
//  History
//
//  The surfaces History and Detail share: the chips, the round button, the primary pill and the elevations.
//

import DesignSystem
import SharedKit
import SwiftUI

/// The activity type with its icon: on `surface` over the card's image, on `secondary-container` in Detail's panel.
struct ActivityTypeChip: View {
    enum Style {
        case card
        case panel
    }

    let activityType: ActivityType
    let style: Style

    var body: some View {
        HStack(spacing: TrailSpacing.space1) {
            Image(systemName: activityType.iconName)
                .foregroundStyle(style == .card ? TrailColor.primary : TrailColor.onSecondaryContainer)
                .accessibilityHidden(true)
            Text(activityType.displayName)
                .foregroundStyle(style == .card ? TrailColor.onSurface : TrailColor.onSecondaryContainer)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(style == .card ? TrailFont.labelLarge : TrailFont.labelMedium)
        .padding(.leading, TrailSpacing.space2)
        .padding(.trailing, TrailSpacing.space3)
        .padding(.vertical, TrailSpacing.space1)
        .background(style == .card ? TrailColor.surface : TrailColor.secondaryContainer, in: ChipShape.shape)
    }
}

/// The card's date and time, on `surface`.
struct DateChip: View {
    let text: String

    var body: some View {
        Text(text)
            .font(TrailFont.labelLarge)
            .foregroundStyle(TrailColor.onSurface)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, TrailSpacing.space3)
            .padding(.vertical, TrailSpacing.space1)
            .background(TrailColor.surface, in: ChipShape.shape)
    }
}

private enum ChipShape {
    // Not a capsule: on one line it looks the same, and with large text on several lines a capsule's corners would cut
    // into the text.
    static let shape = RoundedRectangle(cornerRadius: TrailRadius.radiusLg)
}

/// Back and Delete over Detail's map.
struct RoundMapButton: View {
    private static let iconSize: CGFloat = 20

    let label: Text
    let systemImage: String
    let iconColor: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                // Fixed, as the system's bar buttons: with large text a long press shows it large instead.
                .font(.system(size: Self.iconSize, weight: .medium))
                .foregroundStyle(iconColor)
                .frame(width: TrailSpacing.touchIOS, height: TrailSpacing.touchIOS)
                .background { Circle().fill(TrailColor.surface).elevation1() }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityShowsLargeContentViewer {
            Label { label } icon: { Image(systemName: systemImage) }
        }
    }
}

/// The `primary` pill: "Go to Route", as wide as its text, and "Repeat route", as wide as the panel.
struct PrimaryPillButtonStyle: ButtonStyle {
    enum Width {
        case text
        case full
    }

    let width: Width

    func makeBody(configuration: Configuration) -> some View {
        PrimaryPillLabel(configuration: configuration, width: width)
    }
}

private struct PrimaryPillLabel: View {
    private static let fullWidthMinHeight: CGFloat = 50
    // The disabled look of design/history/index.html: `on-surface` at 12 % behind, at 38 % for the text.
    private static let disabledContainerOpacity = 0.12
    private static let disabledContentOpacity = 0.38
    private static let pressedOpacity = 0.8

    @Environment(\.isEnabled) private var isEnabled

    let configuration: ButtonStyle.Configuration
    let width: PrimaryPillButtonStyle.Width

    var body: some View {
        configuration.label
            .font(width == .full ? TrailFont.titleMedium : TrailFont.labelLarge)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(
                isEnabled ? TrailColor.onPrimary : TrailColor.onSurface.opacity(Self.disabledContentOpacity)
            )
            .padding(.horizontal, TrailSpacing.space5)
            .padding(.vertical, TrailSpacing.space2)
            .frame(
                maxWidth: width == .full ? .infinity : nil,
                minHeight: width == .full ? Self.fullWidthMinHeight : TrailSpacing.touchIOS
            )
            .background(
                isEnabled ? TrailColor.primary : TrailColor.onSurface.opacity(Self.disabledContainerOpacity),
                in: Capsule()
            )
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? Self.pressedOpacity : 1)
    }
}

// The elevations of design/tokens.json. SwiftUI's radius is about half a CSS blur, and a shadow has no spread.
extension View {
    /// "0 1px 3px 1px" at 15 %, "0 1px 2px 0" at 30 %.
    func elevation1() -> some View {
        shadow(color: TrailColor.scrim.opacity(0.15), radius: 2, x: 0, y: 1)
            .shadow(color: TrailColor.scrim.opacity(0.3), radius: 1, x: 0, y: 1)
    }

    /// "0 2px 6px 2px" at 15 %, "0 1px 2px 0" at 30 %.
    func elevation2() -> some View {
        shadow(color: TrailColor.scrim.opacity(0.15), radius: 3, x: 0, y: 2)
            .shadow(color: TrailColor.scrim.opacity(0.3), radius: 1, x: 0, y: 1)
    }
}
