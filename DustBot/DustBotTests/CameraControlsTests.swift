//
//  CameraControlsTests.swift
//  DustBotTests
//

import CoreGraphics
import Foundation
import Testing
@testable import DustBot

struct CameraControlsTests {

    private let travel: CGFloat = 32

    private func turn(_ x: CGFloat, _ y: CGFloat) -> Double {
        ThumbStick.turn(for: CGSize(width: x, height: y), travel: travel)
    }

    // MARK: - Stick to turn

    @Test func straightUpDrivesStraightOn() {
        #expect(turn(0, -32) == 0)
    }

    @Test func leftIsAFullLeftTurn() {
        #expect(abs(turn(-32, 0) - (-1)) < 1e-9)
    }

    @Test func rightIsAFullRightTurn() {
        #expect(abs(turn(32, 0) - 1) < 1e-9)
    }

    @Test func upAndRightTurnsRightMoreGently() {
        let amount = turn(20, -20)
        #expect(amount > 0)
        #expect(amount < 1)
    }

    @Test func downAndLeftIsAFullLeftTurn() {
        #expect(turn(-20, 20) == -1)
    }

    @Test func downAndRightIsAFullRightTurn() {
        #expect(turn(20, 20) == 1)
    }

    @Test func aStickInsideTheDeadZoneDoesNotTurn() {
        #expect(turn(2, 0) == 0)
        #expect(turn(-1, 1) == 0)
        #expect(turn(0, 0) == 0)
    }

    @Test(arguments: [(CGFloat(1), CGFloat(-2)), (-3, -1), (2, 1), (-1, 3)])
    func onlyTheDirectionCountsNotHowFarItIsPushed(direction: (CGFloat, CGFloat)) {
        let near = turn(direction.0 * 4, direction.1 * 4)
        let far = turn(direction.0 * 10, direction.1 * 10)
        #expect(abs(near - far) < 1e-12)
    }

    // MARK: - The knob

    @Test func theKnobFollowsAFingerInsideTheRing() {
        let touch = CGSize(width: 10, height: -12)
        #expect(ThumbStick.knobOffset(for: touch, travel: travel) == touch)
    }

    @Test func theKnobStaysInsideTheRingWhenTheFingerGoesPastIt() {
        let knob = ThumbStick.knobOffset(for: CGSize(width: 60, height: -80), travel: travel)
        let length = (knob.width * knob.width + knob.height * knob.height).squareRoot()
        #expect(abs(length - travel) < 1e-9)
        // Still pointing the way the finger is.
        #expect(abs(knob.width / knob.height - 60.0 / -80.0) < 1e-9)
    }

    @Test func theKnobTravelsFromTheRingsCentreToItsEdge() {
        #expect(ThumbStick.travel == (ThumbStick.ringDiameter - ThumbStick.knobDiameter) / 2)
        #expect(ThumbStick.ringDiameter == 128)
        #expect(ThumbStick.knobDiameter == 64)
    }

    // MARK: - The home button's rings

    @Test func aRingStartsAtTheButtonsEdgeFullySeen() {
        #expect(HomeButtonPulse.scale(at: 0) == 1)
        #expect(HomeButtonPulse.opacity(at: 0) == 1)
    }

    @Test func aRingEndsAtOnePointSevenTimesTheButtonFullyFaded() {
        #expect(abs(HomeButtonPulse.scale(at: 1) - 1.7) < 1e-9)
        #expect(HomeButtonPulse.opacity(at: 1) == 0)
    }

    @Test func aRingGrowsAndFadesAsItGoes() {
        let steps = stride(from: 0.0, through: 1.0, by: 0.1).map { $0 }
        for (a, b) in zip(steps, steps.dropFirst()) {
            #expect(HomeButtonPulse.scale(at: b) > HomeButtonPulse.scale(at: a))
            #expect(HomeButtonPulse.opacity(at: b) < HomeButtonPulse.opacity(at: a))
        }
    }

    @Test(arguments: [0.0, 0.2, 0.5, 0.75, 0.99])
    func theSecondRingIsHalfAPulseBehindTheFirst(progress: Double) {
        #expect(HomeButtonPulse.ringCount == 2)
        let first = HomeButtonPulse.progress(ofRing: 0, at: progress)
        let second = HomeButtonPulse.progress(ofRing: 1, at: progress)
        #expect(abs(first - progress) < 1e-9)
        let behind = (first - second + 1).truncatingRemainder(dividingBy: 1)
        #expect(abs(behind - 0.5) < 1e-9)
        #expect((0..<1).contains(second))
    }

    @Test func theRingsKeepTimeWithTheLeftoverMessPulse() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        #expect(MessPulse.progress(at: start) == 0)
        let half = Date(timeIntervalSinceReferenceDate: MessPulse.period / 2)
        #expect(abs(HomeButtonPulse.progress(ofRing: 0, at: MessPulse.progress(at: half)) - 0.5) < 1e-9)
    }
}
