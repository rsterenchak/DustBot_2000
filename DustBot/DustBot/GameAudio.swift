//
//  GameAudio.swift
//  DustBot
//

import AVFoundation

/// The path every game sound takes to the speaker.
///
/// The app's audio session is put in the `.playback` category, so game sound
/// plays with the ring/silent switch on and follows the media volume. Short
/// effects such as the snap click and the rev-up are generated in code and
/// played through an `AVAudioEngine`, which follows that session; system
/// sounds would not.
///
/// Sound is never allowed to stop play: if the session or the engine cannot be
/// set up, the game carries on in silence.
final class GameAudio {
    static let shared = GameAudio()

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let click = GameAudio.makeClick()
    private let revUp = GameAudio.makeRevUp()
    private var isWired = false

    /// Puts the shared audio session in the `.playback` category and
    /// activates it. Returns whether that worked; a failure leaves the app
    /// running without game sound.
    @discardableResult
    static func configureSession(_ session: AVAudioSession = .sharedInstance()) -> Bool {
        do {
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
            return true
        } catch {
            return false
        }
    }

    /// A short mechanical click: a high tone that dies away within a few
    /// hundredths of a second. Mono, at the given sample rate.
    static func makeClick(sampleRate: Double = 44_100) -> AVAudioPCMBuffer? {
        let duration = 0.04
        let frequency = 1_800.0
        let decay = 120.0
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return nil }
        let frames = AVAudioFrameCount(duration * sampleRate)
        guard frames > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let samples = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frames
        for frame in 0..<Int(frames) {
            let time = Double(frame) / sampleRate
            samples[frame] = Float(0.6 * exp(-decay * time) * sin(2 * .pi * frequency * time))
        }
        return buffer
    }

    /// A motor spinning up: a low hum whose pitch climbs over about a second,
    /// swelling in and then easing off at the end. Mono, at the given sample
    /// rate.
    static func makeRevUp(sampleRate: Double = 44_100) -> AVAudioPCMBuffer? {
        let duration = 1.1
        let startFrequency = 70.0
        let endFrequency = 280.0
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return nil }
        let frames = AVAudioFrameCount(duration * sampleRate)
        guard frames > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let samples = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frames
        // The phase is summed sample by sample so the climbing pitch stays smooth.
        var phase = 0.0
        for frame in 0..<Int(frames) {
            let progress = Double(frame) / Double(frames)
            let frequency = startFrequency + (endFrequency - startFrequency) * progress * progress
            phase += 2 * .pi * frequency / sampleRate
            let swell = min(1, progress / 0.15) * min(1, (1 - progress) / 0.12)
            // A buzzy motor tone: the fundamental with two weaker overtones.
            let tone = sin(phase) + 0.45 * sin(2 * phase) + 0.25 * sin(3 * phase)
            samples[frame] = Float(0.35 * swell * tone)
        }
        return buffer
    }

    /// Plays the snap click at once. Does nothing if audio is unavailable.
    func playClick() {
        play(click)
    }

    /// Plays the rev-up at once. Does nothing if audio is unavailable.
    func playRevUp() {
        play(revUp)
    }

    private func play(_ buffer: AVAudioPCMBuffer?) {
        guard let buffer, startEngine(format: buffer.format) else { return }
        player.scheduleBuffer(buffer, at: nil, options: .interrupts)
        if !player.isPlaying { player.play() }
    }

    /// Wires the player in on first use and (re)starts the engine, which the
    /// system stops after an interruption or a route change.
    private func startEngine(format: AVAudioFormat) -> Bool {
        if !isWired {
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            isWired = true
        }
        if engine.isRunning { return true }
        do {
            try engine.start()
            return true
        } catch {
            return false
        }
    }
}
