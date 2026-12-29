//
//  ShelfTests.swift
//  DustBotTests
//

import CoreGraphics
import Foundation
import Testing
@testable import DustBot

@MainActor
struct ShelfContentsTests {

    /// A collection saved in its own temporary folder, after `cleans` cleans.
    private func collection(afterCleans cleans: Int = 0) -> PlayerCollection {
        let collection = PlayerCollection(fileURL: FileManager.default.temporaryDirectory
            .appending(path: UUID().uuidString)
            .appending(path: "collection.json"))
        for _ in 0..<cleans { collection.awardNext() }
        return collection
    }

    /// How many cleans it takes to own every model, colour and room.
    private var cleansToOwnEverything: Int {
        PlayerCollection.unlockOrder.count - 3
    }

    private func spots(_ contents: ShelfContents) -> [ShelfContents.Spot] {
        contents.robots + contents.colours + contents.rooms
    }

    // MARK: What it shows

    @Test func aFirstPlayShowsOneRobotOneColourAndTheLivingRoomAndTheRestAsOutlines() {
        let contents = ShelfContents(.starting, stickerRoom: 8)
        #expect(contents.robots.map(\.item) == RobotCatalog.models.map { Reward.model($0.id) })
        #expect(contents.colours.map(\.item) == RobotColour.allCases.map(Reward.colour))
        #expect(contents.rooms.map(\.item) == Room.allCases.map(Reward.room))

        let first: [Reward] = [.model(1), .colour(.charcoal), .room(.livingRoom)]
        #expect(spots(contents).filter(\.isOwned).map(\.item) == first)
        #expect(spots(contents).filter(\.isPicked).map(\.item) == first)
        #expect(contents.stickers.isEmpty)
    }

    @Test func withEverythingOwnedNothingIsAnOutline() {
        let collection = collection(afterCleans: cleansToOwnEverything)
        let contents = ShelfContents(collection.state, stickerRoom: 8)
        #expect(spots(contents).count == PlayerCollection.unlockOrder.count)
        #expect(spots(contents).filter { !$0.isOwned }.isEmpty)
        #expect(contents.stickers.isEmpty)
    }

    @Test func eachThingEarnedIsInFullStraightAfterItsClean() {
        let collection = collection()
        for _ in 0..<cleansToOwnEverything {
            let before = ShelfContents(collection.state, stickerRoom: 8)
            let earned = collection.awardNext()
            let after = ShelfContents(collection.state, stickerRoom: 8)
            #expect(spots(before).first { $0.item == earned }?.isOwned == false)
            #expect(spots(after).first { $0.item == earned }?.isOwned == true)
        }
        #expect(collection.awardNext() == .sticker(.star))
        #expect(ShelfContents(collection.state, stickerRoom: 8).stickers.map(\.sticker) == [.star])
    }

    @Test func theNewestStickersAreShownWhenThereAreMoreThanFit() {
        var state = CollectionState.starting
        state.stickers = [.star, .heart, .sparkle, .house, .star, .heart]

        let all = ShelfContents(state, stickerRoom: 6).stickers
        #expect(all.map(\.sticker) == state.stickers)

        let some = ShelfContents(state, stickerRoom: 4).stickers
        #expect(some.map(\.sticker) == [.sparkle, .house, .star, .heart])
        #expect(some.map(\.id) == [2, 3, 4, 5])
        #expect(ShelfContents(state, stickerRoom: 0).stickers.isEmpty)
    }

    @Test func theOwnedRoomsOfThePickedPlaceAreRinged() {
        var state = CollectionState.starting
        state.rooms = [.livingRoom, .kitchen, .loadingBay]
        #expect(ShelfContents(state, stickerRoom: 0).rooms.filter(\.isPicked).map(\.item)
            == [.room(.livingRoom), .room(.kitchen)])
        state.selectedPlace = .warehouse
        #expect(ShelfContents(state, stickerRoom: 0).rooms.filter(\.isPicked).map(\.item) == [.room(.loadingBay)])
        state.rooms += [.carBay, .workshop, .storage]
        state.selectedPlace = .garage
        #expect(ShelfContents(state, stickerRoom: 0).rooms.filter(\.isPicked).map(\.item)
            == [.room(.carBay), .room(.workshop), .room(.storage)])
    }

    @Test func ownedThingsAreNamedAsHomeAgainNamesThemAndOutlinesGiveNothingAway() {
        let contents = ShelfContents(.starting, stickerRoom: 0)
        #expect(contents.robots.first?.spokenName == "Round robot")
        #expect(contents.robots.count == RobotCatalog.models.count)
        #expect(contents.robots.dropFirst().allSatisfy { $0.spokenName == "Empty spot" })
        #expect(contents.colours[0].spokenName == "Charcoal")
        #expect(contents.rooms[0].spokenName == "Living room")
        #expect(Set(spots(contents).filter { !$0.isOwned }.map(\.spokenName)) == ["Empty spot"])
        #expect(ShelfContents.StickerSpot(id: 0, sticker: .heart).spokenName == "Heart")
    }

    // MARK: Touching

    @Test func aTouchOnAnOutlineChangesNoSelection() {
        let collection = collection()
        let before = collection.state
        for spot in spots(ShelfContents(before, stickerRoom: 0)) where !spot.isOwned {
            #expect(spot.pick == nil)
            // Even if one got through, the collection turns it away.
            collection.selectOwned(spot.item)
            #expect(collection.state == before)
        }
    }

    @Test func aTouchOnAnythingOwnedMovesTheRingToIt() throws {
        let collection = collection(afterCleans: cleansToOwnEverything)
        for spot in spots(ShelfContents(collection.state, stickerRoom: 0)) {
            collection.selectOwned(try #require(spot.pick))
            let after = ShelfContents(collection.state, stickerRoom: 0)
            #expect(spots(after).first { $0.item == spot.item }?.isPicked == true)
            #expect(after.robots.filter(\.isPicked).count == 1)
            #expect(after.colours.filter(\.isPicked).count == 1)
        }
        // The last of each kind touched is what the next play uses.
        #expect(collection.state.selectedModel == RobotCatalog.models.last?.id)
        #expect(collection.state.selectedColour == .blue)
        #expect(collection.state.planToClean.place == .garage)
    }

    @Test func aRoomPicksItsPlaceAndAStickerPicksNothing() {
        let collection = collection(afterCleans: cleansToOwnEverything + 1)
        collection.selectOwned(.room(.loadingBay))
        #expect(collection.state.selectedPlace == .warehouse)
        collection.selectOwned(.room(.storage))
        #expect(collection.state.selectedPlace == .garage)
        collection.selectOwned(.room(.bedroom))
        #expect(collection.state.selectedPlace == .home)

        let before = collection.state
        collection.selectOwned(.sticker(.star))
        #expect(collection.state == before)
    }
}

