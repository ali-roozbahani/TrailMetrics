//
//  TrailFont.swift
//  DesignSystem
//
//  The type scale of design/tokens.json as system text styles (owner decision of 2026-12-12).
//

import SwiftUI

// System text styles, not the tokens' sizes, so that Dynamic Type keeps working: the sizes are Apple's, and the three
// display styles and `headlineLarge` share one.
public enum TrailFont {
    public static let displayLarge = Font.largeTitle
    public static let displayMedium = Font.largeTitle
    public static let displaySmall = Font.largeTitle
    public static let headlineLarge = Font.largeTitle
    public static let headlineMedium = Font.title
    public static let headlineSmall = Font.title2
    public static let titleLarge = Font.title2
    public static let titleMedium = Font.headline
    public static let titleSmall = Font.subheadline.weight(.medium)
    public static let bodyLarge = Font.body
    public static let bodyMedium = Font.subheadline
    public static let bodySmall = Font.caption
    public static let labelLarge = Font.subheadline.weight(.medium)
    public static let labelMedium = Font.caption.weight(.medium)
    public static let labelSmall = Font.caption2.weight(.medium)
}
