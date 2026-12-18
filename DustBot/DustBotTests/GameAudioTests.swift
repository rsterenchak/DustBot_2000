//
//  GameAudioTests.swift
//  DustBotTests
//

import AVFoundation
import Testing
@testable import DustBot

@MainActor
struct GameAudioTests {

    @Test
    func setupPutsTheSessionInThePlaybackCategory() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.soloAmbient)
        #expect(GameAudio.configureSession(session))
        #expect(session.category == .playback)
    }

    @Test
    func theClickIsNonEmptyAndShort() throws {
        let click = try #require(GameAudio.makeClick())
        #expect(click.frameLength > 0)
        let seconds = Double(click.frameLength) / click.format.sampleRate
        #expect(seconds < 0.5)
    }

    @Test
    func theClickIsAudible() throws {
        let click = try #require(GameAudio.makeClick())
        let samples = try #require(click.floatChannelData?[0])
        let peak = (0..<Int(click.frameLength)).map { abs(samples[$0]) }.max() ?? 0
        #expect(peak > 0.1)
        #expect(peak <= 1)
    }
}
