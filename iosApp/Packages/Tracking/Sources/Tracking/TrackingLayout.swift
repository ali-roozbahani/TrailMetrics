//
//  TrackingLayout.swift
//  Tracking
//
//  The sizes of the metrics card and of the button rows at every text size (design/tracking/spec.md, "Layout" and
//  "Edge cases", large text: the card breaks into two rows of two, buttons stack when they do not fit side by side).
//

import DesignSystem
import SwiftUI

enum TrackingLayout {
    /// Between two buttons, side by side or stacked, and between the two rows of the card.
    static let spacing = TrailSpacing.space2
    private static let columnsAtLargeText = 2
    static let recenterHeight: CGFloat = 48
    static let zoomButtonsHeight = 2 * TrailSpacing.touchIOS

    /// The icon grows with the text, but the pill keeps its height: it stays clear of the pill's edges.
    static func recenterIconSize(scaled: CGFloat) -> CGFloat {
        min(scaled, recenterHeight - 2 * TrailSpacing.space2)
    }

    /// The cells of the metrics card, `width` wide in total. One row while their one-line widths (`idealWidths`) fit
    /// together, else rows of two equal columns.
    static func metricFrames(
        width: CGFloat, idealWidths: [CGFloat], height: (_ index: Int, _ width: CGFloat) -> CGFloat
    ) -> [CGRect] {
        guard idealWidths.reduce(0, +) > width else {
            return row(of: columnWidths(total: width, idealWidths: idealWidths), originY: 0, spacing: 0, height: height)
        }
        let column = width / CGFloat(columnsAtLargeText)
        var frames: [CGRect] = []
        while frames.count < idealWidths.count {
            let first = frames.count
            let originY = frames.last.map { $0.maxY + spacing } ?? 0
            let count = min(columnsAtLargeText, idealWidths.count - first)
            frames += row(of: Array(repeating: column, count: count), originY: originY, spacing: 0) { index, width in
                height(first + index, width)
            }
        }
        return frames
    }

    /// Buttons of equal width side by side while each one's one-line width fits its column, else stacked at the full
    /// width in their order, so that a label wraps between words and never inside one.
    static func buttonFrames(
        width: CGFloat, idealWidths: [CGFloat], height: (_ index: Int, _ width: CGFloat) -> CGFloat
    ) -> [CGRect] {
        guard !idealWidths.isEmpty else { return [] }
        let count = CGFloat(idealWidths.count)
        let column = max(0, (width - spacing * (count - 1)) / count)
        if idealWidths.allSatisfy({ $0 <= column }) {
            let columns = Array(repeating: column, count: idealWidths.count)
            return row(of: columns, originY: 0, spacing: spacing, height: height)
        }
        var originY: CGFloat = 0
        return idealWidths.indices.map { index in
            let buttonHeight = height(index, width)
            defer { originY += buttonHeight + spacing }
            return CGRect(x: 0, y: originY, width: width, height: buttonHeight)
        }
    }

    /// Equal columns; one that needs more than its share gets what it needs, and the others share the rest.
    static func columnWidths(total: CGFloat, idealWidths: [CGFloat]) -> [CGFloat] {
        var wide: Set<Int> = []
        while wide.count < idealWidths.count {
            let rest = total - wide.reduce(0) { $0 + idealWidths[$1] }
            let share = rest / CGFloat(idealWidths.count - wide.count)
            let wider = idealWidths.indices.filter { !wide.contains($0) && idealWidths[$0] > share }
            if wider.isEmpty {
                return idealWidths.indices.map { wide.contains($0) ? idealWidths[$0] : share }
            }
            wide.formUnion(wider)
        }
        return idealWidths
    }

    /// One row, as tall as its tallest element.
    private static func row(
        of widths: [CGFloat], originY: CGFloat, spacing: CGFloat, height: (_ index: Int, _ width: CGFloat) -> CGFloat
    ) -> [CGRect] {
        let rowHeight = widths.indices.map { height($0, widths[$0]) }.max() ?? 0
        var originX: CGFloat = 0
        return widths.map { width in
            defer { originX += width + spacing }
            return CGRect(x: originX, y: originY, width: width, height: rowHeight)
        }
    }
}

