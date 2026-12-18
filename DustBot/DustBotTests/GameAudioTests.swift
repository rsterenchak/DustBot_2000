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

@MainActor
struct RevUpSoundTests {

    @Test
    func theRevUpLastsAboutASecond() throws {
        let revUp = try #require(GameAudio.makeRevUp())
        let seconds = Double(revUp.frameLength) / revUp.format.sampleRate
        #expect(seconds > 0.5)
        #expect(seconds < 2)
    }

    @Test
    func theRevUpIsAudibleAndNeverClips() throws {
        let revUp = try #require(GameAudio.makeRevUp())
        let samples = try #require(revUp.floatChannelData?[0])
        let peak = (0..<Int(revUp.frameLength)).map { abs(samples[$0]) }.max() ?? 0
        #expect(peak > 0.1)
        #expect(peak <= 1)
    }

    @Test
    func theRevUpPlaysThroughTheSameFormatAsTheClick() throws {
        let revUp = try #require(GameAudio.makeRevUp())
        let click = try #require(GameAudio.makeClick())
        #expect(revUp.format == click.format)
    }
}
