//
//  Palette.swift
//  DustBot
//

import SwiftUI

extension Color {
    /// A colour written as 0xRRGGBB.
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }

    /// The teal accent every screen shares: power lights, glows, highlighted
    /// outlines and the route the robot is sent along.
    static let accentTeal = Color(hex: Palette.accentTealHex)
}

enum Palette {
    /// The teal accent as 0xRRGGBB, for colours drawn outside SwiftUI such
    /// as the Camera view's 3D scene.
    static let accentTealHex: UInt32 = 0x19B5A5
}
