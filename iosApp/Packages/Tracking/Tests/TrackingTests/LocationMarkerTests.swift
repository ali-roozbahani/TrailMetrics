//
//  LocationMarkerTests.swift
//  TrackingTests
//
//  The arrow at the location, in 2D and in 3D (design/tracking/index.html).
//

import DesignSystem
import GoogleMaps
import SharedKit
import SwiftUI
@testable import Tracking
import XCTest

@MainActor
final class LocationMarkerTests: XCTestCase {

    private let here = TrackingFixtures.startPoint
    private let light = TrackingMapColors(colorScheme: .light)
    private let full = MapSizeFactor.one

    private func show(
        _ arrow: LocationMarker, direction: Double, mode: MapViewMode, bearing: Double = 0,
        factor: MapSizeFactor = .one, colors: TrackingMapColors? = nil
    ) {
        arrow.colors = colors ?? light
        arrow.factor = factor
        arrow.show(at: here, direction: direction, mode: mode, bearing: bearing, on: nil)
    }

    // MARK: - The marker

    func test_in2D_theArrowLiesOnTheMap_turnedToItsDirection_aboveTheLines() throws {
        let arrow = LocationMarker()
        show(arrow, direction: -90, mode: .twoD)

        let marker = try XCTUnwrap(arrow.marker)
        XCTAssertTrue(marker.isFlat)
        XCTAssertEqual(marker.rotation, 270)
        XCTAssertEqual(marker.groundAnchor, flatArrowAnchor)
        XCTAssertEqual(marker.position.latitude, here.latitude)
        XCTAssertEqual(marker.zIndex, TrackingMapLayer.positionMarker)
        XCTAssertFalse(marker.isTappable)
        XCTAssertEqual(marker.icon?.pngData(), flatArrowImage(factor: full, colors: light).pngData())
    }

    func test_in3D_theArrowFacesTheScreen_andItsImageIsTurned() throws {
        let arrow = LocationMarker()
        show(arrow, direction: 90, mode: .threeD)

        let marker = try XCTUnwrap(arrow.marker)
        XCTAssertFalse(marker.isFlat)
        XCTAssertEqual(marker.rotation, 0)
        XCTAssertEqual(marker.groundAnchor, tiltedArrowAnchor)
        XCTAssertEqual(marker.icon?.pngData(), tiltedArrowImage(turn: 90, factor: full, colors: light).pngData())
    }

    func test_aMapThatTurnsWithTheArrow_usesTheSameImage() throws {
        let arrow = LocationMarker()
        show(arrow, direction: 0, mode: .threeD, bearing: 0)
        let image = try XCTUnwrap(arrow.marker?.icon)

        for degrees in stride(from: 10.0, to: 720, by: 35) {
            show(arrow, direction: degrees, mode: .threeD, bearing: normalizedDegrees(degrees))
            XCTAssertIdentical(arrow.marker?.icon, image)
        }
    }

    func test_onAMapMovedByHand_aSmallTurnNeedsNoNewImage_andAKnownOneIsKept() throws {
        let arrow = LocationMarker()
        show(arrow, direction: 40, mode: .threeD)
        let image = try XCTUnwrap(arrow.marker?.icon)

        show(arrow, direction: 40.9, mode: .threeD)
        XCTAssertIdentical(arrow.marker?.icon, image)
        show(arrow, direction: 42, mode: .threeD)
        XCTAssertNotIdentical(arrow.marker?.icon, image)
        show(arrow, direction: 400, mode: .threeD)
        XCTAssertIdentical(arrow.marker?.icon, image)
    }

    func test_theImage_hasTheSizeOfTheFactor_inBothViews_andAKnownOneIsKept() throws {
        for mode in [MapViewMode.twoD, .threeD] {
            let arrow = LocationMarker()
            func image(at zoom: Float) throws -> UIImage {
                show(arrow, direction: 0, mode: mode, factor: MapSizeFactor(zoom: zoom, openingZoom: 15))
                return try XCTUnwrap(arrow.marker?.icon)
            }
            let atOpening = try image(at: 15)
            let closer = try image(at: 16)

            XCTAssertEqual(closer.size.width, atOpening.size.width * 1.2, accuracy: 1)
            XCTAssertIdentical(try image(at: 16.02), closer)
            XCTAssertIdentical(try image(at: 15), atOpening, "Kept")
        }
    }

    func test_theOtherTheme_drawsTheArrowAgain_inBothViews() throws {
        for mode in [MapViewMode.twoD, .threeD] {
            let arrow = LocationMarker()
            show(arrow, direction: 0, mode: mode)
            let image = try XCTUnwrap(arrow.marker?.icon?.pngData())

            show(arrow, direction: 0, mode: mode, colors: TrackingMapColors(colorScheme: .dark))

            XCTAssertNotEqual(arrow.marker?.icon?.pngData(), image)
        }
    }

    func test_withoutALocation_thereIsNoArrow_andTheNextOneIsWhole() {
        let arrow = LocationMarker()
        show(arrow, direction: 0, mode: .threeD)
        arrow.hide()
        XCTAssertNil(arrow.marker)

        show(arrow, direction: 0, mode: .threeD)
        XCTAssertNotNil(arrow.marker?.icon)
    }

    // MARK: - The images

