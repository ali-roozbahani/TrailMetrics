//
//  TrailColorTests.swift
//  DesignSystemTests
//
//  Whether every value equals design/tokens.json is for scripts/check-design-tokens.sh, not for these tests.
//

@testable import DesignSystem
import SwiftUI
import XCTest

final class TrailColorTests: XCTestCase {

    private let light = UITraitCollection(userInterfaceStyle: .light)
    private let dark = UITraitCollection(userInterfaceStyle: .dark)

    func test_everyRole_resolvesToItsCatalogColorInLightAndDark() throws {
        XCTAssertEqual(TrailColorRole.allCases.count, 39)
        for role in TrailColorRole.allCases {
            // Looked up by name first: for a missing color set this is nil and names the role, where `uiColor` traps.
            let catalogColor = try XCTUnwrap(
                UIColor(named: role.rawValue, in: .module, compatibleWith: nil),
                "no color set \(role.rawValue)"
            )
            for traits in [light, dark] {
                XCTAssertEqual(
                    try hex(role.uiColor, traits), try hex(catalogColor, traits),
                    "\(role.rawValue), \(traits.userInterfaceStyle.rawValue)"
                )
            }
        }
    }

    func test_rolesWithTwoValues_haveTheTokensValueInEachTheme() throws {
        let expected: [TrailColorRole: [String]] = [
            .primary: ["#1B6D24", "#88D982"],
            .onPrimaryContainer: ["#002204", "#A3F69C"],
            .error: ["#BA1A1A", "#FFB4AB"],
            .surfaceContainer: ["#EEEEE8", "#1E201D"],
            .warning: ["#F4BF2A", "#F4BF2A"],
            .onWarning: ["#3F2E00", "#3F2E00"],
            .warningText: ["#7A5900", "#FFDF99"],
            .location: ["#1A73E8", "#4F93FA"]
        ]
        for (role, lightAndDark) in expected {
            let color = role.uiColor
            XCTAssertEqual([try hex(color, light), try hex(color, dark)], lightAndDark, role.rawValue)
        }
    }

    func test_colorAndUIColor_agreeInLightAndDark() throws {
        for role in TrailColorRole.allCases {
            XCTAssertEqual(try hex(role.color, .light), try hex(role.uiColor, light), role.rawValue)
            XCTAssertEqual(try hex(role.color, .dark), try hex(role.uiColor, dark), role.rawValue)
        }
    }

    func test_trailColor_hasAStaticForEachRole() {
        let statics = materialStatics.merging(surfaceAndCustomStatics) { first, _ in first }
        XCTAssertEqual(Set(statics.keys), Set(TrailColorRole.allCases))
        for (role, color) in statics {
            XCTAssertEqual(color, role.color, role.rawValue)
        }
        // The comparison above proves the mapping only if it tells apart two roles that have the same values.
        XCTAssertNotEqual(TrailColor.background, TrailColor.surface)
    }

    func test_mapOutlineWhite_isWhiteInBothThemes() throws {
        XCTAssertEqual(try hex(TrailColor.mapOutlineWhite, .light), "#FFFFFF")
        XCTAssertEqual(try hex(TrailColor.mapOutlineWhite, .dark), "#FFFFFF")
    }

    private let materialStatics: [TrailColorRole: Color] = [
        .primary: TrailColor.primary,
        .onPrimary: TrailColor.onPrimary,
        .primaryContainer: TrailColor.primaryContainer,
        .onPrimaryContainer: TrailColor.onPrimaryContainer,
        .secondary: TrailColor.secondary,
        .onSecondary: TrailColor.onSecondary,
        .secondaryContainer: TrailColor.secondaryContainer,
        .onSecondaryContainer: TrailColor.onSecondaryContainer,
        .tertiary: TrailColor.tertiary,
        .onTertiary: TrailColor.onTertiary,
        .tertiaryContainer: TrailColor.tertiaryContainer,
        .onTertiaryContainer: TrailColor.onTertiaryContainer,
        .error: TrailColor.error,
        .onError: TrailColor.onError,
        .errorContainer: TrailColor.errorContainer,
        .onErrorContainer: TrailColor.onErrorContainer
    ]

    private let surfaceAndCustomStatics: [TrailColorRole: Color] = [
        .background: TrailColor.background,
        .onBackground: TrailColor.onBackground,
        .surface: TrailColor.surface,
        .onSurface: TrailColor.onSurface,
        .surfaceVariant: TrailColor.surfaceVariant,
        .onSurfaceVariant: TrailColor.onSurfaceVariant,
        .outline: TrailColor.outline,
        .outlineVariant: TrailColor.outlineVariant,
        .inverseSurface: TrailColor.inverseSurface,
        .inverseOnSurface: TrailColor.inverseOnSurface,
        .inversePrimary: TrailColor.inversePrimary,
        .surfaceContainerLowest: TrailColor.surfaceContainerLowest,
        .surfaceContainerLow: TrailColor.surfaceContainerLow,
        .surfaceContainer: TrailColor.surfaceContainer,
        .surfaceContainerHigh: TrailColor.surfaceContainerHigh,
        .surfaceContainerHighest: TrailColor.surfaceContainerHighest,
        .warning: TrailColor.warning,
        .onWarning: TrailColor.onWarning,
        .warningContainer: TrailColor.warningContainer,
        .onWarningContainer: TrailColor.onWarningContainer,
        .warningText: TrailColor.warningText,
        .waypoint: TrailColor.waypoint,
        .location: TrailColor.location,
        .scrim: TrailColor.scrim
    ]

    private func hex(_ color: UIColor, _ traits: UITraitCollection) throws -> String {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let resolved = color.resolvedColor(with: traits).cgColor
        let converted = try XCTUnwrap(resolved.converted(to: space, intent: .defaultIntent, options: nil))
        let components = try XCTUnwrap(converted.components)
        XCTAssertEqual(converted.alpha, 1)
        return hex(components.prefix(3).map { Double($0) })
    }

    private func hex(_ color: Color, _ scheme: ColorScheme) throws -> String {
        var environment = EnvironmentValues()
        environment.colorScheme = scheme
        let resolved = color.resolve(in: environment)
        XCTAssertEqual(resolved.opacity, 1)
        return hex([resolved.red, resolved.green, resolved.blue].map { Double($0) })
    }

    private func hex(_ components: [Double]) -> String {
        "#" + components.map { String(format: "%02X", Int(($0 * 255).rounded())) }.joined()
    }
}
