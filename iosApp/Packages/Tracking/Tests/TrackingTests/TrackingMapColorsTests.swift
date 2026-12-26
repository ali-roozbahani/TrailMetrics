//
//  TrackingMapColorsTests.swift
//  TrackingTests
//

import DesignSystem
import GoogleMaps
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
            XCTAssertEqual(colors.locationDot, resolved(.location, style))
        }
    }

    func test_locationDot_isDrawnInTheThemesColorWithAWhiteOutline() {
        for scheme in [ColorScheme.light, .dark] {
            let colors = TrackingMapColors(colorScheme: scheme)

            let dot = locationDotImage(colors: colors)

            XCTAssertEqual(dot.size, CGSize(width: 20, height: 20))
            XCTAssertEqual(pixel(of: dot, left: 10), pixel(of: resolved(.location, scheme == .dark ? .dark : .light)))
            XCTAssertEqual(pixel(of: dot, left: 1), pixel(of: UIColor(TrailColor.mapOutlineWhite)))
        }
    }

    func test_locationArrow_isDrawnInTheThemesColorWithAWhiteOutline_aroundItsAnchor() {
        for scheme in [ColorScheme.light, .dark] {
            let colors = TrackingMapColors(colorScheme: scheme)

            let arrow = locationArrowImage(colors: colors)

            XCTAssertEqual(arrow.size, CGSize(width: 36, height: 44))
            // The middle row is 3 pt above the anchor, where the arrow is about 15 pt wide.
            XCTAssertEqual(pixel(of: arrow, left: 18), pixel(of: resolved(.location, scheme == .dark ? .dark : .light)))
            XCTAssertEqual(pixel(of: arrow, left: 10), pixel(of: UIColor(TrailColor.mapOutlineWhite)))
        }
        XCTAssertEqual(locationArrowAnchor.x, 0.5)
        XCTAssertEqual(locationArrowAnchor.y * 44, 25, accuracy: 0.001)
    }

    func test_recolor_keepsTheArrowOfThe3DView() throws {
        let coordinator = TrackingMapView.Coordinator()
        coordinator.marker = GMSMarker()
        coordinator.markerMode = .threeD

        coordinator.recolor(with: TrackingMapColors(colorScheme: .dark))

        XCTAssertEqual(try XCTUnwrap(coordinator.marker?.icon).size, CGSize(width: 36, height: 44))
        XCTAssertEqual(coordinator.marker?.groundAnchor, locationArrowAnchor)
    }

    func test_recolor_changesTheObjectsTheMapAlreadyShows() throws {
        let coordinator = TrackingMapView.Coordinator()
        let planned = GMSPolyline()
        let traveled = GMSPolyline()
        let recorded = [GMSPolyline(), GMSPolyline()]
        let marker = GMSMarker()
        coordinator.plannedLine = planned
        coordinator.traveledLine = traveled
        coordinator.recordedLines = recorded
        coordinator.marker = marker
        coordinator.recolor(with: TrackingMapColors(colorScheme: .light))
        let lightDot = try XCTUnwrap(marker.icon?.pngData())

        coordinator.recolor(with: TrackingMapColors(colorScheme: .dark))

        XCTAssertEqual(planned.strokeColor, resolved(.outline, .dark))
        XCTAssertEqual(traveled.strokeColor, resolved(.primary, .dark))
        XCTAssertEqual(recorded.map(\.strokeColor), Array(repeating: resolved(.primary, .dark), count: 2))
        XCTAssertNotEqual(marker.icon?.pngData(), lightDot, "The location dot is drawn again")
    }

    /// The pixel of `image` in its middle row, `left` points from its left edge, as PNG data.
    private func pixel(of image: UIImage, left: CGFloat) -> Data {
        onePixel { _ in image.draw(at: CGPoint(x: -left, y: -image.size.height / 2)) }
    }

    private func pixel(of color: UIColor) -> Data {
        onePixel { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        }
    }

    private func onePixel(_ draw: (UIGraphicsImageRendererContext) -> Void) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1), format: format).pngData(actions: draw)
    }
}

/// The types of the map's decisions as those of the Maps SDK (`TrackingMapView+Coordinates.swift`).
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

    func test_aMarkerWithoutALocation_isTakenOffTheMap() {
        let coordinator = TrackingMapView.Coordinator()
        let marker = GMSMarker()
        coordinator.marker = marker

        coordinator.removeMarker()

        XCTAssertNil(coordinator.marker)
        XCTAssertNil(marker.map)
    }
}
