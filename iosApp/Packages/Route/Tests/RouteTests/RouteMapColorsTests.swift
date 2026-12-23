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
            XCTAssertEqual(colors.previewLine, resolved(.onSurfaceVariant, style))
            XCTAssertEqual(colors.waypointPinOutline, UIColor(TrailColor.mapOutlineWhite))
        }
        XCTAssertNotEqual(RouteMapColors(colorScheme: .light), RouteMapColors(colorScheme: .dark))
    }

    func test_waypointPin_isAtLeastTheMinimumHitAreaAndDrawnInWaypointWithAWhiteOutline() throws {
        let colors = RouteMapColors(colorScheme: .dark)

        let pin = waypointPinImage(number: 2, colors: colors)

        XCTAssertGreaterThanOrEqual(pin.size.width, 44, "the marker's image is its hit area")
        XCTAssertGreaterThanOrEqual(pin.size.height, 44, "the marker's image is its hit area")
        // The head's fill, left of the number, and its 2 pt outline at the head's left edge (x 7 to 9).
        XCTAssertEqual(try pixel(of: pin, left: 13, top: 17), try pixel(of: colors.waypointPin))
        XCTAssertEqual(try pixel(of: pin, left: 7.5, top: 17), try pixel(of: colors.waypointPinOutline))
        // Outside the pin, inside the hit area: clear.
        XCTAssertEqual(try pixel(of: pin, left: 1, top: 40), [0, 0, 0, 0])
    }

    func test_waypointPin_showsItsNumber() throws {
        let colors = RouteMapColors(colorScheme: .light)

        let one = try XCTUnwrap(waypointPinImage(number: 1, colors: colors).pngData())
        let two = try XCTUnwrap(waypointPinImage(number: 2, colors: colors).pngData())

        XCTAssertNotEqual(one, two)
    }

    func test_previewDash_isSevenOnSevenOffInThePreviewColor() throws {
        let colors = RouteMapColors(colorScheme: .light)

        let dash = previewDashImage(colors: colors)

        XCTAssertEqual(dash.size, CGSize(width: 3, height: 14))
        XCTAssertEqual(try pixel(of: dash, left: 1, top: 6.5), try pixel(of: colors.previewLine))
        XCTAssertEqual(try pixel(of: dash, left: 1, top: 7), [0, 0, 0, 0])
        XCTAssertEqual(try pixel(of: dash, left: 1, top: 13.5), [0, 0, 0, 0])
    }

    func test_recolor_changesTheObjectsTheMapAlreadyShows() {
        let coordinator = RouteMapView.Coordinator(parent: RouteMapView(
            startPoint: nil,
            waypoints: [],
            generatedRoute: nil,
            onMapTapped: { _ in },
            onWaypointTapped: { _ in },
            shownRepeatedRoute: nil,
            showsCurrentLocation: false,
            bottomPadding: 0,
            mapView: .constant(nil),
            isMapLoaded: .constant(false)
        ))
        let start = GMSMarker()
        let waypoint = GMSMarker()
        let line = GMSPolyline()
        let preview = GMSPolyline()
        coordinator.startMarker = start
        coordinator.waypointMarkers = [RoutePoint(coordinates: RouteFixtures.waypoint(0), order: 1): waypoint]
        coordinator.routeLine = line
        coordinator.previewLine = preview

        let startImage = UIImage()
        let waypointImage = UIImage()
        let dark = RouteMapColors(colorScheme: .dark)
        var previewColors: [UIColor] = []

        coordinator.recolor(
            with: dark,
            pinImage: { color in color == dark.startPin ? startImage : nil },
            numberedPinImage: { number, colors in number == 2 && colors == dark ? waypointImage : UIImage() },
            previewSpans: { colors in
                previewColors.append(colors.previewLine)
                return []
            }
        )

        XCTAssertIdentical(start.icon, startImage)
        XCTAssertIdentical(waypoint.icon, waypointImage, "the numbered pin of the point, in the new colors")
        XCTAssertEqual(line.strokeColor, dark.routeLine)
        XCTAssertEqual(previewColors, [dark.previewLine], "the preview line is styled again")
    }

    /// The device pixel of `image` that holds the point `left`, `top` from the image's top left, as sRGB bytes
    /// (premultiplied RGBA). Read from the bitmap itself, so no resampling mixes in a neighbour.
    private func pixel(of image: UIImage, left: CGFloat, top: CGFloat) throws -> [UInt8] {
        let bitmap = try XCTUnwrap(image.cgImage)
        let area = CGRect(
            x: (left * image.scale).rounded(.down), y: (top * image.scale).rounded(.down), width: 1, height: 1
        )
        let onePixel = try XCTUnwrap(bitmap.cropping(to: area))
        return try rgba { context in context.draw(onePixel, in: CGRect(x: 0, y: 0, width: 1, height: 1)) }
    }

    private func pixel(of color: UIColor) throws -> [UInt8] {
        try rgba { context in
            context.setFillColor(color.cgColor)
            context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        }
    }

    private func rgba(_ draw: (CGContext) -> Void) throws -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 4)
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        try bytes.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(
                data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            draw(context)
        }
        return bytes
    }
}
