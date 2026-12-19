//
//  RoutePanelLayout.swift
//  Route
//
//  The Route panel's sizes at every text size (design/route/spec.md, "Edge cases", large text: no label is cut off or
//  split inside a word, Reset and the primary button stack when they do not fit side by side, the panel is capped at
//  half of the screen and scrolls; epic route-redesign D22). The same
//  rules as Android's `RouteButtonRow` and `RouteBottomStack` (feature-route). The views that use them are
//  `PanelButtonRow` and `RoutePanel` (StartTrackingPanel.swift).
//

import CoreGraphics
import DesignSystem

enum RoutePanelLayout {
    /// Between Reset and the main action, side by side or stacked (design/route/index.html, `.row`).
    static let buttonSpacing = TrailSpacing.space2

    /// The panel's largest height: half of the screen, above which it scrolls. No limit while the screen is not
    /// measured yet (zero).
    static func maxHeight(screenHeight: CGFloat) -> CGFloat {
        screenHeight > 0 ? screenHeight / 2 : .infinity
    }

    /// Reset and the main action side by side: the first column has weight 1, every other one weight 2.
    static func buttonColumnWidths(total: CGFloat, count: Int) -> [CGFloat] {
        guard count > 0 else { return [] }
        let available = max(0, total - buttonSpacing * CGFloat(count - 1))
        let unit = available / CGFloat(2 * count - 1)
        return (0..<count).map { $0 == 0 ? unit : 2 * unit }
    }

    /// The buttons' frames in a row `width` wide. Side by side (`buttonColumnWidths`, each as tall as the tallest)
    /// while every button's one-line width (`idealWidths`) fits its column; else stacked at the full width, in their
    /// order (Reset first), so that a label wraps between words and never inside one. `height` gives a button's
    /// height at a width.
    static func buttonFrames(
        width: CGFloat, idealWidths: [CGFloat], height: (_ index: Int, _ width: CGFloat) -> CGFloat
    ) -> [CGRect] {
        let columns = buttonColumnWidths(total: width, count: idealWidths.count)
        let isSideBySide = zip(idealWidths, columns).allSatisfy { ideal, column in ideal <= column }
        if isSideBySide {
            let rowHeight = columns.indices.map { height($0, columns[$0]) }.max() ?? 0
            var originX: CGFloat = 0
            return columns.map { column in
                defer { originX += column + buttonSpacing }
                return CGRect(x: originX, y: 0, width: column, height: rowHeight)
            }
        }
        var originY: CGFloat = 0
        return idealWidths.indices.map { index in
            let buttonHeight = height(index, width)
            defer { originY += buttonHeight + buttonSpacing }
            return CGRect(x: 0, y: originY, width: width, height: buttonHeight)
        }
    }
}
