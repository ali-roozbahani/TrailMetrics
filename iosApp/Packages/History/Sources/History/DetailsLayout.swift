//
//  DetailsLayout.swift
//  History
//
//  Where Detail's map ends and its panel starts (design/history/spec.md, "Detail panel" and "Large text").
//

import CoreGraphics
import DesignSystem

/// How much of the map's edges the round buttons (top) and the panel (bottom) cover: the map's padding, inside which the
/// camera fits the route and the SDK draws its logo.
struct DetailsMapInsets: Equatable {
    /// Between the SDK's logo and the panel, as on the Route screen: the logo's touch area is lower than its picture.
    private static let gapAbovePanel = TrailSpacing.space2

    let top: CGFloat
    let bottom: CGFloat

    init(top: CGFloat, bottom: CGFloat) {
        self.top = top
        self.bottom = bottom
    }

    /// The three edges are in one coordinate space. Nil until each of them is measured.
    init?(mapFrame: CGRect, topBarMaxY: CGFloat?, panelMinY: CGFloat?) {
        guard mapFrame.height > 0, let topBarMaxY, let panelMinY else { return nil }
        self.init(
            top: max(0, topBarMaxY - mapFrame.minY),
            bottom: max(0, mapFrame.maxY - panelMinY + Self.gapAbovePanel)
        )
    }
}

enum DetailsPanelLayout {
    /// The panel's largest height: half of the screen, above which it scrolls. No limit while the screen is not
    /// measured yet (zero).
    static func maxHeight(screenHeight: CGFloat) -> CGFloat {
        screenHeight > 0 ? screenHeight / 2 : .infinity
    }

    /// Below the panel, on top of the safe area: nothing over a home indicator, the side margin without one.
    static func bottomPadding(safeAreaBottom: CGFloat) -> CGFloat {
        max(0, TrailSpacing.space3 - safeAreaBottom)
    }
}
