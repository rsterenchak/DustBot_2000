//
//  PaletteTests.swift
//  DustBotTests
//

import SwiftUI
import Testing
@testable import DustBot

struct PaletteTests {

    @Test
    func aHexColourSplitsIntoItsChannels() {
        let hex = Color(hex: 0x19B5A5)
        let components = Color(red: 0x19 / 255, green: 0xB5 / 255, blue: 0xA5 / 255)
        #expect(hex == components)
    }

    @Test
    func theAccentIsTheSameTealEveryScreenUsedBefore() {
        #expect(Color.accentTeal == Color(hex: 0x19B5A5))
    }
}
