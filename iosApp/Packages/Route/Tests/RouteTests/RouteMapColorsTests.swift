//
//  RouteMapColorsTests.swift
//  RouteTests
//

import DesignSystem
import GoogleMaps
@testable import Route
import SharedKit
import SwiftUI
import XCTest

@MainActor
final class RouteMapColorsTests: XCTestCase {

    private func resolved(_ role: TrailColorRole, _ style: UIUserInterfaceStyle) -> UIColor {
        role.uiColor.resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
    }

    func test_colors_areTheRolesOfTheirTheme() {
        for (scheme, style) in [(ColorScheme.light, UIUserInterfaceStyle.light), (.dark, .dark)] {
            let colors = RouteMapColors(colorScheme: scheme)

            XCTAssertEqual(colors.startPin, resolved(.primary, style))
            XCTAssertEqual(colors.routeLine, resolved(.primary, style))
            XCTAssertEqual(colors.waypointPin, resolved(.waypoint, style))
        }
        XCTAssertNotEqual(RouteMapColors(colorScheme: .light), RouteMapColors(colorScheme: .dark))
    }

    func test_recolor_changesTheObjectsTheMapAlreadyShows() {
        let coordinator = RouteMapView.Coordinator(parent: RouteMapView(
            startPoint: nil,
            waypoints: [],
            generatedRoute: nil,
            onMapTapped: { _ in },
            onWaypointTapped: { _ in },
            mapView: .constant(nil),
            isMapLoaded: .constant(false)
        ))
        let start = GMSMarker()
        let waypoint = GMSMarker()
        let line = GMSPolyline()
        coordinator.startMarker = start
        coordinator.waypointMarkers = [RoutePoint(coordinates: RouteFixtures.waypoint(0), order: 0): waypoint]
        coordinator.routeLine = line

        let startImage = UIImage()
        let waypointImage = UIImage()
        let dark = RouteMapColors(colorScheme: .dark)

        coordinator.recolor(with: dark) { color in
            if color == dark.startPin { return startImage }
            return color == dark.waypointPin ? waypointImage : nil
        }

        XCTAssertIdentical(start.icon, startImage)
        XCTAssertIdentical(waypoint.icon, waypointImage)
        XCTAssertEqual(line.strokeColor, dark.routeLine)
    }
}
