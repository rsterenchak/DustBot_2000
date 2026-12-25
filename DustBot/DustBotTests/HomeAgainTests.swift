//
//  HomeAgainTests.swift
//  DustBotTests
//

import CoreGraphics
import Foundation
import Testing
@testable import DustBot

@MainActor
struct HomeAgainTests {

    /// Every reward the game can hand out, including every sticker.
    private var everyReward: [Reward] {
        PlayerCollection.unlockOrder + Sticker.allCases.map(Reward.sticker)
    }

    // MARK: Opening the parcel

    @Test func theParcelArrivesClosedWithNoWayOn() {
        let reveal = ParcelReveal()
        #expect(!reveal.isOpen)
        #expect(!reveal.canGoOn)
    }

    @Test func aTapOpensTheParcelAndLetsThePlayerGoOn() {
        var reveal = ParcelReveal()
        let opened = reveal.tap()
        #expect(opened)
        #expect(reveal.isOpen)
        #expect(reveal.canGoOn)
    }

    @Test func onlyTheFirstTapOpensSoTheNameIsSpokenOnce() {
        var reveal = ParcelReveal()
        reveal.tap()
        let secondTap = reveal.tap()
        #expect(!secondTap)
        let laterWait = reveal.timePassed(.seconds(60))
        #expect(!laterWait)
        #expect(reveal.isOpen)
    }

    @Test func leftAloneTheParcelOpensAfterSixSeconds() {
        #expect(ParcelReveal.autoOpenDelay == .seconds(6))
        var reveal = ParcelReveal()
        let openedEarly = reveal.timePassed(.seconds(5.9))
        #expect(!openedEarly)
        #expect(!reveal.canGoOn)
        let openedOnTime = reveal.timePassed(.seconds(6))
        #expect(openedOnTime)
        #expect(reveal.canGoOn)
    }

    @Test func aTapAfterItOpenedByItselfDoesNothing() {
        var reveal = ParcelReveal()
        reveal.timePassed(.seconds(6))
        let lateTap = reveal.tap()
        #expect(!lateTap)
    }

    // MARK: After the opening

    private var kitchenJoins: RewardChange { .roomJoins(.kitchen, ownedBefore: [.livingRoom]) }

    @Test(arguments: [false, true])
    func aRewardThatChangesSomethingLiftsFliesChangesThenIsInPlace(byTap: Bool) {
        var reveal = ParcelReveal(change: kitchenJoins)
        if byTap { reveal.tap() } else { reveal.timePassed(.seconds(6)) }
        var steps = [reveal.step]
        while reveal.advance() { steps.append(reveal.step) }
        #expect(steps == [.lifted, .flying, .changing, .inPlace])
    }

    @Test func theStepsOnlyGoForward() {
        var reveal = ParcelReveal(change: .recolour(shape: .round, from: .charcoal, to: .white))
        let movedWhileClosed = reveal.advance()
        #expect(!movedWhileClosed)
        #expect(reveal.step == .closed)
        reveal.tap()
        var last = reveal.step
        for _ in 0..<10 {
            reveal.advance()
            reveal.tap()
            reveal.timePassed(.seconds(60))
            #expect(reveal.step >= last)
            last = reveal.step
        }
        #expect(reveal.step == .inPlace)
    }

    @Test func theArrowWaitsUntilTheRewardIsInPlace() {
        var reveal = ParcelReveal(change: .newModel(from: .round, to: .squareFront, colour: .charcoal))
        reveal.tap()
        #expect(reveal.isOpen)
        while reveal.step != .inPlace {
            #expect(!reveal.canGoOn, "the arrow showed at \(reveal.step)")
            reveal.advance()
        }
        #expect(reveal.canGoOn)
    }

    @Test func theRewardIsInPlaceAboutTwoSecondsAfterTheParcelOpens() {
        #expect(ParcelReveal.holdDuration == .seconds(1))
        #expect(ParcelReveal.flightDuration == .milliseconds(600))
        #expect(ParcelReveal.changeDuration == .milliseconds(500))
        var reveal = ParcelReveal(change: kitchenJoins)
        reveal.tap()
        var total = Duration.zero
        while let pause = ParcelReveal.pause(in: reveal.step) {
            total += pause
            reveal.advance()
        }
        #expect(reveal.canGoOn)
        #expect(total >= .milliseconds(1800) && total <= .milliseconds(2400))
        #expect(ParcelReveal.pause(in: .closed) == nil)
    }

