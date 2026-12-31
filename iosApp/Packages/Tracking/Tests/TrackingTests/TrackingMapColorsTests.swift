//
//  TrackingMapColorsTests.swift
//  TrackingTests
//

import DesignSystem
import GoogleMaps
import SharedKit
import SwiftUI
@testable import Tracking
import XCTest

@MainActor
final class TrackingMapColorsTests: XCTestCase {

    private func resolved(_ role: TrailColorRole, _ style: UIUserInterfaceStyle) -> UIColor {
        role.uiColor.resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
    }

    func test_colors_areTheRolesOfTheirTheme() {
        for (scheme, style) in [(ColorScheme.light, UIUserInterfaceStyle.light), (.dark, .dark)] {
            let colors = TrackingMapColors(colorScheme: scheme)

            XCTAssertEqual(colors.plannedLine, resolved(.outline, style))
            XCTAssertEqual(colors.travelLine, resolved(.primary, style))
            XCTAssertEqual(colors.location, resolved(.location, style))
        }
    }

    func test_everyLine_is8Wide() {
        let lines = TrackingMapLines()
        let route = TrackingFixtures.plannedRoutePoints
        func show(recorded: [PathLine]) {
            let content = TrackingMapContent(
                plannedRoutePoints: route, traveledSegment: route, recordedLines: recorded, colorScheme: .light
            )
            lines.apply(
                trackingMapChanges(from: nil, to: content), of: content,
                colors: TrackingMapColors(colorScheme: .light), on: nil
            )
        }

        show(recorded: [])
        XCTAssertEqual([lines.planned, lines.traveled].map { $0?.strokeWidth }, [8, 8])
        show(recorded: TrackingFixtures.drawnLines(TrackingFixtures.movingPath))
        XCTAssertEqual(lines.recorded.map(\.strokeWidth), [8])
    }

    func test_anotherFactor_changesTheWidthOfEveryLine_andOfTheLinesToCome() {
        let lines = TrackingMapLines()
        let route = TrackingFixtures.plannedRoutePoints
        func show(recorded: [PathLine]) {
            let content = TrackingMapContent(
                plannedRoutePoints: route, traveledSegment: route, recordedLines: recorded, colorScheme: .light
            )
            lines.apply(
                trackingMapChanges(from: nil, to: content), of: content,
                colors: TrackingMapColors(colorScheme: .light), on: nil
            )
        }
        show(recorded: [])
        lines.factor = MapSizeFactor(zoom: 20, openingZoom: 15)
        show(recorded: TrackingFixtures.drawnLines(TrackingFixtures.movingPath))

        let widths = ([lines.planned, lines.traveled].compactMap { $0 } + lines.recorded).map(\.strokeWidth)
        XCTAssertEqual(widths.count, 3)
        for width in widths { XCTAssertEqual(width, 11.2, accuracy: 0.001) }
    }

    func test_recolor_changesTheLinesTheMapAlreadyShows() {
        let lines = TrackingMapLines()
        let route = TrackingFixtures.plannedRoutePoints
        func content(_ scheme: ColorScheme, recorded: [PathLine]) -> TrackingMapContent {
            TrackingMapContent(
                plannedRoutePoints: route, traveledSegment: route, recordedLines: recorded, colorScheme: scheme
            )
        }
        func show(_ new: TrackingMapContent, after old: TrackingMapContent?) {
            lines.apply(
                trackingMapChanges(from: old, to: new), of: new,
                colors: TrackingMapColors(colorScheme: new.colorScheme), on: nil
            )
        }
        let light = content(.light, recorded: [])
        show(light, after: nil)
        XCTAssertEqual(lines.planned?.strokeColor, resolved(.outline, .light))

        let dark = content(.dark, recorded: [])
        show(dark, after: light)
        XCTAssertEqual(lines.planned?.strokeColor, resolved(.outline, .dark))
        XCTAssertEqual(lines.traveled?.strokeColor, resolved(.primary, .dark))

        let recording = content(.dark, recorded: TrackingFixtures.drawnLines(TrackingFixtures.movingPath))
        show(recording, after: dark)
        XCTAssertNil(lines.traveled, "The recorded line replaces the traveled segment")
        XCTAssertEqual(lines.recorded.map(\.strokeColor), [resolved(.primary, .dark)])
        XCTAssertEqual(lines.recorded.map(\.zIndex), [TrackingMapLayer.recordedLine])
        XCTAssertEqual(lines.recorded.first?.path?.count(), 3)

        show(content(.light, recorded: recording.recordedLines), after: recording)
        XCTAssertEqual(lines.recorded.map(\.strokeColor), [resolved(.primary, .light)])

        show(light, after: recording)
        XCTAssertEqual(lines.recorded, [])
    }
}

/// The types of the map's decisions as those of the Maps SDK (`TrackingMapView+GoogleMaps.swift`).
@MainActor
final class TrackingMapCoordinatesTests: XCTestCase {

    func test_aCameraPosition_isTheSameAfterTheWayToTheSDKAndBack() {
        let position = TrackingCameraPosition(
            target: TrackingFixtures.startPoint, zoom: 16.5, bearing: 90, viewingAngle: 40
        )

        XCTAssertEqual(TrackingCameraPosition(GMSCameraPosition(position)), position)
    }

    func test_theBoundsOfAPath_containItsPointsAndNoOther() {
        let bounds = GMSCoordinateBounds(TrackingFixtures.movingPath)

        for point in TrackingFixtures.movingPath {
            XCTAssertTrue(bounds.contains(point.locationCoordinate))
        }
        XCTAssertFalse(bounds.contains(CLLocationCoordinate2D(latitude: 52.38, longitude: 4.89)))
    }
}
