//
//  CameraControlsTests.swift
//  DustBotTests
//

import CoreGraphics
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
}