    @Test func theCardShowsWhileLiftedAndLeavesWhenItFlies() {
        var reveal = ParcelReveal(change: kitchenJoins)
        #expect(!reveal.isCardShowing)
        reveal.tap()
        #expect(reveal.isCardShowing)
        reveal.advance()
        #expect(!reveal.isCardShowing)
        reveal.advance()
        reveal.advance()
        #expect(!reveal.isCardShowing)
    }

    @Test func aStickerRevealsAsBeforeWithTheArrowAtOnce() {
        var reveal = ParcelReveal(change: .nothing)
        reveal.tap()
        #expect(reveal.step == .inPlace)
        #expect(reveal.canGoOn)
        #expect(reveal.isCardShowing)
        let movedOn = reveal.advance()
        #expect(!movedOn)
    }

    // MARK: What each reward changes

    @Test func earningTheKitchenJoinsItToTheLivingRoom() {
        let change = RewardChange.of(.room(.kitchen), before: .starting)
        #expect(change == .roomJoins(.kitchen, ownedBefore: [.livingRoom]))
    }

    @Test func earningTheBedroomJoinsItToEveryRoomOwnedBefore() {
        var before = CollectionState.starting
        before.rooms = [.livingRoom, .kitchen]
        #expect(RewardChange.of(.room(.bedroom), before: before)
                == .roomJoins(.bedroom, ownedBefore: [.livingRoom, .kitchen]))
    }

    @Test func earningTheLoadingBayJoinsItToTheWarehouseWithNothingElseOpen() {
        var before = CollectionState.starting
        before.rooms = [.livingRoom, .kitchen, .bedroom]
        let change = RewardChange.of(.room(.loadingBay), before: before)
        #expect(change == .roomJoins(.loadingBay, ownedBefore: [.livingRoom, .kitchen, .bedroom]))
        #expect(change.place == .warehouse)
        // The warehouse is drawn with every zone shut until the bay joins.
        #expect(FloorPlan.warehouse.opening(only: [.livingRoom, .kitchen, .bedroom]).openRooms.isEmpty)
    }

    @Test func earningTheCarBayJoinsItToTheGarageWithNothingElseOpen() {
        var before = CollectionState.starting
        before.rooms = [.livingRoom, .kitchen, .bedroom, .loadingBay, .aisles, .racking]
        before.selectedPlace = .warehouse
        let change = RewardChange.of(.room(.carBay), before: before)
        #expect(change == .roomJoins(.carBay, ownedBefore: Set(before.rooms.map(\.kind))))
        #expect(change.place == .garage)
        #expect(FloorPlan.garage.opening(only: Set(before.rooms.map(\.kind))).openRooms.isEmpty)
    }

    @Test func earningTheWorkshopJoinsItToTheCarBay() {
        var before = CollectionState.starting
        before.rooms = [.livingRoom, .kitchen, .bedroom, .loadingBay, .aisles, .racking, .carBay]
        before.selectedPlace = .garage
        let owned = Set(before.rooms.map(\.kind))
        let change = RewardChange.of(.room(.workshop), before: before)
        #expect(change == .roomJoins(.workshop, ownedBefore: owned))
        #expect(change.place == .garage)
        #expect(FloorPlan.garage.opening(only: owned).openRooms == [.carBay])
    }

    @Test func earningTheStorageJoinsItToTheRestOfTheGarage() {
        var before = CollectionState.starting
        before.rooms = [.livingRoom, .kitchen, .bedroom, .loadingBay, .aisles, .racking, .carBay, .workshop]
        before.selectedPlace = .garage
        let owned = Set(before.rooms.map(\.kind))
        let change = RewardChange.of(.room(.storage), before: before)
        #expect(change == .roomJoins(.storage, ownedBefore: owned))
        #expect(change.place == .garage)
        #expect(FloorPlan.garage.opening(only: owned).openRooms == [.carBay, .workshop])
    }

    @Test func everyChangeButTheLoadingBayShowsTheHome() {
        #expect(RewardChange.roomJoins(.kitchen, ownedBefore: [.livingRoom]).place == .home)
        #expect(RewardChange.recolour(shape: .round, from: .charcoal, to: .white).place == .home)
        #expect(RewardChange.nothing.place == .home)
    }

    @Test func earningAColourRepaintsTheRobotUsedInTheClean() {
        var before = CollectionState.starting
        before.models.append(RobotCatalog.compact.id)
        before.selectedModel = RobotCatalog.compact.id
        let change = RewardChange.of(.colour(.teal), before: before)
        #expect(change == .recolour(shape: .compact, from: .charcoal, to: .teal))
        #expect(change.robotBefore(shape: .round, colour: .red) == (.compact, .charcoal))
        #expect(change.robotAfter(shape: .round, colour: .red) == (.compact, .teal))
    }

    @Test func earningAModelSwapsTheRobotInTheCurrentColour() {
        var before = CollectionState.starting
        before.colours.append(.red)
        before.selectedColour = .red
        let change = RewardChange.of(.model(RobotCatalog.squareFront.id), before: before)
        #expect(change == .newModel(from: .round, to: .squareFront, colour: .red))
        #expect(change.robotBefore(shape: .compact, colour: .white) == (.round, .red))
        #expect(change.robotAfter(shape: .compact, colour: .white) == (.squareFront, .red))
    }

    @Test func aStickerChangesNothing() {
        for sticker in Sticker.allCases {
            let change = RewardChange.of(.sticker(sticker), before: .starting)
            #expect(change == .nothing)
            #expect(change.robotAfter(shape: .round, colour: .blue) == (.round, .blue))
        }
    }

    @Test func everyRewardMapsToTheChangeOfItsKind() {
        for reward in everyReward {
            let change = RewardChange.of(reward, before: .starting)
            switch (reward, change) {
            case (.room(let room), .roomJoins(let kind, let owned)):
                #expect(kind == room.kind)
                #expect(!owned.contains(kind))
            case (.colour(let colour), .recolour(_, _, let to)):
                #expect(to == colour)
            case (.model(let id), .newModel(_, let to, _)):
                #expect(to == RobotCatalog.model(id: id)?.bodyShape)
            case (.sticker, .nothing):
                break
            default:
                Issue.record("\(reward) maps to \(change)")
            }
        }
    }

    @Test func theRobotOnTheDockIsUnchangedUntilTheChangePlays() {
        // The view is handed the model and colour from before the award, and
        // the before-picture always matches what cleaned.
        let collection = PlayerCollection(fileURL: FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathComponent("collection.json"))
        while true {
            let before = collection.state
            let model = RobotCatalog.model(id: before.selectedModel) ?? RobotCatalog.round
            let reward = collection.awardNext()
            let change = RewardChange.of(reward, before: before)
            let shown = change.robotBefore(shape: model.bodyShape, colour: before.selectedColour)
            #expect(shown == (model.bodyShape, before.selectedColour))
            collection.selectEarned(reward)
            let picked = RobotCatalog.model(id: collection.state.selectedModel) ?? RobotCatalog.round
            let after = change.robotAfter(shape: model.bodyShape, colour: before.selectedColour)
            #expect(after == (picked.bodyShape, collection.state.selectedColour),
                    "going on after \(reward) builds a different robot than was shown")
            if case .sticker = reward { break }
        }
    }

    // MARK: Spoken names

    @Test func everyRewardHasASpokenName() {
        for reward in everyReward {
            #expect(!ParcelReveal.spokenName(for: reward).isEmpty, "\(reward) has no name")
        }
    }

    @Test func namesMatchTheBenchVoiceStyle() {
        #expect(ParcelReveal.spokenName(for: .room(.kitchen)) == "Kitchen")
        #expect(ParcelReveal.spokenName(for: .room(.bedroom)) == "Bedroom")
        #expect(ParcelReveal.spokenName(for: .room(.loadingBay)) == "Loading bay")
        #expect(ParcelReveal.spokenName(for: .room(.aisles)) == "Aisles")
        #expect(ParcelReveal.spokenName(for: .room(.racking)) == "Racking")
        #expect(ParcelReveal.spokenName(for: .room(.carBay)) == "Car bay")
        #expect(ParcelReveal.spokenName(for: .room(.workshop)) == "Workshop")
        #expect(ParcelReveal.spokenName(for: .room(.storage)) == "Storage")
        #expect(ParcelReveal.spokenName(for: .colour(.white)) == "White")
        #expect(ParcelReveal.spokenName(for: .sticker(.star)) == "Star")
        #expect(ParcelReveal.spokenName(for: .sticker(.house)) == "House")
    }

    @Test func eachModelHasItsOwnName() {
        let names = RobotCatalog.models.map { ParcelReveal.spokenName(for: .model($0.id)) }
        #expect(Set(names).count == RobotCatalog.models.count)
        #expect(!ParcelReveal.spokenName(for: .model(99)).isEmpty)
    }

    // MARK: Pictures

    @Test func everyRewardHasAPicture() {
        for reward in everyReward {
            let picture = ParcelReveal.picture(for: reward, model: RobotCatalog.round, colour: .charcoal)
            if case .sticker(let symbol) = picture {
                #expect(!symbol.isEmpty, "\(reward) has no picture")
            }
        }
    }

    @Test func aRoomShowsThatRoom() {
        for room in Room.allCases {
            let picture = ParcelReveal.picture(for: .room(room), model: RobotCatalog.round, colour: .charcoal)
            #expect(picture == .room(room.kind))
            #expect(room.kind.place.plan.rooms.contains { $0.kind == room.kind })
        }
    }

    @Test func aColourShowsTheCurrentModelInThatColour() {
        let picture = ParcelReveal.picture(for: .colour(.teal), model: RobotCatalog.squareFront, colour: .charcoal)
        #expect(picture == .robot(.squareFront, .teal))
    }

    @Test func aModelShowsThatModelInTheCurrentColour() {
        let picture = ParcelReveal.picture(for: .model(RobotCatalog.compact.id), model: RobotCatalog.round, colour: .red)
        #expect(picture == .robot(.compact, .red))
    }

    @Test func eachStickerShowsItsOwnShape() {
        let symbols = Sticker.allCases.map { sticker -> String in
            guard case .sticker(let symbol) = ParcelReveal.picture(
                for: .sticker(sticker), model: RobotCatalog.round, colour: .charcoal
            ) else { return "" }
            return symbol
        }
        #expect(!symbols.contains(""))
        #expect(Set(symbols).count == Sticker.allCases.count)
    }
}

