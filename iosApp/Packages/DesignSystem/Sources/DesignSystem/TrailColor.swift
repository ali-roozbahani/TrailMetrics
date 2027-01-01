//
//  TrailColor.swift
//  DesignSystem
//
//  The color tokens of design/tokens.json, each a color set of Colors.xcassets with a light and a dark variant.
//

import SwiftUI
import UIKit

/// The raw value is the token's name in design/tokens.json and the name of its color set.
public enum TrailColorRole: String, CaseIterable {
    case primary
    case onPrimary = "on-primary"
    case primaryContainer = "primary-container"
    case onPrimaryContainer = "on-primary-container"
    case secondary
    case onSecondary = "on-secondary"
    case secondaryContainer = "secondary-container"
    case onSecondaryContainer = "on-secondary-container"
    case tertiary
    case onTertiary = "on-tertiary"
    case tertiaryContainer = "tertiary-container"
    case onTertiaryContainer = "on-tertiary-container"
    case error
    case onError = "on-error"
    case errorContainer = "error-container"
    case onErrorContainer = "on-error-container"
    case background
    case onBackground = "on-background"
    case surface
    case onSurface = "on-surface"
    case surfaceVariant = "surface-variant"
    case onSurfaceVariant = "on-surface-variant"
    case outline
    case outlineVariant = "outline-variant"
    case inverseSurface = "inverse-surface"
    case inverseOnSurface = "inverse-on-surface"
    case inversePrimary = "inverse-primary"
    case surfaceContainerLowest = "surface-container-lowest"
    case surfaceContainerLow = "surface-container-low"
    case surfaceContainer = "surface-container"
    case surfaceContainerHigh = "surface-container-high"
    case surfaceContainerHighest = "surface-container-highest"
    case warning
    case onWarning = "on-warning"
    case warningContainer = "warning-container"
    case onWarningContainer = "on-warning-container"
    case warningText = "warning-text"
    case waypoint
    case location
    case scrim

    public var color: Color {
        Color(resource)
    }

    /// Dynamic: resolves by the trait collection it is drawn or resolved with, not by the one it was read in.
    /// Traps when the role has no color set (`color` then draws clear); TrailColorTests looks up every role.
    public var uiColor: UIColor {
        UIColor(resource: resource)
    }

    private var resource: ColorResource {
        ColorResource(name: rawValue, bundle: .module)
    }
}

// A type of its own, not an extension of `Color`: a `Color.primary` of ours would collide with SwiftUI's.
public enum TrailColor {
    public static let primary = TrailColorRole.primary.color
    public static let onPrimary = TrailColorRole.onPrimary.color
    public static let primaryContainer = TrailColorRole.primaryContainer.color
    public static let onPrimaryContainer = TrailColorRole.onPrimaryContainer.color
    public static let secondary = TrailColorRole.secondary.color
    public static let onSecondary = TrailColorRole.onSecondary.color
    public static let secondaryContainer = TrailColorRole.secondaryContainer.color
    public static let onSecondaryContainer = TrailColorRole.onSecondaryContainer.color
    public static let tertiary = TrailColorRole.tertiary.color
    public static let onTertiary = TrailColorRole.onTertiary.color
    public static let tertiaryContainer = TrailColorRole.tertiaryContainer.color
    public static let onTertiaryContainer = TrailColorRole.onTertiaryContainer.color
    public static let error = TrailColorRole.error.color
    public static let onError = TrailColorRole.onError.color
    public static let errorContainer = TrailColorRole.errorContainer.color
    public static let onErrorContainer = TrailColorRole.onErrorContainer.color
    public static let background = TrailColorRole.background.color
    public static let onBackground = TrailColorRole.onBackground.color
    public static let surface = TrailColorRole.surface.color
    public static let onSurface = TrailColorRole.onSurface.color
    public static let surfaceVariant = TrailColorRole.surfaceVariant.color
    public static let onSurfaceVariant = TrailColorRole.onSurfaceVariant.color
    public static let outline = TrailColorRole.outline.color
    public static let outlineVariant = TrailColorRole.outlineVariant.color
    public static let inverseSurface = TrailColorRole.inverseSurface.color
    public static let inverseOnSurface = TrailColorRole.inverseOnSurface.color
    public static let inversePrimary = TrailColorRole.inversePrimary.color
    public static let surfaceContainerLowest = TrailColorRole.surfaceContainerLowest.color
    public static let surfaceContainerLow = TrailColorRole.surfaceContainerLow.color
    public static let surfaceContainer = TrailColorRole.surfaceContainer.color
    public static let surfaceContainerHigh = TrailColorRole.surfaceContainerHigh.color
    public static let surfaceContainerHighest = TrailColorRole.surfaceContainerHighest.color
    public static let warning = TrailColorRole.warning.color
    public static let onWarning = TrailColorRole.onWarning.color
    public static let warningContainer = TrailColorRole.warningContainer.color
    public static let onWarningContainer = TrailColorRole.onWarningContainer.color
    public static let warningText = TrailColorRole.warningText.color
    public static let waypoint = TrailColorRole.waypoint.color
    public static let location = TrailColorRole.location.color
    public static let scrim = TrailColorRole.scrim.color

    /// White in both themes, for the outline of the map pins and of the location's arrow. No token has this value in
    /// both themes (`on-primary` is dark green in the dark one), so it is not a `TrailColorRole`.
    public static let mapOutlineWhite = Color.white
}
