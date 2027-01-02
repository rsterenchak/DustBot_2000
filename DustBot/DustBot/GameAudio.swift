//
//  GameAudio.swift
//  DustBot
//

import AVFoundation
import UIKit

/// The path every game sound takes to the speaker.
///
/// The app's audio session is put in the `.playback` category, so game sound
/// plays with the ring/silent switch on and follows the media volume. Every
/// sound is generated in code and played through an `AVAudioEngine`, which
/// follows that session; system sounds would not.
///
/// Three players feed the engine. The motor player carries the rev-up, the
/// running hum that follows it and the wind-down at the dock, so the motor is
/// one unbroken sound. The effects player carries the snap click, the pick-up,
/// the tune for a finished clean and the pop of a parcel opening, so a short
/// effect never cuts the hum off. The signals player carries the robot's own
/// notes, heading home and connecting to its dock, the dock emptying its bin,
/// and the squelch and ticks of sticky wheels, so they never cut a pick-up or
/// the tune short.
///
/// iOS stops the engine when headphones come or go, for a call, an alarm or
/// Siri, and in the background. A short sound simply starts it again, but the
/// hum has to be played again too, so every way back goes through
/// `restoreMotor` or `startEngine`, and `MotorState` says whether the hum is
/// wanted.
///
/// Sound is never allowed to stop play: if the session or the engine cannot be
/// set up, the game carries on in silence.
final class GameAudio {
    static let shared = GameAudio()

    /// The pitch the rev-up climbs to and the running hum holds.
    static let runningFrequency = 280.0
    /// How loud the motor tone is while running: well under the rev-up's
    /// peak, since the hum plays for minutes.
    static let runningLevel = 0.1
    /// How loud the airflow noise over the hum is.
    static let airflowLevel = 0.03

    private let engine = AVAudioEngine()
    private let effects = AVAudioPlayerNode()
    private let motor = AVAudioPlayerNode()
    private let signals = AVAudioPlayerNode()
    private let click = GameAudio.makeClick()
    private let pickUp = GameAudio.makePickUp()
    private let tune = GameAudio.makeTune()
    private let pop = GameAudio.makePop()
    private let headingHome = GameAudio.makeHeadingHome()
    private let connection = GameAudio.makeConnection()
    private let emptying = GameAudio.makeEmptying()
    private let squelch = GameAudio.makeSquelch()
    private let printTick = GameAudio.makePrintTick()
    private let revUp = GameAudio.makeRevUp()
    private let running = GameAudio.makeRunning()
    private let windDown = GameAudio.makeWindDown()
    private var motorState = MotorState()
    private var isWired = false

