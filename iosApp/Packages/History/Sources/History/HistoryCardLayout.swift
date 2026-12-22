//
//  HistoryCardLayout.swift
//  History
//
//  The sizes of the History card (design/history/spec.md, "History card"; the numbers of design/history/index.html).
//

import CoreGraphics
import DesignSystem

enum HistoryCardLayout {
    static let minHeight: CGFloat = 200
    /// Above the values, where the overlay fades in.
    static let overlayTopPadding = TrailSpacing.space6
    static let overlayBottomPadding: CGFloat = 10
    static let overlayFadeOpacity: CGFloat = 0.9

    /// Where the image's centre is, as a share of the card's height: the route stays visible above the overlay.
    private static let imageCenter: CGFloat = 0.38
    private static let overlayFade: CGFloat = 0.32

    /// The box the image fills, in the card's coordinates. Its centre is at 38 % of the card's height and it reaches
    /// the card's bottom, so an image of any shape that fills the box leaves no gap; what stands out of the card is cut.
    static func imageFrame(cardSize: CGSize) -> CGRect {
        let halfHeight = cardSize.height * (1 - imageCenter)
        return CGRect(
            x: 0, y: cardSize.height * imageCenter - halfHeight, width: cardSize.width, height: 2 * halfHeight
        )
    }

    /// The share of the overlay's height at which it is at `overlayFadeOpacity`: 32 %, or less when the text makes the
    /// overlay so tall that the values would start above that line.
    static func overlayFadeLocation(overlayHeight: CGFloat) -> CGFloat {
        guard overlayHeight > 0 else { return overlayFade }
        return min(overlayFade, overlayTopPadding / overlayHeight)
    }
}
