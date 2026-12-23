//
//  HistoryCardContrastTests.swift
//  HistoryTests
//
//  The History card's values and labels stay readable on the overlay, whatever the image under it shows.
//

import DesignSystem
@testable import History
import XCTest

final class HistoryCardContrastTests: XCTestCase {
    /// WCAG 2 AA for text.
    private static let minimum: CGFloat = 4.5

    func test_theText_isReadableWhereTheOverlayIsThinnest_inBothThemes() throws {
        for style in [UIUserInterfaceStyle.light, .dark] {
            let overlay = try rgb(TrailColorRole.surfaceContainerHighest.uiColor, style)
            let images = [[1, 1, 1], [0, 0, 0], try rgb(TrailColorRole.primary.uiColor, style)]
            for image in images {
                let background = zip(overlay, image).map { over, under in
                    over * HistoryCardLayout.overlayFadeOpacity + under * (1 - HistoryCardLayout.overlayFadeOpacity)
                }
                for role in [TrailColorRole.onSurface, .onSurfaceVariant] {
                    let ratio = contrast(try rgb(role.uiColor, style), background)
                    XCTAssertGreaterThanOrEqual(ratio, Self.minimum, "\(role) over \(image), style \(style.rawValue)")
                }
            }
        }
    }

    private func rgb(_ color: UIColor, _ style: UIUserInterfaceStyle) throws -> [CGFloat] {
        let resolved = color.resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        XCTAssertTrue(resolved.getRed(&red, green: &green, blue: &blue, alpha: nil))
        return [red, green, blue]
    }

    private func contrast(_ one: [CGFloat], _ other: [CGFloat]) -> CGFloat {
        let luminances = [luminance(one), luminance(other)].sorted()
        return (luminances[1] + 0.05) / (luminances[0] + 0.05)
    }

    private func luminance(_ rgb: [CGFloat]) -> CGFloat {
        let linear = rgb.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
    }
}
