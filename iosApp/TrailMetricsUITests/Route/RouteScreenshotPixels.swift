//
//  RouteScreenshotPixels.swift
//  TrailMetricsUITests
//

import CoreGraphics
import XCTest

/// A color of design/tokens.json, 8 bits per channel.
struct TokenColor: CustomStringConvertible {
    let red: Int
    let green: Int
    let blue: Int

    /// `hex` as the tokens file writes it, "#1b6d24".
    init(hex: String) {
        self.init(rgb: Int(hex.dropFirst(), radix: 16) ?? 0)
    }

    /// `rgb` as 0xRRGGBB.
    init(rgb: Int) {
        red = (rgb >> 16) & 0xff
        green = (rgb >> 8) & 0xff
        blue = rgb & 0xff
    }

    /// The contrast ratio of WCAG 2, from 1 to 21.
    func contrast(with other: TokenColor) -> Double {
        let lighter = max(luminance, other.luminance)
        let darker = min(luminance, other.luminance)
        return (lighter + 0.05) / (darker + 0.05)
    }

    private var luminance: Double {
        func linear(_ channel: Int) -> Double {
            let value = Double(channel) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    var description: String { String(format: "#%02x%02x%02x", red, green, blue) }

    /// `primary`, the route line's color (design/route/spec.md, "Layout (both platforms)", map overlays).
    static func primary(dark: Bool) -> TokenColor { TokenColor(hex: dark ? "#88d982" : "#1b6d24") }

    /// `waypoint`, the numbered pins' fill, the same in both themes.
    static let waypoint = TokenColor(hex: "#c62828")
}

/// A pin found in a screenshot, in points: the bounds of its `waypoint` fill.
struct FoundPin: CustomStringConvertible {
    let minX: Int
    let maxX: Int
    let minY: Int
    let maxY: Int
    let cells: Int

    /// The pin's tip, where the marker's point is: the bottom centre of its fill (the white outline is under it).
    var tip: CGPoint { CGPoint(x: CGFloat(minX + maxX) / 2, y: CGFloat(maxY + 1)) }

    var description: String { "pin x \(minX)-\(maxX) y \(minY)-\(maxY) (\(cells) pt²)" }
}

/// The pixels of a screenshot (RGBA, 8 bits per channel, sRGB, the first row at the top), read by the screenshot class
/// of the Route spec: whether the picture has settled, and where the pins and the route line are.
struct ScreenPixels {
    let width: Int
    let height: Int
    /// Pixels per point.
    let scale: CGFloat
    private let bytes: [UInt8]

    init(uprightScreen: XCUIScreen) throws {
        try self.init(image: Self.uprightImage(of: uprightScreen))
    }

    /// The whole screen as the user sees it: the screenshot of an app that is in landscape is cut in portrait.
    static func uprightImage(of screen: XCUIScreen) -> UIImage {
        let image = screen.screenshot().image
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in image.draw(at: .zero) }
    }

    init(screenshot: XCUIScreenshot) throws {
        try self.init(image: screenshot.image)
    }

    init(image: UIImage) throws {
        guard let cgImage = image.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB) else {
            throw ScreenPixelsError.unreadable
        }
        let width = cgImage.width
        let height = cgImage.height
        var buffer = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = buffer.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(
                data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { throw ScreenPixelsError.unreadable }
        self.width = width
        self.height = height
        self.scale = image.scale
        self.bytes = buffer
    }

    /// Whether the pixels inside `rect` (in points) are the same in both pictures.
    func isSame(as other: ScreenPixels, in rect: CGRect) -> Bool {
        guard other.width == width, other.height == height else { return false }
        let bounds = pixelBounds(of: rect)
        for row in bounds.rows {
            let start = (row * width + bounds.columns.lowerBound) * 4
            let end = (row * width + bounds.columns.upperBound) * 4
            if bytes[start..<end] != other.bytes[start..<end] { return false }
        }
        return true
    }

    /// Whether the pixel at (`column`, `row`) is `color`, each channel within `tolerance`.
    func matches(column: Int, row: Int, color: TokenColor, tolerance: Int) -> Bool {
        guard column >= 0, row >= 0, column < width, row < height else { return false }
        let index = (row * width + column) * 4
        return abs(Int(bytes[index]) - color.red) <= tolerance
            && abs(Int(bytes[index + 1]) - color.green) <= tolerance
            && abs(Int(bytes[index + 2]) - color.blue) <= tolerance
    }

    /// The numbered pins in `rect` (points): the areas of `waypoint` color, read on a grid of one point, joined by
    /// their edges, of a pin's size (its head is 28 pt wide, the whole pin about 40 pt tall); smaller red marks of the
    /// map's own (its place icons) are left out.
    func waypointPins(in rect: CGRect) -> [FoundPin] {
        let minX = max(0, Int(rect.minX))
        let maxX = min(Int(CGFloat(width) / scale) - 1, Int(rect.maxX) - 1)
        let minY = max(0, Int(rect.minY))
        let maxY = min(Int(CGFloat(height) / scale) - 1, Int(rect.maxY) - 1)
        guard minX < maxX, minY < maxY else { return [] }
        let columns = maxX - minX + 1
        let rows = maxY - minY + 1
        var mask = [Bool](repeating: false, count: columns * rows)
        for row in 0..<rows {
            for column in 0..<columns {
                mask[row * columns + column] = matches(
                    column: pixel(of: minX + column), row: pixel(of: minY + row),
                    color: .waypoint, tolerance: Self.pinTolerance
                )
            }
        }
        var pins: [FoundPin] = []
        var seen = [Bool](repeating: false, count: columns * rows)
        for start in mask.indices where mask[start] && !seen[start] {
            let area = Self.connectedArea(from: start, mask: mask, seen: &seen, columns: columns, rows: rows)
            let pin = FoundPin(
                minX: minX + area.minColumn, maxX: minX + area.maxColumn,
                minY: minY + area.minRow, maxY: minY + area.maxRow, cells: area.cells
            )
            let pinWidth = pin.maxX - pin.minX + 1
            let pinHeight = pin.maxY - pin.minY + 1
            if (16...44).contains(pinWidth), (24...52).contains(pinHeight), pin.cells >= 200 {
                pins.append(pin)
            }
        }
        return pins
    }

    /// The share of the samples along the segment from `start` to `end` (points), between a quarter and three
    /// quarters of its length, that have `color` within `radius` points: the pins at its ends are left out.
    func coverage(of color: TokenColor, from start: CGPoint, to end: CGPoint, radius: CGFloat = 4) -> Double {
        let samples = 11
        var hits = 0
        for index in 0..<samples {
            let fraction = 0.25 + 0.5 * CGFloat(index) / CGFloat(samples - 1)
            let point = CGPoint(x: start.x + (end.x - start.x) * fraction, y: start.y + (end.y - start.y) * fraction)
            if hasColor(color, near: point, radius: radius) { hits += 1 }
        }
        return Double(hits) / Double(samples)
    }

    /// The most frequent color in `rect` (points), and the color in it that contrasts most with that one: a surface and
    /// the text or icon on it. Nil when `rect` has no pixel of the screen.
    func surfaceAndContent(in rect: CGRect) -> (surface: TokenColor, content: TokenColor)? {
        let bounds = pixelBounds(of: rect)
        var counts: [Int: Int] = [:]
        for row in bounds.rows {
            for column in bounds.columns {
                let index = (row * width + column) * 4
                let value = Int(bytes[index]) << 16 | Int(bytes[index + 1]) << 8 | Int(bytes[index + 2])
                counts[value, default: 0] += 1
            }
        }
        guard let surface = counts.max(by: { $0.value < $1.value }).map({ TokenColor(rgb: $0.key) }) else { return nil }
        let content = counts.keys.map { TokenColor(rgb: $0) }
            .max { $0.contrast(with: surface) < $1.contrast(with: surface) }
        return content.map { (surface, $0) }
    }

    private func hasColor(_ color: TokenColor, near point: CGPoint, radius: CGFloat) -> Bool {
        let reach = Int(radius * scale)
        let centerColumn = Int(point.x * scale)
        let centerRow = Int(point.y * scale)
        for row in (centerRow - reach)...(centerRow + reach) {
            for column in (centerColumn - reach)...(centerColumn + reach)
            where matches(column: column, row: row, color: color, tolerance: Self.lineTolerance) {
                return true
            }
        }
        return false
    }

    private func pixel(of point: Int) -> Int { Int((CGFloat(point) + 0.5) * scale) }

    private func pixelBounds(of rect: CGRect) -> (rows: Range<Int>, columns: Range<Int>) {
        let left = max(0, min(width, Int(rect.minX * scale)))
        let right = max(left, min(width, Int(rect.maxX * scale)))
        let top = max(0, min(height, Int(rect.minY * scale)))
        let bottom = max(top, min(height, Int(rect.maxY * scale)))
        return (top..<bottom, left..<right)
    }

    private struct Area {
        var minColumn: Int
        var maxColumn: Int
        var minRow: Int
        var maxRow: Int
        var cells: Int
    }

    private static func connectedArea(
        from start: Int, mask: [Bool], seen: inout [Bool], columns: Int, rows: Int
    ) -> Area {
        var area = Area(
            minColumn: start % columns, maxColumn: start % columns, minRow: start / columns, maxRow: start / columns,
            cells: 0
        )
        var stack = [start]
        seen[start] = true
        while let cell = stack.popLast() {
            let column = cell % columns
            let row = cell / columns
            area.cells += 1
            area.minColumn = min(area.minColumn, column)
            area.maxColumn = max(area.maxColumn, column)
            area.minRow = min(area.minRow, row)
            area.maxRow = max(area.maxRow, row)
            let neighbours = [
                column > 0 ? cell - 1 : nil, column < columns - 1 ? cell + 1 : nil,
                row > 0 ? cell - columns : nil, row < rows - 1 ? cell + columns : nil
            ]
            for next in neighbours.compactMap({ $0 }) where mask[next] && !seen[next] {
                seen[next] = true
                stack.append(next)
            }
        }
        return area
    }

    private static let pinTolerance = 40
    private static let lineTolerance = 28
}

enum ScreenPixelsError: Error {
    case unreadable
}