struct ShelfLayoutTests {

    /// Whole screens from the smallest iPhone to the largest iPad, and what
    /// the safe area leaves of a small and a medium iPhone.
    static let screens = [
        CGSize(width: 568, height: 320), CGSize(width: 667, height: 375), CGSize(width: 712, height: 354),
        CGSize(width: 734, height: 369), CGSize(width: 844, height: 390), CGSize(width: 932, height: 430),
        CGSize(width: 1024, height: 768), CGSize(width: 1194, height: 834), CGSize(width: 1366, height: 1024),
    ]

    private func items(_ layout: ShelfLayout) -> [CGRect] {
        [layout.backFrame] + layout.robotFrames + layout.colourFrames + layout.roomFrames + layout.stickerFrames
    }

    @Test(arguments: screens)
    func everythingIsOnTheScreenAndNothingOverlaps(size: CGSize) {
        let layout = ShelfLayout(size: size)
        let screen = CGRect(origin: .zero, size: size)
        // Things rest on their boards, so let edges that only meet pass.
        let frames = (items(layout) + layout.boardFrames).map { $0.insetBy(dx: 0.01, dy: 0.01) }
        for frame in frames {
            #expect(screen.contains(frame), "\(frame) leaves \(size)")
        }
        for i in frames.indices {
            for j in frames.indices where j > i {
                #expect(!frames[i].intersects(frames[j]), "\(frames[i]) overlaps \(frames[j]) on \(size)")
            }
        }
    }

    @Test(arguments: screens)
    func thereIsAPlaceForEverythingLargeEnoughToTouch(size: CGSize) {
        let layout = ShelfLayout(size: size)
        #expect(layout.boardFrames.count == 3)
        #expect(layout.robotFrames.count == RobotCatalog.models.count)
        #expect(layout.colourFrames.count == RobotColour.allCases.count)
        #expect(layout.roomFrames.count == Room.allCases.count)
        // Three each for the home, the warehouse and the garage.
        #expect(layout.roomFrames.count == 9)
        #expect(layout.stickerFrames.count >= Sticker.allCases.count)
        for frame in items(layout) {
            #expect(frame.width >= ShelfLayout.minimumTouch && frame.height >= ShelfLayout.minimumTouch)
        }
    }

    @Test(arguments: screens)
    func eachKindStandsOnItsOwnBoardWithTheStickersRightOfTheRooms(size: CGSize) throws {
        let layout = ShelfLayout(size: size)
        for (row, board) in zip([layout.robotFrames, layout.colourFrames, layout.roomFrames], layout.boardFrames) {
            #expect(row.allSatisfy { abs($0.maxY - board.minY) < 0.001 })
            #expect(zip(row, row.dropFirst()).allSatisfy { $0.maxX < $1.minX })
        }
        let firstSticker = try #require(layout.stickerFrames.first)
        #expect(abs(firstSticker.maxY - layout.boardFrames[2].minY) < 0.001)
        let lastRoom = try #require(layout.roomFrames.last)
        #expect(layout.stickerFrames.allSatisfy { $0.minX > lastRoom.maxX })
    }

    /// Only the smallest screens lower the upper boards' space for the
    /// stickers, and even there the bottom board has the most by little.
    @Test(arguments: screens)
    func theBoardsAreEvenlySpacedWhereTheStickersFitThatWay(size: CGSize) {
        let boards = ShelfLayout(size: size).boardFrames
        let upper = boards[1].minY - boards[0].minY, bottom = boards[2].minY - boards[1].minY
        if size.height >= 369 {
            #expect(abs(bottom - upper) < 0.001)
        } else {
            #expect(bottom > upper && bottom - upper < 20)
        }
    }

    @Test func aScreenWithNoSizeYetIsHarmless() {
        #expect(!ShelfLayout(size: .zero).stickerFrames.isEmpty)
    }
}
