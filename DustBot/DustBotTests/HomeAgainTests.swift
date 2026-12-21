//
//  HomeAgainTests.swift
//  DustBotTests
//

import Foundation
import Testing
@testable import DustBot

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

    // MARK: Spoken names

    @Test func everyRewardHasASpokenName() {
        for reward in everyReward {
            #expect(!ParcelReveal.spokenName(for: reward).isEmpty, "\(reward) has no name")
        }
    }

    @Test func namesMatchTheBenchVoiceStyle() {
        #expect(ParcelReveal.spokenName(for: .room(.kitchen)) == "Kitchen")
        #expect(ParcelReveal.spokenName(for: .room(.bedroom)) == "Bedroom")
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
            #expect(FloorPlan.standard.rooms.contains { $0.kind == room.kind })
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