    func test_theFactor_is1AtTheOpeningZoom_changesByAFifthALevel_andStaysBetween6And14Tenths() {
        for view in [MapViewMode.twoD, .threeD] {
            let opening = TrackingZoom()[view]
            let factors = [-9, -2, -1, 0, 1, 2, 6].map { MapSizeFactor(zoom: opening + $0, openingZoom: opening).value }
            XCTAssertEqual(factors, [0.6, 0.6, 0.8, 1, 1.2, 1.4, 1.4])
        }
    }

    func test_eachStepOfTheFactor_isLessThanAPointOfTheWidestArrow() {
        let factors = (1200...1800).map { MapSizeFactor(zoom: Float($0) / 100, openingZoom: 15).value }
        let widestStep = zip(factors, factors.dropFirst()).map { $1 - $0 }.max() ?? .infinity

        XCTAssertLessThan(widestStep * 42, 1)
        XCTAssertEqual(Set(factors).count, 41)
    }

    /// The arrow is 22 x 26, 32 x 39 of the 38 x 46 units of the image.
    func test_the2DArrow_hasTheDesignsSize() {
        XCTAssertEqual(flatArrowImage(factor: .one, colors: light).size, CGSize(width: 26, height: 32))
    }

    func test_the2DArrow_isInTheThemesColorWithAWhiteOutline_aroundItsAnchor() {
        for scheme in [ColorScheme.light, .dark] {
            let colors = TrackingMapColors(colorScheme: scheme)
            let image = flatArrowImage(factor: full, colors: colors)
            let origin = CGPoint(x: flatArrowAnchor.x * image.size.width, y: flatArrowAnchor.y * image.size.height)

            XCTAssertEqual(image.scale, UITraitCollection.current.displayScale, "Sharp on this screen")
            XCTAssertEqual(pixel(of: image, at: origin), pixel(of: colors.location))
            // The outline runs through the notch, 6 below the location, and nothing is under it.
            XCTAssertEqual(
                pixel(of: image, at: CGPoint(x: origin.x, y: origin.y + 6)), pixel(of: colors.locationOutline)
            )
            XCTAssertEqual(pixel(of: image, at: CGPoint(x: origin.x, y: origin.y + 11)), pixel(of: .clear))
        }
    }

    func test_the3DArrow_isProjectedAsTheDesignDrawsIt() {
        let ahead = TiltedArrow(turn: 0)
        // 24 * 1.2 = 28.8 ahead: 700 / (700 + 28.8 * sin 60) = 0.9656, and (380 - 14.4) * 0.9656 - 380 = -27.0.
        XCTAssertEqual(ahead.tip.x, 0, accuracy: 0.01)
        XCTAssertEqual(ahead.tip.y, -26.97, accuracy: 0.05)
        XCTAssertEqual(ahead.right.x, -ahead.left.x, accuracy: 0.000_1)
        XCTAssertEqual(ahead.right.y, ahead.left.y, accuracy: 0.000_1)

        let east = TiltedArrow(turn: 90)
        XCTAssertEqual(east.tip.x, 28.8, accuracy: 0.01)
        XCTAssertEqual(east.tip.y, 0, accuracy: 0.01)
    }

    func test_the3DArrow_withItsWallsAndShadow_fitsItsImageAtEveryTurn() {
        // Half of the outline, and the shadow 6 lower.
        let canvas = CGRect(origin: .zero, size: tiltedArrowSize).inset(
            by: UIEdgeInsets(top: 1, left: 1, bottom: 6, right: 1)
        )
        for turn in stride(from: 0.0, to: 360, by: 2) {
            for corner in TiltedArrow(turn: turn).outline {
                let point = CGPoint(x: corner.x + tiltedArrowOrigin.x, y: corner.y + tiltedArrowOrigin.y)
                XCTAssertTrue(canvas.contains(point), "\(turn): \(point)")
            }
        }
    }

    func test_the3DArrow_hasALightAndADarkFace_andDarkerWalls() {
        let image = tiltedArrowImage(turn: 0, factor: full, colors: light)
        let (left, right) = (
            brightness(of: image, at: CGPoint(x: tiltedArrowOrigin.x - 4, y: tiltedArrowOrigin.y)),
            brightness(of: image, at: CGPoint(x: tiltedArrowOrigin.x + 4, y: tiltedArrowOrigin.y))
        )
        let notch = TiltedArrow(turn: 0).notch
        let wall = pixel(
            of: image, at: CGPoint(x: tiltedArrowOrigin.x, y: tiltedArrowOrigin.y + notch.y + 2)
        )

        XCTAssertGreaterThan(left, right)
        // The point also has a little of the smoothed outline above it.
        for (shown, expected) in zip(wall, pixel(of: light.locationWall)) {
            XCTAssertEqual(Int(shown), Int(expected), accuracy: 4)
        }
    }

    // MARK: - Pixels

    /// The color of `image` at `point`, as red, green, blue and alpha.
    private func pixel(of image: UIImage, at point: CGPoint) -> [UInt8] {
        onePixel { _ in image.draw(at: CGPoint(x: -point.x.rounded(), y: -point.y.rounded())) }
    }

    private func pixel(of color: UIColor) -> [UInt8] {
        onePixel { context in
            context.setFillColor(color.cgColor)
            context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        }
    }

    private func brightness(of image: UIImage, at point: CGPoint) -> Int {
        pixel(of: image, at: point).prefix(3).reduce(0) { $0 + Int($1) }
    }

    private func onePixel(_ draw: (CGContext) -> Void) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 4)
        let context = CGContext(
            data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        guard let context else { return [] }
        context.translateBy(x: 0, y: 1)
        context.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(context)
        draw(context)
        UIGraphicsPopContext()
        return bytes
    }
}
