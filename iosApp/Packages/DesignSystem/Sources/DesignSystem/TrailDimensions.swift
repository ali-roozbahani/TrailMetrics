//
//  TrailDimensions.swift
//  DesignSystem
//
//  The spacing and radius tokens of design/tokens.json, in points.
//

import CoreGraphics

// `touch-android` is left out on purpose: it is Android's minimum touch target, and iOS has `touchIOS`.
public enum TrailSpacing {
    public static let space1: CGFloat = 4
    public static let space2: CGFloat = 8
    public static let space3: CGFloat = 12
    public static let space4: CGFloat = 16
    public static let space5: CGFloat = 24
    public static let space6: CGFloat = 32
    public static let space7: CGFloat = 48
    public static let touchIOS: CGFloat = 44
}

public enum TrailRadius {
    public static let radiusXs: CGFloat = 4
    public static let radiusSm: CGFloat = 8
    public static let radiusMd: CGFloat = 12
    public static let radiusLg: CGFloat = 16
    public static let radiusXl: CGFloat = 28
    public static let radiusFull: CGFloat = 9_999
}