@MainActor
struct HomeAgainLayoutTests {

    private static let screens: [CGSize] = [
        CGSize(width: 568, height: 320), CGSize(width: 667, height: 375), CGSize(width: 844, height: 390),
        CGSize(width: 932, height: 430), CGSize(width: 1194, height: 834),
    ]

    @Test(arguments: screens, Place.allCases)
    func thePlanSitsUpperRightClearOfTheCardAndTheArrow(size: CGSize, place: Place) {
        let layout = HomeAgainLayout(size: size, plan: place.plan)
        let plan = layout.planCardFrame
        #expect(plan.width > 0 && plan.height > 0)
        #expect(plan.minY >= 0 && plan.maxX <= size.width)
        #expect(plan.midX > size.width / 2 && plan.midY < size.height / 2)
        #expect(!plan.intersects(layout.cardFrame))
        #expect(!plan.intersects(layout.arrowFrame))
        #expect(plan.contains(layout.planFrame))
    }

    @Test(arguments: screens, Place.allCases)
    func everyRoomLiesInsideThePlan(size: CGSize, place: Place) {
        let layout = HomeAgainLayout(size: size, plan: place.plan)
        let planAspect = layout.planFrame.width / layout.planFrame.height
        #expect(abs(planAspect - place.plan.size.x / place.plan.size.y) < 1e-6)
        for kind in place.rooms {
            let room = layout.roomFrame(kind)
            #expect(room.width > 0)
            #expect(layout.planFrame.insetBy(dx: -0.5, dy: -0.5).contains(room))
        }
    }