    /// Listens, for as long as the app runs, for iOS stopping the engine and
    /// for the end of an interruption. Both can arrive off the main thread,
    /// and the engine must not be touched from inside its own notification,
    /// so each only sends word to the main actor.
    private init() {
        let center = NotificationCenter.default
        center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { @Sendable _ in
            Task { @MainActor in GameAudio.shared.restoreMotor() }
        }
        center.addObserver(forName: AVAudioSession.interruptionNotification,
                           object: AVAudioSession.sharedInstance(), queue: nil) { @Sendable notification in
            guard let type = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  type == AVAudioSession.InterruptionType.ended.rawValue else { return }
            Task { @MainActor in GameAudio.shared.restoreMotor(soundWasLost: true) }
        }
    }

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
    /// swelling in and then settling to the running level at the end, where
    /// the running hum takes over. Mono, at the given sample rate.
    ///
    /// The pitch is nudged by under a hertz so the tone ends exactly on a
    /// whole cycle: the running hum starts at the top of a cycle, so the two
    /// join with no step between them.
    static func makeRevUp(sampleRate: Double = 44_100) -> AVAudioPCMBuffer? {
        let duration = 1.1
        let startFrequency = 70.0
        let endFrequency = runningFrequency
        let peakLevel = 0.35
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return nil }
        let frames = AVAudioFrameCount(duration * sampleRate)
        guard frames > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let samples = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frames
        let count = Int(frames)
        func step(_ frame: Int) -> Double {
            let progress = Double(frame) / Double(count)
            let frequency = startFrequency + (endFrequency - startFrequency) * progress * progress
            return 2 * .pi * frequency / sampleRate
        }
        // The phase is summed sample by sample so the climbing pitch stays
        // smooth, with an even correction that lands it on a whole cycle.
        let total = (0..<count).reduce(0) { $0 + step($1) }
        let correction = ((total / (2 * .pi)).rounded(.up) * 2 * .pi - total) / Double(count)
        var phase = 0.0
        for frame in 0..<count {
            let progress = Double(frame) / Double(count)
            let swell = min(1, progress / 0.15)
            let settle = min(1, (1 - progress) / 0.12)
            let level = swell * (runningLevel + (peakLevel - runningLevel) * settle)
            samples[frame] = Float(level * motorTone(phase))
            phase += step(frame) + correction
        }
        return buffer
    }

    /// The running hum: the motor tone held at the rev-up's final pitch, with
    /// a slow gentle pulse and soft airflow noise over it. One second long and
    /// made to loop: the tone, the pulse and the noise all repeat exactly, so
    /// the last sample leads into the first with no seam. Mono, at the given
    /// sample rate.
    static func makeRunning(sampleRate: Double = 44_100) -> AVAudioPCMBuffer? {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return nil }
        let frames = AVAudioFrameCount((runningLoopDuration * sampleRate).rounded())
        guard frames > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let samples = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frames
        let count = Int(frames)
        // Whole numbers of cycles per loop, so every part repeats exactly.
        let cycles = (runningFrequency * Double(count) / sampleRate).rounded()
        let pulses = 2.0
        let noise = airflow(frames: count)
        for frame in 0..<count {
            let position = Double(frame) / Double(count)
            let pulse = 1 + 0.08 * sin(2 * .pi * pulses * position)
            let tone = runningLevel * pulse * motorTone(2 * .pi * cycles * position)
            samples[frame] = Float(tone + airflowLevel * noise[frame])
        }
        return buffer
    }

    /// The motor stopping at the dock: the running hum's opening, with its
    /// pitch falling away and its volume dying out over half a second. It is
    /// queued to take over at the end of a pass of the running loop, so it
    /// starts exactly where the loop starts. Mono, at the given sample rate.
    static func makeWindDown(sampleRate: Double = 44_100) -> AVAudioPCMBuffer? {
        let duration = 0.5
        let endFrequency = 60.0
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return nil }
        let frames = AVAudioFrameCount(duration * sampleRate)
        let loopFrames = Int((runningLoopDuration * sampleRate).rounded())
        guard frames > 0, loopFrames > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let samples = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frames
        let count = Int(frames)
        let startFrequency = (runningFrequency * Double(loopFrames) / sampleRate).rounded() * sampleRate / Double(loopFrames)
        let noise = airflow(frames: loopFrames)
        var phase = 0.0
        for frame in 0..<count {
            let progress = Double(frame) / Double(count)
            let fade = (1 - progress) * (1 - progress)
            let tone = runningLevel * motorTone(phase)
            samples[frame] = Float(fade * (tone + airflowLevel * noise[frame % loopFrames]))
            let frequency = startFrequency + (endFrequency - startFrequency) * progress
            phase += 2 * .pi * frequency / sampleRate
        }
        return buffer
    }

    /// A soft pick-up: a quick upward chirp with a puff of air, gone within a
    /// fifth of a second. Mono, at the given sample rate.
    static func makePickUp(sampleRate: Double = 44_100) -> AVAudioPCMBuffer? {
        let duration = 0.18
        let startFrequency = 420.0
        let endFrequency = 950.0
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return nil }
        let frames = AVAudioFrameCount(duration * sampleRate)
        guard frames > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let samples = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frames
        let count = Int(frames)
        let noise = airflow(frames: count)
        var phase = 0.0
        for frame in 0..<count {
            let progress = Double(frame) / Double(count)
            phase += 2 * .pi * (startFrequency + (endFrequency - startFrequency) * progress) / sampleRate
            // A fast soft attack, then a smooth fall to silence.
            let envelope = min(1, progress / 0.08) * (1 - progress) * (1 - progress)
            samples[frame] = Float(envelope * (0.3 * sin(phase) + 0.08 * noise[frame]))
        }
        return buffer
    }

    /// The notes of the tune for a finished clean, as (pitch in hertz, when
    /// it starts in seconds). The first three are a bright chime climbing a
    /// major chord; the phrase then keeps rising to the high C, which is held.
    static let tuneNotes: [(frequency: Double, start: Double)] = [
        (1_046.5, 0.0),  // C6
        (1_318.5, 0.14), // E6
        (1_568.0, 0.28), // G6
        (1_760.0, 0.5),  // A6
        (1_975.5, 0.7),  // B6
        (2_093.0, 0.95), // C7
    ]

    /// A happy tune for catching the last mess: bell-like notes rising one
    /// after another, each ringing on under the next, the last one held and
    /// dying away by about two and a half seconds. It plays once and never
    /// loops. Mono, at the given sample rate.
    static func makeTune(sampleRate: Double = 44_100) -> AVAudioPCMBuffer? {
        let duration = 2.5
        let decay = 5.0
        // The last note rings on much longer than the rest.
        let lastDecay = 2.2
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return nil }
        let frames = AVAudioFrameCount(duration * sampleRate)
        guard frames > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let samples = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frames
        let count = Int(frames)
        let last = tuneNotes.count - 1
        for frame in 0..<count {
            let time = Double(frame) / sampleRate
            // Fade the very end to silence so the last note never clicks off.
            let tail = min(1, Double(count - frame) / (0.2 * sampleRate))
            var value = 0.0
            for (index, note) in tuneNotes.enumerated() {
                let local = time - note.start
                guard local >= 0 else { continue }
                let attack = min(1, local / 0.005)
                let bell = sin(2 * .pi * note.frequency * local) + 0.3 * sin(2 * .pi * 2 * note.frequency * local)
                value += 0.17 * attack * exp(-(index == last ? lastDecay : decay) * local) * bell
            }
            samples[frame] = Float(tail * value)
        }
        return buffer
    }

    /// A short bright pop for a parcel opening: a burst of air with a tone
    /// that leaps up and dies away within a quarter of a second. Mono, at
    /// the given sample rate.
    static func makePop(sampleRate: Double = 44_100) -> AVAudioPCMBuffer? {
        let duration = 0.22
        let startFrequency = 300.0
        let endFrequency = 1_200.0
        let decay = 22.0
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return nil }
        let frames = AVAudioFrameCount(duration * sampleRate)
        guard frames > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let samples = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frames
        let count = Int(frames)
        let noise = airflow(frames: count)
        var phase = 0.0
        for frame in 0..<count {
            let time = Double(frame) / sampleRate
            let progress = Double(frame) / Double(count)
            // The pitch leaps up in the first few hundredths of a second.
            let sweep = 1 - exp(-40 * time)
            phase += 2 * .pi * (startFrequency + (endFrequency - startFrequency) * sweep) / sampleRate
            let attack = min(1, time / 0.003)
            let tail = min(1, (1 - progress) / 0.1)
            let tone = 0.45 * sin(phase)
            let puff = 0.25 * noise[frame] * exp(-60 * time)
            samples[frame] = Float(attack * tail * exp(-decay * time) * (tone + puff))
        }
        return buffer
    }

    /// The notes of the heading-home sound, as (pitch in hertz, when it
    /// starts in seconds). None is a note of the tune or within the pick-up's
    /// chirp, so each moment is told apart by ear.
    static let headingHomeNotes: [(frequency: Double, start: Double)] = [
        (987.8, 0.0),    // B5
        (1_244.5, 0.1),  // D sharp 6
    ]

    /// The notes of the connection chime, written as the heading-home sound's
    /// are and kept apart from the tune and the pick-up in the same way.
    static let connectionNotes: [(frequency: Double, start: Double)] = [
        (1_480.0, 0.0),  // F sharp 6
        (1_864.7, 0.1),  // A sharp 6
        (2_217.5, 0.2),  // C sharp 7
    ]

    /// The robot answering the home button: two soft plain notes, the second
    /// higher, gone in a quarter of a second. Mono, at the given sample rate.
    static func makeHeadingHome(sampleRate: Double = 44_100) -> AVAudioPCMBuffer? {
        makeNotes(headingHomeNotes, duration: 0.25, level: 0.22, overtone: 0,
                  attack: 0.015, decay: 10, tail: 0.06, sampleRate: sampleRate)
    }

    /// The robot connecting to its dock: three bright bell-like notes rising
    /// quickly, the last ringing away in just over half a second, before the
    /// dock starts to empty the bin. Mono, at the given sample rate.
    static func makeConnection(sampleRate: Double = 44_100) -> AVAudioPCMBuffer? {
        makeNotes(connectionNotes, duration: 0.55, level: 0.2, overtone: 0.3,
                  attack: 0.005, decay: 7, tail: 0.15, sampleRate: sampleRate)
    }

    /// The dock sucking the dust bin empty: a rush of the motor's airflow that
    /// swells and dies away, lasting as long as the bin takes to empty. Mono,
    /// at the given sample rate.
    static func makeEmptying(sampleRate: Double = 44_100) -> AVAudioPCMBuffer? {
        let duration = DockingHold.emptyingEnd - DockingHold.emptyingStart
        let level = 0.6
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return nil }
        let frames = AVAudioFrameCount(duration * sampleRate)
        guard frames > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let samples = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frames
        let count = Int(frames)
        let noise = airflow(frames: count)
        for frame in 0..<count {
            // Silent at both ends and loudest half-way.
            let swell = sin(.pi * Double(frame) / Double(count))
            samples[frame] = Float(level * swell * swell * noise[frame])
        }
        return buffer
    }

    /// The robot driving into a sticky spill: a short soft wet sound, a falling
    /// tone and a puff of air that both wobble as they die away. Mono, at the
    /// given sample rate.
    static func makeSquelch(sampleRate: Double = 44_100) -> AVAudioPCMBuffer? {
        let duration = 0.25
        let startFrequency = 520.0
        let endFrequency = 220.0
        let wobbleRate = 16.0
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return nil }
        let frames = AVAudioFrameCount(duration * sampleRate)
        guard frames > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let samples = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frames
        let count = Int(frames)
        let noise = airflow(frames: count)
        var phase = 0.0
        for frame in 0..<count {
            let time = Double(frame) / sampleRate
            let progress = Double(frame) / Double(count)
            // The wobble in pitch and loudness is what makes it sound wet.
            let wobble = sin(2 * .pi * wobbleRate * time)
            let frequency = (startFrequency + (endFrequency - startFrequency) * progress) * (1 + 0.3 * wobble)
            phase += 2 * .pi * frequency / sampleRate
            let envelope = min(1, time / 0.015) * (1 - progress) * (1 - progress) * (0.75 + 0.25 * wobble)
            samples[frame] = Float(envelope * (0.32 * sin(phase) + 0.25 * noise[frame]))
        }
        return buffer
    }

    /// The pitch of the tick for each wheel print, in hertz: below the whole
    /// of the pick-up's chirp, so making mess never sounds like catching it.
    static let printTickFrequency = 360.0

    /// Sticky wheels laying a print: a very short quiet click. Mono, at the
    /// given sample rate.
    static func makePrintTick(sampleRate: Double = 44_100) -> AVAudioPCMBuffer? {
        makeNotes([(printTickFrequency, 0)], duration: 0.05, level: 0.22, overtone: 0.3,
                  attack: 0.002, decay: 60, tail: 0.01, sampleRate: sampleRate)
    }

    /// A run of notes, each ringing on under the next. `overtone` is how
    /// strong the octave over each note is, `attack` how many seconds a note
    /// takes to swell in, `decay` how fast it dies away, and `tail` how many
    /// seconds at the very end fade to silence.
    private static func makeNotes(_ notes: [(frequency: Double, start: Double)], duration: Double, level: Double,
                                  overtone: Double, attack: Double, decay: Double, tail: Double,
                                  sampleRate: Double) -> AVAudioPCMBuffer? {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return nil }
        let frames = AVAudioFrameCount(duration * sampleRate)
        guard frames > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let samples = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frames
        let count = Int(frames)
        for frame in 0..<count {
            let time = Double(frame) / sampleRate
            let fade = min(1, Double(count - frame) / (tail * sampleRate))
            var value = 0.0
            for note in notes where time >= note.start {
                let local = time - note.start
                let phase = 2 * .pi * note.frequency * local
                value += min(1, local / attack) * exp(-decay * local) * (sin(phase) + overtone * sin(2 * phase))
            }
            samples[frame] = Float(level * fade * value)
        }
        return buffer
    }

    /// How long one pass of the running loop lasts, in seconds. It is also the
    /// longest the wind-down can wait for the loop to come round.
    private static let runningLoopDuration = 1.0

    /// The buzzy motor tone at a given phase: the fundamental with two weaker
    /// overtones. Zero at the top of every cycle.
    private static func motorTone(_ phase: Double) -> Double {
        sin(phase) + 0.45 * sin(2 * phase) + 0.25 * sin(3 * phase)
    }

    /// Soft airflow noise that loops: white noise from a fixed seed, smoothed
    /// by a gentle low-pass filter run round the buffer twice so its end
    /// flows into its start, scaled to a peak of one, and turned to begin at
    /// a crossing through zero.
    private static func airflow(frames: Int) -> [Double] {
        guard frames > 0 else { return [] }
        var seed: UInt64 = 0x2545_F491_4F6C_DD1D
        let white = (0..<frames).map { _ -> Double in
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(seed >> 11) / Double(1 << 53) * 2 - 1
        }
        let smoothing = 0.9
        var level = 0.0
        var smooth = [Double](repeating: 0, count: frames)
        for pass in 0..<2 {
            for frame in 0..<frames {
                level = smoothing * level + (1 - smoothing) * white[frame]
                if pass == 1 { smooth[frame] = level }
            }
        }
        let peak = smooth.map(abs).max() ?? 0
        guard peak > 0 else { return smooth }
        let start = (0..<frames).min { abs(smooth[$0]) < abs(smooth[$1]) } ?? 0
        return (0..<frames).map { smooth[($0 + start) % frames] / peak }
    }

    /// Plays the snap click at once. Does nothing if audio is unavailable.
    func playClick() {
        play(click, on: effects)
    }

    /// Plays the pick-up once for each mess just cleaned, one after another.
    /// The running hum carries on underneath. Does nothing if audio is
    /// unavailable.
    func playPickUp(times: Int = 1) {
        guard let pickUp, times > 0, startEngine(format: pickUp.format) else { return }
        effects.scheduleBuffer(pickUp, at: nil, options: .interrupts)
        for _ in 1..<times {
            effects.scheduleBuffer(pickUp, at: nil)
        }
        if !effects.isPlaying { effects.play() }
    }

    /// Plays the tune for catching the last mess once, after any pick-up
    /// still sounding, over the running hum. Does nothing if audio is
    /// unavailable.
    func playTune() {
        guard let tune, startEngine(format: tune.format) else { return }
        effects.scheduleBuffer(tune, at: nil)
        if !effects.isPlaying { effects.play() }
    }

    /// Plays the pop of a parcel opening at once. Does nothing if audio is
    /// unavailable.
    func playPop() {
        play(pop, on: effects)
    }

    /// Plays the two notes of the home button at once, over anything else
    /// sounding. Does nothing if audio is unavailable.
    func playHeadingHome() {
        play(headingHome, on: signals)
    }

    /// Plays the chime of the robot connecting to its dock at once, over
    /// anything else sounding. Does nothing if audio is unavailable.
    func playConnection() {
        play(connection, on: signals)
    }

    /// Plays the rush of air of the dock emptying the bin at once, over
    /// anything else sounding. Does nothing if audio is unavailable.
    func playEmptying() {
        play(emptying, on: signals)
    }

    /// Plays the squelch of the robot driving into a spill at once, over any
    /// pick-up sounding. Does nothing if audio is unavailable.
    func playSquelch() {
        play(squelch, on: signals)
    }

    /// Plays the tick of a wheel print being laid at once, over any pick-up
    /// sounding. Does nothing if audio is unavailable.
    func playPrintTick() {
        play(printTick, on: signals)
    }

    /// Starts the motor: the rev-up, then the running hum on loop straight
    /// after it, queued together so there is no gap. Does nothing if audio is
    /// unavailable.
    func startMotor() {
        guard let revUp, let running, motorState.start(), wakeEngine(format: revUp.format) else { return }
        motor.scheduleBuffer(revUp, at: nil, options: .interrupts)
        motor.scheduleBuffer(running, at: nil, options: .loops)
        if !motor.isPlaying { motor.play() }
        motorState.regainSound()
    }

    /// Brings the hum back, without the rev-up, if the motor should be running
    /// and iOS has stopped its sound. Pass true for `soundWasLost` when the
    /// sound is known to have been cut off, whatever the engine says. While
    /// sound still cannot play, as during a call, the hum stays wanted and the
    /// next time this is called tries again.
    func restoreMotor(soundWasLost: Bool = false) {
        if soundWasLost || !engine.isRunning { motorState.loseSound() }
        guard let running, motorState.wantsHumBack(isInBackground: isInBackground) else { return }
        // An interruption leaves the session inactive. If this fails, the
        // engine fails to start as well.
        try? AVAudioSession.sharedInstance().setActive(true)
        guard wakeEngine(format: running.format) else { return }
        playHum(running)
    }

    /// Winds the motor down because the robot is back on its dock. The
    /// wind-down takes over when the running loop next comes round.
    func windDownMotor() {
        guard motorState.dock() else { return }
        guard let windDown, engine.isRunning else {
            motor.stop()
            return
        }
        motor.scheduleBuffer(windDown, at: nil, options: .interruptsAtLoop)
    }

    /// Silences the motor at once because the clean ended some way other than
    /// docking. A wind-down already under way is left to finish.
    func stopMotor() {
        guard motorState.stop() else { return }
        motor.stop()
    }

    /// Plays `buffer` on `player` now, cutting short only what that player was
    /// still playing.
    private func play(_ buffer: AVAudioPCMBuffer?, on player: AVAudioPlayerNode) {
        guard let buffer, startEngine(format: buffer.format) else { return }
        player.scheduleBuffer(buffer, at: nil, options: .interrupts)
        if !player.isPlaying { player.play() }
    }

    /// Plays the running hum on loop from its start, in place of anything the
    /// motor player still held, so it never sounds twice over itself.
    private func playHum(_ running: AVAudioPCMBuffer) {
        motor.stop()
        motor.scheduleBuffer(running, at: nil, options: .loops)
        motor.play()
        motorState.regainSound()
    }

    private var isInBackground: Bool {
        UIApplication.shared.applicationState == .background
    }

    /// Gets the engine going for a short sound. If iOS had stopped it under a
    /// running motor, the hum comes back along with that sound.
    private func startEngine(format: AVAudioFormat) -> Bool {
        guard wakeEngine(format: format) else { return false }
        if let running, motorState.wantsHumBack(isInBackground: isInBackground) { playHum(running) }
        return true
    }

    /// Wires the players in on first use and (re)starts the engine, which
    /// the system stops after an interruption or a route change. A stopped
    /// engine is left alone in the background. Starting it again drops what
    /// the motor player still held, so an old hum or wind-down never carries
    /// on by itself.
    private func wakeEngine(format: AVAudioFormat) -> Bool {
        if !isWired {
            for player in [effects, motor, signals] {
                engine.attach(player)
                engine.connect(player, to: engine.mainMixerNode, format: format)
            }
            isWired = true
        }
        if engine.isRunning { return true }
        motorState.loseSound()
        motor.stop()
        guard !isInBackground else { return false }
        do {
            try engine.start()
            return true
        } catch {
            return false
        }
    }
}

