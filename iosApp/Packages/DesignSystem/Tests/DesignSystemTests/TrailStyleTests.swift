//
//  TrailStyleTests.swift
//  DesignSystemTests
//
//  The system text style of each type token (owner decision of 2026-12-12), and the spacing, radius and shadow values
//  of design/tokens.json.
//

@testable import DesignSystem
import SwiftUI
import XCTest

final class TrailStyleTests: XCTestCase {

    func test_textStyles_areTheSystemStylesOfO7() {
        XCTAssertEqual(TrailFont.displayLarge, .largeTitle)
        XCTAssertEqual(TrailFont.displayMedium, .largeTitle)
        XCTAssertEqual(TrailFont.displaySmall, .largeTitle)
        XCTAssertEqual(TrailFont.headlineLarge, .largeTitle)
        XCTAssertEqual(TrailFont.headlineMedium, .title)
        XCTAssertEqual(TrailFont.headlineSmall, .title2)
        XCTAssertEqual(TrailFont.titleLarge, .title2)
        XCTAssertEqual(TrailFont.titleMedium, .headline)
        XCTAssertEqual(TrailFont.titleSmall, .subheadline.weight(.medium))
        XCTAssertEqual(TrailFont.bodyLarge, .body)
        XCTAssertEqual(TrailFont.bodyMedium, .subheadline)
        XCTAssertEqual(TrailFont.bodySmall, .caption)
        XCTAssertEqual(TrailFont.labelLarge, .subheadline.weight(.medium))
        XCTAssertEqual(TrailFont.labelMedium, .caption.weight(.medium))
        XCTAssertEqual(TrailFont.labelSmall, .caption2.weight(.medium))
        // The weighted lines prove something only if a weight makes a font unequal.
        XCTAssertNotEqual(Font.subheadline, Font.subheadline.weight(.medium))
    }

    func test_theLinesOfTheMaps_are8Wide() {
        XCTAssertEqual(TrailMapLine.width, 8)
    }

    func test_spacing_hasTheTokensValues() {
        XCTAssertEqual(
            [
                TrailSpacing.space1, TrailSpacing.space2, TrailSpacing.space3, TrailSpacing.space4,
                TrailSpacing.space5, TrailSpacing.space6, TrailSpacing.space7
            ],
            [4, 8, 12, 16, 24, 32, 48]
        )
        XCTAssertEqual(TrailSpacing.touchIOS, 44)
    }

    func test_radius_hasTheTokensValues() {
        XCTAssertEqual(
            [
                TrailRadius.radiusXs, TrailRadius.radiusSm, TrailRadius.radiusMd, TrailRadius.radiusLg,
                TrailRadius.radiusXl, TrailRadius.radiusFull
            ],
            [4, 8, 12, 16, 28, 9_999]
        )
    }

    func test_elevation_hasTheTokensValues() {
        let key = TrailElevation.Layer(offsetY: 1, blur: 2, opacity: 0.3)
        XCTAssertEqual(TrailElevation.elevation1.ambient, .init(offsetY: 1, blur: 3, opacity: 0.15))
        XCTAssertEqual(TrailElevation.elevation2.ambient, .init(offsetY: 2, blur: 6, opacity: 0.15))
        XCTAssertEqual([TrailElevation.elevation1.key, TrailElevation.elevation2.key], [key, key])
    }
}
