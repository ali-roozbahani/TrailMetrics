//
//  ZoomButtonsTests.swift
//  DesignSystemTests
//
//  What a press does is proven by the UI tests of the screens that have these buttons.
//

import DesignSystem
import SwiftUI
import XCTest

@MainActor
final class ZoomButtonsTests: XCTestCase {

    /// design/tracking/spec.md, "Layout": two buttons of 44, also at the largest text size.
    func test_theGroup_isOneButtonWideAndTwoHigh_atEveryTextSize() {
        for textSize in [DynamicTypeSize.large, .accessibility5] {
            let buttons = ZoomButtons(identifierPrefix: "test") { _ in }.dynamicTypeSize(textSize)
            let size = UIHostingController(rootView: buttons).sizeThatFits(in: CGSize(width: 400, height: 800))
            XCTAssertEqual(size, CGSize(width: 44, height: 88))
        }
    }

    func test_theGroup_isDrawnOnTheSurfaceColor_withALineBetweenTheButtons() throws {
        let renderer = ImageRenderer(content: ZoomButtons(identifierPrefix: "test") { _ in })
        renderer.scale = 1
        let image = try XCTUnwrap(renderer.cgImage)
        XCTAssertEqual([image.width, image.height], [44, 88])

        var pixels = [UInt8](repeating: 0, count: 44 * 88 * 4)
        let context = try XCTUnwrap(CGContext(
            data: &pixels, width: 44, height: 88, bitsPerComponent: 8, bytesPerRow: 44 * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: 44, height: 88))
        func pixel(_ column: Int, _ row: Int) -> ArraySlice<UInt8> { pixels[((row * 44 + column) * 4)...].prefix(4) }

        XCTAssertEqual(pixel(4, 40).last, 255, "The surface")
        XCTAssertNotEqual(Array(pixel(4, 44)), Array(pixel(4, 40)), "The line on top of the second button")
        XCTAssertEqual(Array(pixel(4, 48)), Array(pixel(4, 40)))
    }
}
