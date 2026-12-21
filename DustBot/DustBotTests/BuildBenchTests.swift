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

    @Test func theBodyCanBeChangedOnANewBench() {
        #expect(BuildBench(model: RobotCatalog.round, now: start).canChangeBody)
    }

    @Test func theBodyCannotBeChangedWhileAPartIsHeld() {
        let bench = BuildBench(model: RobotCatalog.round, now: start)
        bench.pickUp(loose(.wheel, in: bench), at: start + 1)
        #expect(!bench.canChangeBody)
    }

    @Test func theBodyCannotBeChangedAfterAPartHasSnapped() {
        let model = RobotCatalog.round
        let bench = BuildBench(model: model, now: start)
        let roller = loose(.rollerBrush, in: bench)
        bench.pickUp(roller, at: start + 1)
        bench.drop(roller, at: outline(1, of: model), now: start + 2)
        #expect(!bench.canChangeBody)
    }

    @Test func theBodyStaysFixedOnceAPartHasBeenPickedUpEvenIfItGoesBack() {
        let bench = BuildBench(model: RobotCatalog.round, now: start)
        let wheel = loose(.wheel, in: bench)
        bench.pickUp(wheel, at: start + 1)
        #expect(bench.drop(wheel, at: CGPoint(x: 520, y: 150), now: start + 2) == .returned)
        #expect(!bench.canChangeBody)
    }
}

@MainActor
struct BenchChoicesTests {

    private func state(models: [Int], selected: Int) -> CollectionState {
        var state = CollectionState.starting
        state.models = models
        state.selectedModel = selected
        return state
    }

    @Test func aStartingCollectionOffersNoChoices() {
        #expect(BenchChoices(.starting).models.isEmpty)
    }

    @Test func theChoicesAreExactlyTheOwnedModelsInCatalogOrderWithThePickedOneMarked() {
        // Owned out of catalog order, as after a save edited by hand.
        let choices = BenchChoices(state(models: [1, 3], selected: 3))
        #expect(choices.models.map(\.model.id) == [RobotCatalog.round.id, RobotCatalog.compact.id])
        #expect(choices.models.filter(\.isSelected).map(\.model.id) == [RobotCatalog.compact.id])
        #expect(choices.models.map(\.spokenName) == ["Round robot", "Compact robot"])

        let all = BenchChoices(state(models: [3, 1, 2], selected: 2))
        #expect(all.models.map(\.model) == RobotCatalog.models)
        #expect(all.models.filter(\.isSelected).map(\.model.id) == [RobotCatalog.squareFront.id])
    }

    @Test func aSecondModelEarnedShowsBothWithTheNewOnePicked() {
        let collection = PlayerCollection(fileURL: FileManager.default.temporaryDirectory
            .appending(path: UUID().uuidString).appending(path: "collection.json"))
        while collection.state.models.count < 2 { collection.selectEarned(collection.awardNext()) }
        let choices = BenchChoices(collection.state)
        #expect(choices.models.map(\.model.id) == [RobotCatalog.round.id, RobotCatalog.squareFront.id])
        #expect(choices.models.filter(\.isSelected).map(\.model.id) == [RobotCatalog.squareFront.id])
    }
}

@MainActor
struct BenchLayoutTests {

    static let screens = [CGSize(width: 568, height: 320), CGSize(width: 844, height: 390),
                          CGSize(width: 932, height: 430)]

    @Test(arguments: screens)
    func withNoChoicesTheMatAndTraySitWhereTheyAlwaysHave(size: CGSize) {
        let layout = BenchLayout(size: size, choiceCount: 0)
        let trayWidth = min(280, size.width * 0.34)
        let diameter = min(size.height - 48, size.width - trayWidth - 72)
        let matCentreX = 24 + (size.width - trayWidth - 72) / 2

        #expect(layout.choiceFrames.isEmpty)
        #expect(abs(layout.matFrame.width - diameter) < 0.001)
        #expect(abs(layout.matFrame.height - diameter) < 0.001)
        #expect(abs(layout.matFrame.midX - matCentreX) < 0.001)
        #expect(abs(layout.matFrame.midY - size.height / 2) < 0.001)
        #expect(abs(layout.benchScale - diameter / 342) < 0.001)
        #expect(layout.trayFrame == CGRect(x: size.width - 24 - trayWidth, y: 24,
                                           width: trayWidth, height: size.height - 48))
    }

    @Test(arguments: screens)
    func threeChoicesFitInAColumnWithoutOverlappingTheMatOrTray(size: CGSize) {
        let layout = BenchLayout(size: size, choiceCount: 3)
        let screen = CGRect(origin: .zero, size: size)
        #expect(layout.choiceFrames.count == 3)

        for frame in layout.choiceFrames {
            #expect(screen.contains(frame), "\(frame) leaves \(size)")
            #expect(frame.width >= BenchLayout.minimumTouch && frame.height >= BenchLayout.minimumTouch)
            #expect(!frame.intersects(layout.matFrame), "\(frame) overlaps the mat on \(size)")
            #expect(!frame.intersects(layout.trayFrame), "\(frame) overlaps the tray on \(size)")
        }
        for i in layout.choiceFrames.indices {
            for j in layout.choiceFrames.indices where j > i {
                #expect(!layout.choiceFrames[i].intersects(layout.choiceFrames[j]))
            }
        }
        #expect(!layout.matFrame.intersects(layout.trayFrame))
        #expect(screen.contains(layout.matFrame))
        #expect(layout.matFrame.width > 0)

        // One column at the left edge, centred on the screen's height.
        #expect(Set(layout.choiceFrames.map(\.midX)).count == 1)
        let column = layout.choiceFrames[0].union(layout.choiceFrames[2])
        #expect(abs(column.midY - size.height / 2) < 0.001)
        #expect(column.maxX < layout.matFrame.minX)

        // The tray does not move for the column.
        #expect(layout.trayFrame == BenchLayout(size: size, choiceCount: 0).trayFrame)
    }

    @Test(arguments: screens)
    func partsStillSnapToTheirOutlinesWithTheColumnShowing(size: CGSize) {
        for choiceCount in [0, 2, 3] {
            let layout = BenchLayout(size: size, choiceCount: choiceCount)
            for model in RobotCatalog.models {
                let bench = BuildBench(model: model)
                for (slot, part) in model.parts.enumerated() {
                    let onScreen = layout.screenPoint(part.outlinePosition)
                    let id = bench.tray.first { $0.kind == part.kind }!.id
                    #expect(bench.drop(id, at: layout.benchPoint(onScreen)) == .snapped(slot: slot),
                            "\(model.bodyShape) slot \(slot) on \(size) with \(choiceCount) choices")
                }
                #expect(bench.isComplete)
            }
        }
    }

    @Test(arguments: screens)
    func theRobotPictureSitsInTheMiddleOfTheMat(size: CGSize) {
        let layout = BenchLayout(size: size, choiceCount: 3)
        #expect(abs(layout.robotFrame.midX - layout.matFrame.midX) < 0.001)
        #expect(abs(layout.robotFrame.midY - layout.matFrame.midY) < 0.001)
        let centre = layout.benchPoint(CGPoint(x: layout.matFrame.midX, y: layout.matFrame.midY))
        #expect(abs(centre.x - 150) < 0.001 && abs(centre.y - 150) < 0.001)
    }
}
