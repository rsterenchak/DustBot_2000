//
//  BuildBenchTests.swift
//  DustBotTests
//

import CoreGraphics
import Foundation
import Testing
@testable import DustBot

@MainActor
struct BuildBenchTests {

    private let start = Date(timeIntervalSinceReferenceDate: 0)

    /// The tray part of this kind that comes first.
    private func loose(_ kind: PartKind, in bench: BuildBench) -> BuildBench.LoosePart.ID {
        bench.tray.first { $0.kind == kind }!.id
    }

    private func outline(_ slot: Int, of model: RobotModel) -> CGPoint {
        model.parts[slot].outlinePosition
    }

    @Test(arguments: RobotCatalog.models)
    func startsWithEveryPartInTheTrayAndNoOutlineFilled(model: RobotModel) {
        let bench = BuildBench(model: model, now: start)
        #expect(bench.tray.map(\.kind) == model.parts.map(\.kind))
        #expect(bench.filledSlots.isEmpty)
        #expect(!bench.isComplete)
    }

    @Test func aPartDroppedOnItsOutlineSnapsIn() {
        let model = RobotCatalog.round
        let bench = BuildBench(model: model, now: start)
        let roller = loose(.rollerBrush, in: bench)

        let outcome = bench.drop(roller, at: outline(1, of: model))

        #expect(outcome == .snapped(slot: 1))
        #expect(bench.isFilled(1))
        #expect(!bench.tray.contains { $0.id == roller })
    }

    @Test func eitherWheelFitsEitherWheelOutline() {
        let model = RobotCatalog.round
        let wheelSlots = model.parts.indices.filter { model.parts[$0].kind == .wheel }
        let bench = BuildBench(model: model, now: start)
        let wheels = bench.tray.filter { $0.kind == .wheel }.map(\.id)

        // The first wheel in the tray goes to the second wheel outline, and
        // the second wheel to the first.
        #expect(bench.drop(wheels[0], at: outline(wheelSlots[1], of: model)) == .snapped(slot: wheelSlots[1]))
        #expect(bench.drop(wheels[1], at: outline(wheelSlots[0], of: model)) == .snapped(slot: wheelSlots[0]))
    }

    @Test func aDropNearButNotExactlyOnTheOutlineStillSnaps() {
        let model = RobotCatalog.round
        let bench = BuildBench(model: model, now: start)
        let near = CGPoint(x: outline(1, of: model).x + 30, y: outline(1, of: model).y - 20)

        #expect(bench.drop(loose(.rollerBrush, in: bench), at: near) == .snapped(slot: 1))
    }

    @Test func aPartDroppedOnAnOutlineOfAnotherKindGoesBackToTheTray() {
        let model = RobotCatalog.round
        let bench = BuildBench(model: model, now: start)
        let mopPad = loose(.mopPad, in: bench)

        // The roller brush outline.
        let outcome = bench.drop(mopPad, at: outline(1, of: model))

        #expect(outcome == .returned)
        #expect(bench.filledSlots.isEmpty)
        #expect(bench.tray.contains { $0.id == mopPad })
        #expect(bench.tray.count == model.parts.count)
    }

    @Test func aShortDropGoesBackToTheTray() {
        let model = RobotCatalog.round
        let bench = BuildBench(model: model, now: start)

        // Let go far off to the right of the robot, over the tray.
        let outcome = bench.drop(loose(.wheel, in: bench), at: CGPoint(x: 520, y: 150))

        #expect(outcome == .returned)
        #expect(bench.filledSlots.isEmpty)
        #expect(bench.tray.count == model.parts.count)
    }

    @Test func aFilledOutlineTakesNoSecondPart() {
        let model = RobotCatalog.round
        let bench = BuildBench(model: model, now: start)
        let wheelSlot = model.parts.firstIndex { $0.kind == .wheel }!
        let wheels = bench.tray.filter { $0.kind == .wheel }.map(\.id)

        bench.drop(wheels[0], at: outline(wheelSlot, of: model))

        #expect(bench.drop(wheels[1], at: outline(wheelSlot, of: model)) == .returned)
        #expect(bench.tray.map(\.id).contains(wheels[1]))
    }

    @Test(arguments: RobotCatalog.models)
    func placingEveryPartCompletesTheBench(model: RobotModel) {
        let bench = BuildBench(model: model, now: start)
        for slot in model.parts.indices {
            #expect(!bench.isComplete)
            let part = loose(model.parts[slot].kind, in: bench)
            #expect(bench.drop(part, at: outline(slot, of: model)) == .snapped(slot: slot))
        }
        #expect(bench.isComplete)
        #expect(bench.tray.isEmpty)
    }

    @Test func noHintBeforeTheDelay() {
        let bench = BuildBench(model: RobotCatalog.round, now: start)
        #expect(bench.hintSlot(at: start) == nil)
        #expect(bench.hintSlot(at: start + BuildBench.hintDelay - 0.1) == nil)
    }

    @Test func afterTheDelayTheFirstEmptyOutlineGlows() {
        let model = RobotCatalog.round
        let bench = BuildBench(model: model, now: start)
        #expect(bench.hintSlot(at: start + BuildBench.hintDelay) == 0)

        bench.drop(loose(model.parts[0].kind, in: bench), at: outline(0, of: model), now: start + 10)

        #expect(bench.hintSlot(at: start + 10 + BuildBench.hintDelay) == 1)
    }

    @Test(arguments: RobotCatalog.models)
    func theHintedOutlineAlwaysHasAMatchingPartInTheTray(model: RobotModel) {
        let bench = BuildBench(model: model, now: start)
        var now = start
        // Fill the outlines back to front, so the hint has to skip filled ones.
        for slot in model.parts.indices.reversed() {
            now += BuildBench.hintDelay
            let hint = bench.hintSlot(at: now)
            #expect(hint != nil)
            if let hint {
                #expect(!bench.isFilled(hint))
                #expect(bench.tray.contains { $0.kind == model.parts[hint].kind })
            }
            bench.drop(loose(model.parts[slot].kind, in: bench), at: outline(slot, of: model), now: now)
        }
        #expect(bench.hintSlot(at: now + 100) == nil)
    }

    @Test func draggingHoldsOffTheHintAndRestartsTheWait() {
        let model = RobotCatalog.round
        let bench = BuildBench(model: model, now: start)
        let part = loose(.wheel, in: bench)

        bench.pickUp(part, at: start + 1)
        #expect(bench.heldKind == .wheel)
        #expect(bench.hintSlot(at: start + 60) == nil)

        bench.drop(part, at: CGPoint(x: 520, y: 150), now: start + 61)
        #expect(bench.heldKind == nil)
        #expect(bench.hintSlot(at: start + 61 + BuildBench.hintDelay - 0.1) == nil)
        #expect(bench.hintSlot(at: start + 61 + BuildBench.hintDelay) == 0)
    }
}