/// Where the motor sound is in a clean: silent, running (the rev-up and the
/// hum), or winding down at the dock. It decides which requests reach the
/// player, so a wind-down is never cut short and a stopped motor never winds
/// down. It also remembers when iOS has cut off a running motor's sound, and
/// so whether the hum must be played again.
struct MotorState: Equatable {
    enum Phase: Equatable {
        case silent
        case running
        case windingDown
    }

    private(set) var phase: Phase = .silent
    /// Whether the motor is running but its sound has been cut off.
    private(set) var hasLostSound = false

    /// The start button was pressed. Returns whether the motor should start:
    /// false while it is already running.
    @discardableResult
    mutating func start() -> Bool {
        guard phase != .running else { return false }
        phase = .running
        hasLostSound = false
        return true
    }

    /// The robot docked. Returns whether the motor should wind down: only a
    /// running motor does.
    @discardableResult
    mutating func dock() -> Bool {
        guard phase == .running else { return false }
        phase = .windingDown
        hasLostSound = false
        return true
    }

    /// The clean ended without docking. Returns whether the motor should be
    /// cut off: only a running motor is, so a wind-down plays out.
    @discardableResult
    mutating func stop() -> Bool {
        guard phase == .running else { return false }
        phase = .silent
        hasLostSound = false
        return true
    }

    /// iOS stopped the sound. Only a running motor has a hum to miss.
    mutating func loseSound() {
        guard phase == .running else { return }
        hasLostSound = true
    }

    /// The motor can be heard again.
    mutating func regainSound() {
        hasLostSound = false
    }

    /// Whether the hum must be played again now: the motor is still running,
    /// its sound was cut off, and the app is not in the background.
    func wantsHumBack(isInBackground: Bool) -> Bool {
        phase == .running && hasLostSound && !isInBackground
    }
}