    @Test func eachChangeLandsWhereItBelongs() {
        let layout = HomeAgainLayout(size: CGSize(width: 844, height: 390))
        let kitchen = layout.roomFrame(.kitchen)
        let room = layout.landing(for: .roomJoins(.kitchen, ownedBefore: [.livingRoom]))!
        #expect(kitchen.contains(CGPoint(x: room.midX, y: room.midY)))
        #expect(room.width < layout.cardSide)
        let colour = layout.landing(for: .recolour(shape: .round, from: .charcoal, to: .white))!
        #expect(CGPoint(x: colour.midX, y: colour.midY) == layout.robotCentre)
        let model = layout.landing(for: .newModel(from: .round, to: .compact, colour: .charcoal))!
        #expect(layout.dockFrame.contains(CGPoint(x: model.midX, y: model.midY)))
        #expect(layout.landing(for: .nothing) == nil)

        let warehouse = HomeAgainLayout(size: CGSize(width: 844, height: 390), plan: FloorPlan.warehouse)
        let bay = warehouse.roomFrame(.loadingBay)
        let landing = warehouse.landing(for: .roomJoins(.loadingBay, ownedBefore: [.livingRoom]))!
        #expect(bay.width > 0)
        #expect(bay.contains(CGPoint(x: landing.midX, y: landing.midY)))
    }

