//
//  BuildBenchTests.swift
//  DustBotTests
//

import CoreGraphics
import Foundation
import SwiftUI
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

    /// How a cancelled drag ends too, when the finger was not over an outline.
    @Test func aPartLetGoAwayFromEveryOutlineLeavesTheOthersFreeToBuildWith() {
        let model = RobotCatalog.round
        let bench = BuildBench(model: model, now: start)
        let wheel = loose(.wheel, in: bench)
        let roller = loose(.rollerBrush, in: bench)

        bench.pickUp(wheel, at: start + 1)
        #expect(bench.drop(wheel, at: CGPoint(x: 520, y: 150), now: start + 2) == .returned)
        #expect(bench.heldKind == nil)
        #expect(bench.tray.contains { $0.id == wheel })
        #expect(bench.hintSlot(at: start + 5.9) == nil)
        #expect(bench.hintSlot(at: start + 6) == 0)

        bench.pickUp(roller, at: start + 7)
        #expect(bench.heldKind == .rollerBrush)
        #expect(bench.drop(roller, at: outline(1, of: model), now: start + 8) == .snapped(slot: 1))
        #expect(bench.tray.contains { $0.id == wheel })
        #expect(!bench.tray.contains { $0.id == roller })
        #expect(bench.hintSlot(at: start + 11.9) == nil)
        #expect(bench.hintSlot(at: start + 12) == 0)
    }

    // MARK: Where the part is and where the finger is

    /// A part taken by a corner of its tile hangs beside the finger by half the
    /// tile, which on its own is too far off for the finger to fit the outline.
    @Test(arguments: RobotCatalog.models, BenchLayoutTests.screens)
    func aPartTakenByAnyCornerOfItsTileSnapsWhenItIsLaidOnItsOutline(model: RobotModel, size: CGSize) {
        let layout = BenchLayout(size: size, choiceCount: 0)
        // Two tiles to a row, 12 apart and 16 in from the edge of the tray.
        let rows = CGFloat((model.parts.count + 1) / 2)
        let tile = CGSize(width: (layout.trayFrame.width - 44) / 2,
                          height: min(120, (layout.trayFrame.height - 32 - (rows - 1) * 12) / rows))

        for (slot, part) in model.parts.enumerated() {
            let middle = layout.screenPoint(part.outlinePosition)
            for x: CGFloat in [-1, 1] {
                for y: CGFloat in [-1, 1] {
                    let finger = CGPoint(x: middle.x + x * tile.width / 2, y: middle.y + y * tile.height / 2)
                    let bench = BuildBench(model: model, now: start)
                    bench.pickUp(slot, at: start)
                    #expect(bench.drop(slot, middle: layout.benchPoint(middle), finger: layout.benchPoint(finger))
                            == .snapped(slot: slot), "\(model.bodyShape) \(part.kind) taken at \(x), \(y) on \(size)")
                    #expect(bench.heldKind == nil)
                    #expect(bench.filledSlots == [slot])
                }
            }
        }
    }

    @Test func aFingerOnTheOutlineSnapsThePartHangingBesideIt() {
        let model = RobotCatalog.drumVac
        let nozzle = outline(0, of: model)
        let bench = BuildBench(model: model, now: start)
        let beside = CGPoint(x: nozzle.x + BuildBench.snapRadius + 20, y: nozzle.y)
        #expect(bench.drop(loose(.nozzle, in: bench), middle: beside, finger: nozzle) == .snapped(slot: 0))
    }

    @Test func aPartGoesBackWhenItAndTheFingerAreBothFarOff() {
        let model = RobotCatalog.drumVac
        let nozzle = outline(0, of: model)
        let bench = BuildBench(model: model, now: start)
        let part = loose(.nozzle, in: bench)
        let away = BuildBench.snapRadius + 1

        bench.pickUp(part, at: start)
        #expect(bench.drop(part, middle: CGPoint(x: nozzle.x - away, y: nozzle.y),
                           finger: CGPoint(x: nozzle.x + away, y: nozzle.y)) == .returned)
        #expect(bench.heldKind == nil)
        #expect(bench.filledSlots.isEmpty)
        #expect(bench.tray.count == model.parts.count)
    }

    @Test func theWheelOutlineNearerThePartIsFilledWhereverTheFingerIs() {
        let model = RobotCatalog.round
        let wheels = model.parts.indices.filter { model.parts[$0].kind == .wheel }
        for (near, far) in [(wheels[0], wheels[1]), (wheels[1], wheels[0])] {
            let bench = BuildBench(model: model, now: start)
            let middle = CGPoint(x: outline(near, of: model).x, y: outline(near, of: model).y + 40)
            #expect(bench.drop(loose(.wheel, in: bench), middle: middle, finger: outline(far, of: model))
                    == .snapped(slot: near))
        }
    }

    /// The square front robot's two roller brushes are close enough together for
    /// one place to be in reach of both.
    @Test func ofTwoOutlinesInReachTheOneNearerThePartIsFilled() {
        let model = RobotCatalog.squareFront
        let rollers = model.parts.indices.filter { model.parts[$0].kind == .rollerBrush }
        let front = outline(rollers[0], of: model), back = outline(rollers[1], of: model)

        // In reach of the part itself, and then of the finger alone.
        for aside: CGFloat in [0, BuildBench.snapRadius + 5] {
            let bench = BuildBench(model: model, now: start)
            let middle = CGPoint(x: back.x - aside, y: back.y - 10)
            let finger = CGPoint(x: front.x, y: front.y + 10)
            #expect(bench.drop(loose(.rollerBrush, in: bench), middle: middle, finger: finger)
                    == .snapped(slot: rollers[1]))
        }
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
struct PartOutlineTests {

