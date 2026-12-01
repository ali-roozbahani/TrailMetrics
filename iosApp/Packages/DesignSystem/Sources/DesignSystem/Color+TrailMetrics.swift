//
//  Color+TrailMetrics.swift
//  DesignSystem
//

import SwiftUI

private extension Double {
    init(hex8Bit value: Int) {
        self = Double(value) / 255
    }
}

public extension Color {
    // TrailMetrics brand colors, matching androidApp's Color.kt (light theme values).
    static let trailGreen = Color(
        red: Double(hex8Bit: 0x2E), green: Double(hex8Bit: 0x7D), blue: Double(hex8Bit: 0x32)
    )
    static let trailRed = Color(
        red: Double(hex8Bit: 0xC6), green: Double(hex8Bit: 0x28), blue: Double(hex8Bit: 0x28)
    )
    static let trailAmber = Color(
        red: Double(hex8Bit: 0xF9), green: Double(hex8Bit: 0xA8), blue: Double(hex8Bit: 0x25)
    )
}
