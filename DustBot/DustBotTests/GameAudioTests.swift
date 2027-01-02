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
    func thePopIsNonEmptyAndUnderHalfASecond() throws {
        let pop = try #require(GameAudio.makePop())
        #expect(pop.frameLength > 0)
        let seconds = Double(pop.frameLength) / pop.format.sampleRate
        #expect(seconds < 0.5)
    }

    @Test
    func thePopIsAudibleAndNeverClips() throws {
        let pop = try #require(GameAudio.makePop())
        let samples = try #require(pop.floatChannelData?[0])
        let peak = (0..<Int(pop.frameLength)).map { abs(samples[$0]) }.max() ?? 0
        #expect(peak > 0.1)
        #expect(peak <= 1)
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

/// The samples of a mono buffer as an array.
private func samples(of buffer: AVAudioPCMBuffer) throws -> [Float] {
    let channel = try #require(buffer.floatChannelData?[0])
    return (0..<Int(buffer.frameLength)).map { channel[$0] }
}

/// The largest jump between one sample and the next inside a buffer.
private func largestStep(in values: [Float]) -> Float {
    zip(values, values.dropFirst()).map { abs($1 - $0) }.max() ?? 0
}

@MainActor
struct RunningSoundTests {

    @Test
    func theLoopLastsBetweenOneAndThreeSeconds() throws {
        let running = try #require(GameAudio.makeRunning())
        let seconds = Double(running.frameLength) / running.format.sampleRate
        #expect(seconds >= 1)
        #expect(seconds <= 3)
    }

    @Test
    func theLoopsLastSampleLeadsIntoItsFirstWithoutAJump() throws {
        let values = try samples(of: try #require(GameAudio.makeRunning()))
        let first = try #require(values.first)
        let last = try #require(values.last)
        let wrap = abs(first - last)
        #expect(wrap <= largestStep(in: values))
        #expect(wrap < 0.05)
    }

    @Test
    func theRevUpLeadsIntoTheLoopWithoutAJump() throws {
        let revUp = try samples(of: try #require(GameAudio.makeRevUp()))
        let running = try samples(of: try #require(GameAudio.makeRunning()))
        let join = abs(try #require(running.first) - (try #require(revUp.last)))
        #expect(join <= largestStep(in: running))
    }

    @Test
    func theLoopIsAudibleButClearlyQuieterThanTheRevUp() throws {
        let revUpPeak = try samples(of: try #require(GameAudio.makeRevUp())).map(abs).max() ?? 0
        let runningPeak = try samples(of: try #require(GameAudio.makeRunning())).map(abs).max() ?? 0
        #expect(runningPeak > 0.05)
        #expect(runningPeak < revUpPeak * 0.6)
    }

    @Test
    func theWindDownLastsAboutHalfASecondAndEndsSilent() throws {
        let windDown = try #require(GameAudio.makeWindDown())
        let seconds = Double(windDown.frameLength) / windDown.format.sampleRate
        #expect(seconds > 0.3)
        #expect(seconds < 0.8)
        let values = try samples(of: windDown)
        #expect(abs(try #require(values.last)) < 0.01)
    }

    @Test
    func theWindDownStartsWhereTheLoopStarts() throws {
        let windDown = try samples(of: try #require(GameAudio.makeWindDown()))
        let running = try samples(of: try #require(GameAudio.makeRunning()))
        let join = abs(try #require(windDown.first) - (try #require(running.last)))
        #expect(join <= largestStep(in: running))
    }

    @Test
    func everyMotorSoundPlaysThroughTheSameFormat() throws {
        let click = try #require(GameAudio.makeClick())
        #expect(try #require(GameAudio.makeRunning()).format == click.format)
        #expect(try #require(GameAudio.makeWindDown()).format == click.format)
        #expect(try #require(GameAudio.makePickUp()).format == click.format)
    }
}

@MainActor
struct PickUpSoundTests {

    @Test
    func thePickUpIsNonEmptyAndUnderHalfASecond() throws {
        let pickUp = try #require(GameAudio.makePickUp())
        #expect(pickUp.frameLength > 0)
        let seconds = Double(pickUp.frameLength) / pickUp.format.sampleRate
        #expect(seconds < 0.5)
    }

    @Test
    func thePickUpIsAudibleAndNeverClips() throws {
        let peak = try samples(of: try #require(GameAudio.makePickUp())).map(abs).max() ?? 0
        #expect(peak > 0.1)
        #expect(peak <= 1)
    }
}

@MainActor
struct TuneSoundTests {

    @Test
    func theTuneIsNonEmptyAndBetweenTwoAndThreeSecondsLong() throws {
        let tune = try #require(GameAudio.makeTune())
        #expect(tune.frameLength > 0)
        let seconds = Double(tune.frameLength) / tune.format.sampleRate
        #expect(seconds >= 2)
        #expect(seconds <= 3)
    }

    @Test
    func theTuneIsAPhraseOfFiveOrSixRisingNotes() {
        let notes = GameAudio.tuneNotes
        #expect((5...6).contains(notes.count))
        for (earlier, later) in zip(notes, notes.dropFirst()) {
            #expect(later.frequency > earlier.frequency)
            #expect(later.start > earlier.start)
        }
    }

    @Test
    func theTuneIsAudibleAndNeverClips() throws {
        let peak = try samples(of: try #require(GameAudio.makeTune())).map(abs).max() ?? 0
        #expect(peak > 0.1)
        #expect(peak <= 1)
    }

    @Test
    func theTuneIsStillSoundingNearItsEndAndEndsInSilence() throws {
        let tune = try #require(GameAudio.makeTune())
        let values = try samples(of: tune)
        let rate = Int(tune.format.sampleRate)
        // The held last note still rings two seconds in.
        let late = values[(2 * rate)..<(2 * rate + rate / 10)].map(abs).max() ?? 0
        #expect(late > 0.005)
        #expect(abs(values.last ?? 1) < 0.001)
    }

    @Test
    func theTunePlaysThroughTheSameFormatAsTheClick() throws {
        let tune = try #require(GameAudio.makeTune())
        #expect(tune.format == (try #require(GameAudio.makeClick())).format)
    }
}

@MainActor
struct HomeAndDockSoundTests {

    /// Checks what both sounds share: the length asked for, loud enough to
    /// hear without passing full scale, and no click at either end.
    private func check(_ buffer: AVAudioPCMBuffer, lasts expected: Double) throws {
        let seconds = Double(buffer.frameLength) / buffer.format.sampleRate
        #expect(abs(seconds - expected) <= 0.05)
        let values = try samples(of: buffer)
        let peak = values.map(abs).max() ?? 0
        #expect(peak > 0.1)
        #expect(peak <= 1)
        #expect(abs(try #require(values.first)) < 0.001)
        #expect(abs(try #require(values.last)) < 0.001)
        #expect(buffer.format == (try #require(GameAudio.makeClick())).format)
    }

    @Test
    func theHeadingHomeSoundIsShortAudibleAndClickFree() throws {
        try check(try #require(GameAudio.makeHeadingHome()), lasts: 0.25)
    }

    @Test
    func theConnectionChimeIsShortAudibleAndClickFree() throws {
        try check(try #require(GameAudio.makeConnection()), lasts: 0.6)
    }

    @Test
    func theHeadingHomeSoundIsSofterThanTheConnectionChime() throws {
        let soft = try samples(of: try #require(GameAudio.makeHeadingHome())).map(abs).max() ?? 0
        let bright = try samples(of: try #require(GameAudio.makeConnection())).map(abs).max() ?? 0
        #expect(soft < bright)
    }

    @Test
    func bothRiseOnNotesOfTheirOwn() {
        #expect(GameAudio.headingHomeNotes.count == 2)
        #expect(GameAudio.connectionNotes.count == 3)
        for notes in [GameAudio.headingHomeNotes, GameAudio.connectionNotes] {
            for (earlier, later) in zip(notes, notes.dropFirst()) {
                #expect(later.frequency > earlier.frequency)
                #expect(later.start > earlier.start)
            }
        }
        let own = (GameAudio.headingHomeNotes + GameAudio.connectionNotes).map(\.frequency)
        #expect(Set(own).count == own.count)
        for frequency in own {
            // At least most of a semitone from every note of the tune, and
            // outside the pick-up's chirp from 420 to 950 hertz.
            #expect(GameAudio.tuneNotes.allSatisfy { abs(12 * log2(frequency / $0.frequency)) > 0.9 })
            #expect(!(420...950).contains(frequency))
        }
    }

    @Test
    func theEmptyingIsARushOfAirAudibleAndClickFree() throws {
        try check(try #require(GameAudio.makeEmptying()), lasts: 0.7)
    }

    @Test
    func theEmptyingSwellsThenDiesAway() throws {
        let values = try samples(of: try #require(GameAudio.makeEmptying()))
        let fifth = values.count / 5
        /// How loud one fifth of the sound is, by its root mean square.
        func loudness(_ part: Int) -> Double {
            let slice = values[(part * fifth)..<((part + 1) * fifth)]
            return (slice.reduce(0) { $0 + Double($1 * $1) } / Double(fifth)).squareRoot()
        }
        #expect(loudness(2) > 2 * loudness(0))
        #expect(loudness(2) > 2 * loudness(4))
    }

    @Test
    func theEmptyingWaitsForTheChimeAndFitsInItsOwnTime() throws {
        let chime = try #require(GameAudio.makeConnection())
        let chimeLength = Double(chime.frameLength) / chime.format.sampleRate
        #expect(DockingHold.chimeStart == 0.35)
        #expect(DockingHold.emptyingStart >= DockingHold.chimeStart + chimeLength)

        let emptying = try #require(GameAudio.makeEmptying())
        let emptyingLength = Double(emptying.frameLength) / emptying.format.sampleRate
        #expect(DockingHold.emptyingStart + emptyingLength <= DockingHold.tickStart + 0.001)
    }
}

@MainActor
struct StickySoundTests {

    /// Checks what both sounds share: the length asked for, loud enough to
    /// hear without passing full scale, and no click at either end.
    private func check(_ buffer: AVAudioPCMBuffer, lasts expected: Double) throws {
        let seconds = Double(buffer.frameLength) / buffer.format.sampleRate
        #expect(abs(seconds - expected) <= 0.02)
        let values = try samples(of: buffer)
        let peak = values.map(abs).max() ?? 0
        #expect(peak > 0.1)
        #expect(peak <= 1)
        #expect(abs(try #require(values.first)) < 0.001)
        #expect(abs(try #require(values.last)) < 0.001)
        #expect(buffer.format == (try #require(GameAudio.makeClick())).format)
    }

    @Test
    func theSquelchIsShortAudibleAndClickFree() throws {
        try check(try #require(GameAudio.makeSquelch()), lasts: 0.25)
    }

    @Test
    func thePrintTickIsVeryShortAudibleAndClickFree() throws {
        try check(try #require(GameAudio.makePrintTick()), lasts: 0.05)
    }

    @Test
    func thePrintTickIsQuieterAndLowerThanThePickUp() throws {
        let tick = try samples(of: try #require(GameAudio.makePrintTick())).map(abs).max() ?? 0
        let pickUp = try samples(of: try #require(GameAudio.makePickUp())).map(abs).max() ?? 0
        #expect(tick < pickUp)
        // The pick-up's chirp climbs from 420 hertz.
        #expect(GameAudio.printTickFrequency < 420)
    }
}

struct MotorStateTests {

    @Test
    func theMotorStartsSilentAndAPressStartsIt() {
        var motor = MotorState()
        #expect(motor.phase == .silent)
        let started = motor.start()
        #expect(started)
        #expect(motor.phase == .running)
    }

    @Test
    func aSecondStartWhileRunningIsIgnored() {
        var motor = MotorState()
        motor.start()
        let restarted = motor.start()
        #expect(!restarted)
    }

    @Test
    func dockingWindsARunningMotorDown() {
        var motor = MotorState()
        motor.start()
        let windsDown = motor.dock()
        #expect(windsDown)
        #expect(motor.phase == .windingDown)
    }

    @Test
    func aWindDownIsNotCutShortWhenTheCleanEnds() {
        var motor = MotorState()
        motor.start()
        motor.dock()
        let cutOff = motor.stop()
        #expect(!cutOff)
        #expect(motor.phase == .windingDown)
    }

    @Test
    func endingACleanOtherwiseSilencesTheMotorAtOnce() {
        var motor = MotorState()
        motor.start()
        let cutOff = motor.stop()
        #expect(cutOff)
        #expect(motor.phase == .silent)
        let windsDown = motor.dock()
        #expect(!windsDown)
    }

    @Test
    func theNextStartRunsTheMotorAgainAfterAWindDown() {
        var motor = MotorState()
        motor.start()
        motor.dock()
        let started = motor.start()
        #expect(started)
        #expect(motor.phase == .running)
    }

    // MARK: - Losing the sound

    @Test
    func aRunningMotorThatLostItsSoundWantsTheHumBack() {
        var motor = MotorState()
        motor.start()
        motor.loseSound()
        #expect(motor.wantsHumBack(isInBackground: false))
        #expect(motor.phase == .running)
    }

    @Test
    func aRunningMotorStillHeardWantsNoSecondHum() {
        var motor = MotorState()
        motor.start()
        #expect(!motor.wantsHumBack(isInBackground: false))
    }

    /// Two notices of one loss, such as a call that also changes the
    /// headphones, bring the hum back once.
    @Test
    func theHumIsWantedOnlyUntilItPlaysAgain() {
        var motor = MotorState()
        motor.start()
        motor.loseSound()
        motor.loseSound()
        motor.regainSound()
        #expect(!motor.wantsHumBack(isInBackground: false))
        motor.loseSound()
        #expect(motor.wantsHumBack(isInBackground: false))
    }

    @Test
    func theHumWaitsForTheAppToLeaveTheBackground() {
        var motor = MotorState()
        motor.start()
        motor.loseSound()
        #expect(!motor.wantsHumBack(isInBackground: true))
        #expect(motor.wantsHumBack(isInBackground: false))
    }

    @Test
    func aSilentMotorNeverWantsTheHum() {
        var motor = MotorState()
        motor.loseSound()
        #expect(!motor.wantsHumBack(isInBackground: false))
        motor.start()
        motor.stop()
        motor.loseSound()
        #expect(!motor.wantsHumBack(isInBackground: false))
    }

    @Test
    func aMotorWindingDownNeverWantsTheHum() {
        var motor = MotorState()
        motor.start()
        motor.dock()
        motor.loseSound()
        #expect(!motor.wantsHumBack(isInBackground: false))
        #expect(motor.phase == .windingDown)
    }

    @Test
    func stoppingOrDockingWhileTheSoundIsLostEndsTheWish() {
        var stopped = MotorState()
        stopped.start()
        stopped.loseSound()
        let cutOff = stopped.stop()
        #expect(cutOff)
        #expect(!stopped.wantsHumBack(isInBackground: false))

        var docked = MotorState()
        docked.start()
        docked.loseSound()
        let windsDown = docked.dock()
        #expect(windsDown)
        #expect(!docked.wantsHumBack(isInBackground: false))
    }

    /// The next start plays its own rev-up and hum, so a loss from before it
    /// must not ask for another.
    @Test
    func aFreshStartForgetsAnEarlierLoss() {
        var motor = MotorState()
        motor.start()
        motor.loseSound()
        motor.stop()
        motor.start()
        #expect(!motor.wantsHumBack(isInBackground: false))
    }
}