    @Test func theCardFliesAlongAGentleArcFromTheParcelToItsLanding() {
        let start = CGPoint(x: 500, y: 200)
        let end = CGPoint(x: 150, y: 195)
        #expect(HomeAgainLayout.flightPoint(from: start, to: end, progress: 0) == start)
        let arrived = HomeAgainLayout.flightPoint(from: start, to: end, progress: 1)
        #expect(abs(arrived.x - end.x) < 0.001 && abs(arrived.y - end.y) < 0.001)
        let middle = HomeAgainLayout.flightPoint(from: start, to: end, progress: 0.5)
        #expect(middle.y < min(start.y, end.y), "the arc rises above the straight line")
        #expect(middle.y > min(start.y, end.y) - 0.3 * 350, "the arc is gentle")
        var lastX = start.x
        for step in 1...20 {
            let x = HomeAgainLayout.flightPoint(from: start, to: end, progress: Double(step) / 20).x
            #expect(x <= lastX)
            lastX = x
        }
    }

    @Test func theNewRobotSettlesWithASmallBounce() {
        #expect(HomeAgainLayout.settleScale(0) < 1)
        let peak = (0...20).map { HomeAgainLayout.settleScale(Double($0) / 20) }.max()!
        #expect(peak > 1 && peak < 1.1)
        #expect(HomeAgainLayout.settleScale(1) == 1)
    }

    @Test func theJoinedRoomFlashesThenFades() {
        #expect(HomeAgainLayout.flash(at: -0.1) == 0)
        #expect(HomeAgainLayout.flash(at: 0.15) == 1)
        #expect(HomeAgainLayout.flash(at: 0.6) > 0)
        #expect(HomeAgainLayout.flash(at: HomeAgainLayout.flashDuration) == 0)
    }
}

struct DoorSwingTests {

    @Test func aDoorSwingsIntoTheRoomItLeadsTo() {
        // The kitchen doorway: a vertical gap on the wall at x 300, the
        // kitchen to its right.
        let hinge = CGPoint(x: 300, y: 58)
        let end = CGPoint(x: 300, y: 108)
        let kitchen = CGPoint(x: 432, y: 79)
        let open = ClosedRoomArt.swing(from: hinge, to: end, by: .pi / 2, toward: kitchen)
        #expect(abs(open.x - 350) < 0.001 && abs(open.y - 58) < 0.001)
        let shut = ClosedRoomArt.swing(from: hinge, to: end, by: 0, toward: kitchen)
        #expect(abs(shut.x - end.x) < 0.001 && abs(shut.y - end.y) < 0.001)
        let living = CGPoint(x: 150, y: 173)
        #expect(ClosedRoomArt.swing(from: hinge, to: end, by: .pi / 2, toward: living).x < 300)
    }
}

struct SparkleSweepTests {

    @Test func theSparklesLastAboutASecondAndAHalf() {
        #expect(SparkleSweep.isShowing(at: 0))
        #expect(SparkleSweep.isShowing(at: 1.4))
        #expect(!SparkleSweep.isShowing(at: 1.5))
        #expect(!SparkleSweep.isShowing(at: 10))
    }

    @Test(arguments: [false, true])
    func everySparkleShowsThenFadesAway(reduceMotion: Bool) {
        for index in SparkleSweep.spots.indices {
            #expect(SparkleSweep.opacity(of: index, at: 0.8, reduceMotion: reduceMotion) > 0.5)
            #expect(SparkleSweep.opacity(of: index, at: SparkleSweep.duration, reduceMotion: reduceMotion) == 0)
        }
    }

    @Test func theSparklesSweepInFromTheLeft() {
        let leftmost = SparkleSweep.spots.indices.min { SparkleSweep.spots[$0].x < SparkleSweep.spots[$1].x }!
        let rightmost = SparkleSweep.spots.indices.max { SparkleSweep.spots[$0].x < SparkleSweep.spots[$1].x }!
        #expect(SparkleSweep.opacity(of: leftmost, at: 0.15, reduceMotion: false)
                > SparkleSweep.opacity(of: rightmost, at: 0.15, reduceMotion: false))
    }

    @Test func withReduceMotionTheSparklesNeverMove() {
        for index in SparkleSweep.spots.indices {
            let start = SparkleSweep.position(of: index, at: 0, reduceMotion: true)
            #expect(SparkleSweep.position(of: index, at: 1.2, reduceMotion: true) == start)
        }
    }

    @Test func theSparklesStayOnTheScreenAsTheyDrift() {
        for index in SparkleSweep.spots.indices {
            for elapsed in stride(from: 0.0, through: SparkleSweep.duration, by: 0.1) {
                let spot = SparkleSweep.position(of: index, at: elapsed, reduceMotion: false)
                #expect(spot.x > 0 && spot.x < 1 && spot.y > 0 && spot.y < 1)
            }
        }
    }
}