/// The numbers of the landscape layout (design/tracking/spec.md, "Layout", Landscape and Margins). The margins are
/// measured from the screen's edges, not from the safe areas at its sides.
enum TrackingLandscape {
    static let edgeMargin = TrailSpacing.space4
    static let topMargin = TrailSpacing.space3
    /// Of the metrics card, an error message, the finish card and the stop sheet.
    static let maxCardWidth: CGFloat = 420
    static let maxControlsWidth: CGFloat = 320

    /// Half the length of a Dynamic Island and of the longest notch, with a little air. A notch's safe area is at most
    /// 50 deep, the Dynamic Island's 59 or more.
    private static let islandReach: CGFloat = 67
    private static let notchReach: CGFloat = 120
    private static let deepestNotch: CGFloat = 55

    /// The margin at the left or the right of something between `top` and `bottom`: 16, unless it would reach under the
    /// cutout, which is in the middle of one of the sides. The safe area is the same on both, so nothing moves from a
    /// turn to the other landscape.
    static func sideMargin(from top: CGFloat, to bottom: CGFloat, screenHeight: CGFloat, safeArea: CGFloat) -> CGFloat {
        let reach = safeArea > deepestNotch ? islandReach : notchReach
        let isBesideCutout = top < screenHeight / 2 + reach && bottom > screenHeight / 2 - reach
        return isBesideCutout ? max(edgeMargin, safeArea) : edgeMargin
    }

    /// How much further than 16 from the right edge the controls are, which are at the bottom, and the zoom buttons
    /// above them (Re-center is left of those), counted from the controls' own end.
    static func controlsInsets(
        controlsHeight: CGFloat, screenHeight: CGFloat, safeArea: CGFloat
    ) -> (controls: CGFloat, buttons: CGFloat) {
        let controlsMinY = screenHeight - edgeMargin - controlsHeight
        let buttonsMaxY = controlsMinY - TrackingLayout.spacing
        let controls = sideMargin(from: controlsMinY, to: controlsMinY + controlsHeight, screenHeight: screenHeight,
                                  safeArea: safeArea)
        let buttons = sideMargin(from: buttonsMaxY - TrackingLayout.zoomButtonsHeight, to: buttonsMaxY,
                                 screenHeight: screenHeight, safeArea: safeArea)
        return (controls - edgeMargin, max(0, buttons - controls))
    }

    /// Whether the zoom buttons fit between the metrics card, which ends at `topMaxY`, and the finish card, whose top
    /// is `cardMinY`. In large text they do not, and stand beside the finish card.
    static func hasRoomForZoom(above cardMinY: CGFloat, topMaxY: CGFloat) -> Bool {
        cardMinY - topMaxY >= TrackingLayout.zoomButtonsHeight + 2 * TrackingLayout.spacing
    }
}

/// Places the card's cells or a row's buttons in the frames of `TrackingLayout`.
struct TrackingRow: Layout {
    enum Kind { case metrics, buttons }

    let kind: Kind

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? naturalWidth(of: subviews)
        return CGSize(width: width, height: frames(width: width, subviews: subviews).map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, frames(width: bounds.width, subviews: subviews)) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    private func frames(width: CGFloat, subviews: Subviews) -> [CGRect] {
        let idealWidths = subviews.map { $0.sizeThatFits(.unspecified).width }
        let height = { (index: Int, width: CGFloat) in
            subviews[index].sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        }
        switch kind {
        case .metrics: return TrackingLayout.metricFrames(width: width, idealWidths: idealWidths, height: height)
        case .buttons: return TrackingLayout.buttonFrames(width: width, idealWidths: idealWidths, height: height)
        }
    }

    private func naturalWidth(of subviews: Subviews) -> CGFloat {
        let widths = subviews.map { $0.sizeThatFits(.unspecified).width }
        let spacing = kind == .buttons ? TrackingLayout.spacing * CGFloat(max(0, widths.count - 1)) : 0
        return widths.reduce(0, +) + spacing
    }
}
