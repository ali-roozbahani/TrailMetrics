//
//  DetailsMapColorsTests.swift
//  HistoryTests
//

import DesignSystem
import GoogleMaps
@testable import History
import SwiftUI
import XCTest

@MainActor
final class DetailsMapColorsTests: XCTestCase {

    private func resolved(_ role: TrailColorRole, _ style: UIUserInterfaceStyle) -> UIColor {
        role.uiColor.resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
    }

    func test_colors_areTheRolesOfTheirTheme() {
        for (scheme, style) in [(ColorScheme.light, UIUserInterfaceStyle.light), (.dark, .dark)] {
            let colors = DetailsMapColors(colorScheme: scheme)

            XCTAssertEqual(colors.plannedLine, resolved(.onSurfaceVariant, style).withAlphaComponent(0.6))
            XCTAssertEqual(colors.recordedLine, resolved(.primary, style))
            XCTAssertEqual(colors.startPin, resolved(.primary, style))
        }
    }

    func test_recolor_changesTheObjectsTheMapAlreadyShows() {
        let coordinator = DetailsMapView.Coordinator()
        let planned = GMSPolyline()
        let recorded = GMSPolyline()
        let start = GMSMarker()
        coordinator.plannedLine = planned
        coordinator.recordedLines = [recorded]
        coordinator.startMarker = start
        let startImage = UIImage()
        let dark = DetailsMapColors(colorScheme: .dark)

        coordinator.recolor(with: dark) { $0 == dark.startPin ? startImage : nil }

        XCTAssertEqual(planned.strokeColor, dark.plannedLine)
        XCTAssertEqual(recorded.strokeColor, dark.recordedLine)
        XCTAssertIdentical(start.icon, startImage)
    }
}