    @Test(arguments: [(RobotCatalog.sweeper.id, 6), (RobotCatalog.slim.id, 6), (RobotCatalog.scrubber.id, 5),
                      (RobotCatalog.drumVac.id, 5)])
    func noTwoOutlinesTouchAndAllAreInsideThePicture(id: Int, partCount: Int) throws {
        let picture = CGRect(x: 0, y: 0, width: 300, height: 300)
        let frames = try #require(RobotCatalog.model(id: id)).parts.map { part in
            PartArt.outline(of: part.kind).boundingRect
                .offsetBy(dx: part.outlinePosition.x, dy: part.outlinePosition.y)
        }
        #expect(frames.count == partCount)
        for (index, frame) in frames.enumerated() {
            #expect(picture.contains(frame), "\(frame) leaves the picture")
            // Boxes round the outlines that are apart keep the outlines apart.
            for other in frames.dropFirst(index + 1) {
                #expect(!frame.intersects(other), "\(frame) touches \(other)")
            }
        }
    }

    @Test func theBigBrushIsJaggedAllTheWayRound() {
        let outline = PartArt.outline(of: .bigBrush)
        #expect(abs(outline.boundingRect.width - 88) < 0.001 && abs(outline.boundingRect.height - 88) < 0.001)
        // Just inside the tips there is brush and floor by turns.
        let onBrush = (0..<360).map { degree -> Bool in
            let angle = Double(degree) * .pi / 180
            return outline.contains(CGPoint(x: cos(angle) * 42, y: sin(angle) * 42))
        }
        let edges = onBrush.indices.filter { onBrush[$0] != onBrush[($0 + 1) % onBrush.count] }.count
        #expect(edges >= 24)
    }

    @Test func theHopperIsNarrowerAtTheFront() {
        let outline = PartArt.outline(of: .hopper)
        #expect(outline.boundingRect == CGRect(x: -54, y: -28, width: 108, height: 56))
        #expect(outline.contains(CGPoint(x: 39, y: -27)) && !outline.contains(CGPoint(x: 42, y: -27)))
        #expect(outline.contains(CGPoint(x: 52, y: 27)))
    }

    /// Whether `frame` is where `expected` is, but for rounding.
    private func isSame(_ frame: CGRect, _ expected: CGRect) -> Bool {
        abs(frame.minX - expected.minX) < 0.01 && abs(frame.maxX - expected.maxX) < 0.01
            && abs(frame.minY - expected.minY) < 0.01 && abs(frame.maxY - expected.maxY) < 0.01
    }

    @Test func theCameraIsABarWithRoundEndsAndALensStandingOutInItsMiddle() {
        let outline = PartArt.outline(of: .camera)
        #expect(isSame(outline.boundingRect, CGRect(x: -48, y: -16, width: 96, height: 32)))
        for side: CGFloat in [-1, 1] {
            #expect(outline.contains(CGPoint(x: 0, y: side * 15)) && !outline.contains(CGPoint(x: 16, y: side * 15)))
            #expect(outline.contains(CGPoint(x: side * 47, y: 0)) && !outline.contains(CGPoint(x: side * 46, y: 10)))
        }
    }

    @Test func theBatteryIsABlockWithATabAtTheFront() {
        let outline = PartArt.outline(of: .battery)
        #expect(isSame(outline.boundingRect, CGRect(x: -46, y: -34, width: 92, height: 64)))
        #expect(outline.contains(CGPoint(x: 0, y: -33)))
        for side: CGFloat in [-1, 1] {
            #expect(outline.contains(CGPoint(x: side * 13, y: -26)) && !outline.contains(CGPoint(x: side * 15, y: -26)))
            #expect(outline.contains(CGPoint(x: side * 45, y: 0)))
        }
        // The tab and the block are one edge.
        var pieces = 0
        outline.forEach { if case .move = $0 { pieces += 1 } }
        #expect(pieces == 1)
    }

    @Test func theScrubbingPadIsRound() {
        let outline = PartArt.outline(of: .scrubPad)
        #expect(isSame(outline.boundingRect, CGRect(x: -68, y: -68, width: 136, height: 136)))
        #expect(outline.contains(CGPoint(x: 47, y: 47)) && !outline.contains(CGPoint(x: 49, y: 49)))
    }

    @Test func theWaterTankIsABlockWithACapAtTheFrontRightOfItsMiddle() {
        let outline = PartArt.outline(of: .waterTank)
        #expect(isSame(outline.boundingRect, CGRect(x: -46, y: -37, width: 92, height: 62)))
        #expect(outline.contains(CGPoint(x: 26, y: -36)) && !outline.contains(CGPoint(x: -26, y: -27)))
        #expect(outline.contains(CGPoint(x: 15, y: -28)) && !outline.contains(CGPoint(x: 13, y: -28)))
        #expect(outline.contains(CGPoint(x: 37, y: -28)) && !outline.contains(CGPoint(x: 39, y: -28)))
        // The cap and the tank are one edge.
        var pieces = 0
        outline.forEach { if case .move = $0 { pieces += 1 } }
        #expect(pieces == 1)
    }

    @Test func theSqueegeesMiddleIsBowedTowardTheBack() {
        let outline = PartArt.outline(of: .squeegee)
        #expect(isSame(outline.boundingRect, CGRect(x: -86, y: -9, width: 172, height: 34)))
        #expect(outline.contains(CGPoint(x: 0, y: 8)) && outline.contains(CGPoint(x: 0, y: 24)))
        #expect(!outline.contains(CGPoint(x: 0, y: 6)))
        for side: CGFloat in [-1, 1] {
            #expect(outline.contains(CGPoint(x: side * 85, y: -7)) && !outline.contains(CGPoint(x: side * 85, y: 11)))
        }
    }

    @Test func theNozzleIsWideAtTheFrontAndNarrowsToANeckBehind() {
        let outline = PartArt.outline(of: .nozzle)
        #expect(isSame(outline.boundingRect, CGRect(x: -78, y: -18, width: 156, height: 36)))
        for side: CGFloat in [-1, 1] {
            #expect(outline.contains(CGPoint(x: side * 77, y: -17)) && !outline.contains(CGPoint(x: side * 77, y: 4)))
            #expect(outline.contains(CGPoint(x: side * 19, y: 17)) && !outline.contains(CGPoint(x: side * 21, y: 17)))
        }
    }

    @Test func theHoseBendsOneWayAndThenTheOther() {
        let outline = PartArt.outline(of: .hose)
        #expect(isSame(outline.boundingRect, CGRect(x: -56, y: -19, width: 112, height: 38)))
        // The middle of its left half is 9 toward the front, and of its right
        // half 9 toward the back.
        for side: CGFloat in [-1, 1] {
            #expect(outline.contains(CGPoint(x: side * 23, y: side * 18)) && outline.contains(CGPoint(x: side * 23, y: 0)))
            #expect(!outline.contains(CGPoint(x: side * 23, y: side * -2)))
            #expect(outline.contains(CGPoint(x: side * 55, y: 0)))
        }
        #expect(outline.contains(.zero))
        var pieces = 0
        outline.forEach { if case .move = $0 { pieces += 1 } }
        #expect(pieces == 1)
    }

    @Test func theFilterIsWavyAllTheWayRound() {
        let outline = PartArt.outline(of: .filter)
        #expect(isSame(outline.boundingRect, CGRect(x: -38, y: -38, width: 76, height: 76)))
        // Half way up the waves there is filter and floor by turns.
        let onFilter = (0..<720).map { step -> Bool in
            let angle = (Double(step) + 0.5) * .pi / 360
            return outline.contains(CGPoint(x: cos(angle) * 36, y: sin(angle) * 36))
        }
        let edges = onFilter.indices.filter { onFilter[$0] != onFilter[($0 + 1) % onFilter.count] }.count
        #expect(edges >= 24)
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
        #expect(all.models.map(\.model.id) == [1, 2, 3])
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

    // MARK: More robots than one column holds

    /// The screens above, and a small iPhone's whole screen and what the safe
    /// area leaves of a medium one's.
    static let screensForMany = screens + [CGSize(width: 667, height: 375), CGSize(width: 734, height: 369)]

    @Test(arguments: screensForMany, 4...7)
    func everyChoiceFitsClearOfTheOthersTheMatAndTheTray(size: CGSize, choiceCount: Int) {
        let layout = BenchLayout(size: size, choiceCount: choiceCount)
        let screen = CGRect(origin: .zero, size: size)
        let frames = layout.choiceFrames
        #expect(frames.count == choiceCount)
        for (index, frame) in frames.enumerated() {
            #expect(screen.contains(frame), "\(frame) leaves \(size)")
            #expect(frame.width >= BenchLayout.minimumTouch && frame.height >= BenchLayout.minimumTouch)
            #expect(!frame.intersects(layout.matFrame), "\(frame) overlaps the mat on \(size)")
            #expect(!frame.intersects(layout.trayFrame), "\(frame) overlaps the tray on \(size)")
            #expect(frames.dropFirst(index + 1).allSatisfy { !$0.intersects(frame) })
        }
        #expect(layout.matFrame.width > 0)
        #expect(screen.contains(layout.matFrame))
        #expect(!layout.matFrame.intersects(layout.trayFrame))
    }

    @Test(arguments: screensForMany, 4...7)
    func partsStillSnapToTheirOutlinesWithManyChoices(size: CGSize, choiceCount: Int) {
        let layout = BenchLayout(size: size, choiceCount: choiceCount)
        for model in RobotCatalog.models {
            let bench = BuildBench(model: model)
            for (slot, part) in model.parts.enumerated() {
                let onScreen = layout.screenPoint(part.outlinePosition)
                let id = bench.tray.first { $0.kind == part.kind }!.id
                #expect(bench.drop(id, at: layout.benchPoint(onScreen)) == .snapped(slot: slot),
                        "\(model.bodyShape) slot \(slot)")
            }
            #expect(bench.isComplete)
        }
    }

    /// One column for as long as its cards are large enough to touch, and
    /// otherwise two, level at the top, with the extra one on the left.
    @Test(arguments: screensForMany, 1...7)
    func aSecondColumnStartsOnlyWhenOneIsTooShort(size: CGSize, choiceCount: Int) {
        let frames = BenchLayout(size: size, choiceCount: choiceCount).choiceFrames
        let count = CGFloat(choiceCount)
        let fit = (size.height - 48 - (count - 1) * 12) / count
        let left = frames.filter { $0.minX == 24 }
        let right = frames.filter { $0.minX != 24 }

        if fit >= 44 {
            #expect(right.isEmpty)
            #expect(frames.allSatisfy { abs($0.width - min(64, fit)) < 0.001 })
        } else {
            #expect(left.count == (choiceCount + 1) / 2 && right.count == choiceCount / 2)
            #expect(frames == left + right)
            #expect(frames.allSatisfy { $0.width <= 52 })
            #expect(right.allSatisfy { abs($0.minX - left[0].maxX - 12) < 0.001 })
            #expect(zip(left, right).allSatisfy { $0.minY == $1.minY })
        }
        #expect(frames.allSatisfy { $0.width == $0.height && $0.width == frames[0].width })
        #expect(abs((left[0].minY + left[left.count - 1].maxY) / 2 - size.height / 2) < 0.001)
        #expect(zip(left, left.dropFirst()).allSatisfy { abs($1.minY - $0.maxY - 12) < 0.001 })
    }

    @Test func sevenRobotsStandInTwoColumnsOnAMediumPhoneAndOneOnALargeOne() {
        let medium = BenchLayout(size: CGSize(width: 734, height: 369), choiceCount: 7).choiceFrames
        let columns = Set(medium.map(\.minX)).sorted()
        #expect(columns.map { x in medium.filter { $0.minX == x }.count } == [4, 3])
        let large = BenchLayout(size: CGSize(width: 932, height: 430), choiceCount: 7).choiceFrames
        #expect(Set(large.map(\.minX)).count == 1)
    }

    @Test(arguments: screensForMany, 1...7)
    func theMatGivesUpOnlyTheRoomTheChoicesNeedAndTheTrayNone(size: CGSize, choiceCount: Int) {
        let plain = BenchLayout(size: size, choiceCount: 0)
        let layout = BenchLayout(size: size, choiceCount: choiceCount)
        #expect(layout.trayFrame == plain.trayFrame)

        let free = (layout.choiceFrames.map(\.maxX).max() ?? 0) + 16
        let room = layout.trayFrame.minX - 24 - free
        #expect(abs(layout.matFrame.width - min(plain.matFrame.width, room)) < 0.001)
        #expect(abs(layout.matFrame.midX - max(plain.matFrame.midX, free + layout.matFrame.width / 2)) < 0.001)
        #expect(abs(layout.matFrame.midY - size.height / 2) < 0.001)
    }
}
