//
//  RoundMapButtonTests.swift
//  DesignSystemTests
//
//  What a press does is proven by the UI tests of the screens that have this button.
//

@testable import DesignSystem
import SwiftUI
import XCTest

@MainActor
final class RoundMapButtonTests: XCTestCase {

    /// design/route/spec.md, design/history/spec.md and design/tracking/spec.md: 44 pt, also at the largest text size.
    func test_theButton_is44WideAndHigh_atEveryTextSize() {
        for face in [RoundMapButton.Face.symbol("person"), .text(Text(verbatim: "3D"))] {
            for textSize in [DynamicTypeSize.large, .accessibility5] {
                let button = RoundMapButton(face: face, label: Text(verbatim: "Label")) {}.dynamicTypeSize(textSize)
                let size = UIHostingController(rootView: button).sizeThatFits(in: CGSize(width: 400, height: 800))
                XCTAssertEqual(size, CGSize(width: 44, height: 44))
            }
        }
    }

    func test_theFace_isInTheGivenColor_onAnOpaqueCircle() throws {
        let red = try pixels(color: Color(red: 1, green: 0, blue: 0))
        let blue = try pixels(color: Color(red: 0, green: 0, blue: 1))

        XCTAssertEqual(red[(8 * 44 + 22) * 4 + 3], 255, "The circle, above the face")
        XCTAssertTrue(hasPixel(in: red) { $0 > 200 && $2 < 60 }, "No red in the red face")
        XCTAssertFalse(hasPixel(in: blue) { $0 > 200 && $2 < 60 })
        XCTAssertTrue(hasPixel(in: blue) { $0 < 60 && $2 > 200 }, "No blue in the blue face")
    }

    private func pixels(color: Color) throws -> [UInt8] {
        let button = RoundMapButton(face: .symbol("square.fill"), label: Text(verbatim: "Label"), color: color) {}
        let renderer = ImageRenderer(content: button)
        renderer.scale = 1
        let image = try XCTUnwrap(renderer.cgImage)
        XCTAssertEqual([image.width, image.height], [44, 44])
        var pixels = [UInt8](repeating: 0, count: 44 * 44 * 4)
        let context = try XCTUnwrap(CGContext(
            data: &pixels, width: 44, height: 44, bitsPerComponent: 8, bytesPerRow: 44 * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: 44, height: 44))
        return pixels
    }

    private func hasPixel(in pixels: [UInt8], where matches: (UInt8, UInt8, UInt8) -> Bool) -> Bool {
        stride(from: 0, to: pixels.count, by: 4).contains { start in
            pixels[start + 3] == 255 && matches(pixels[start], pixels[start + 1], pixels[start + 2])
        }
    }
}
