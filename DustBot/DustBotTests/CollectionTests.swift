//
//  CollectionTests.swift
//  DustBotTests
//

import Foundation
import Testing
@testable import DustBot

@MainActor
struct CollectionTests {

    /// A fresh file in its own temporary folder, so tests never share a save.
    private func temporaryFile() -> URL {
        FileManager.default.temporaryDirectory
            .appending(path: UUID().uuidString)
            .appending(path: "collection.json")
    }

    private var ownableCount: Int {
        RobotCatalog.models.count + RobotColour.allCases.count + Room.allCases.count
    }

    // MARK: Catalog

    @Test func catalogHasTheThreeModels() {
        #expect(RobotCatalog.models.map(\.id) == [1, 2, 3])
        #expect(RobotCatalog.models.map(\.bodyShape) == [.round, .squareFront, .compact])
    }

    @Test func eachModelHasItsParts() {
        func count(_ model: RobotModel) -> [PartKind: Int] {
            model.parts.reduce(into: [:]) { $0[$1.kind, default: 0] += 1 }
        }
        #expect(count(RobotCatalog.round) == [.sideBrush: 1, .rollerBrush: 1, .mopPad: 2, .wheel: 2])
        #expect(count(RobotCatalog.squareFront) == [.sideBrush: 2, .rollerBrush: 2, .mopPlate: 1, .wheel: 2])
        #expect(count(RobotCatalog.compact) == [.sideBrush: 2, .rollerBrush: 1, .dustbin: 1, .wheel: 2])
    }

    @Test func outlinesSitOnTheBenchPictureAndNeverOverlap() {
        for model in RobotCatalog.models {
            let positions = model.parts.map(\.outlinePosition)
            for point in positions {
                #expect((0...300).contains(point.x) && (0...300).contains(point.y))
            }
            #expect(Set(positions.map { "\($0.x),\($0.y)" }).count == positions.count)
        }
    }

    @Test func everyPartHasASpokenName() {
        for kind in PartKind.allCases {
            #expect(!kind.spokenName.isEmpty)
        }
        #expect(RobotCatalog.round.parts[0].spokenName == "Side brush")
    }

    // MARK: Collection

    @Test func startsWithModelOneOnly() {
        let collection = PlayerCollection(fileURL: temporaryFile())
        #expect(collection.state.models == [1])
        #expect(collection.state.selectedModel == 1)
        #expect(collection.state.stickers.isEmpty)
    }

    @Test func saveAndLoadRoundTrip() {
        let url = temporaryFile()
        let collection = PlayerCollection(fileURL: url)
        for _ in 0..<5 { collection.awardNext() }
        collection.selectModel(2)
        collection.selectRoom(.kitchen)

        let reloaded = PlayerCollection(fileURL: url)
        #expect(reloaded.state == collection.state)
        #expect(reloaded.state != .starting)
    }

    @Test func savedFileIsJSON() throws {
        let url = temporaryFile()
        PlayerCollection(fileURL: url).awardNext()
        let data = try Data(contentsOf: url)
        let decoded = try JSONDecoder().decode(CollectionState.self, from: data)
        #expect(decoded.rooms.count == 2)
    }

    @Test func awardNextNeverRepeatsAnOwnedItem() {
        let collection = PlayerCollection(fileURL: temporaryFile())
        let alreadyOwned = PlayerCollection.unlockOrder.filter(collection.owns).count
        var seen: Set<Reward> = []
        for _ in 0..<(ownableCount - alreadyOwned) {
            let reward = collection.awardNext()
            #expect(!seen.contains(reward))
            if case .sticker = reward { Issue.record("Sticker handed out while items were unowned") }
            #expect(collection.owns(reward))
            seen.insert(reward)
        }
        #expect(PlayerCollection.unlockOrder.allSatisfy(collection.owns))
    }

    @Test func awardNextNeverRepeatsAcrossReloads() {
        let url = temporaryFile()
        var seen: Set<Reward> = []
        while !PlayerCollection.unlockOrder.allSatisfy(PlayerCollection(fileURL: url).owns) {
            let reward = PlayerCollection(fileURL: url).awardNext()
            #expect(seen.insert(reward).inserted, "\(reward) was handed out twice")
        }
    }

    @Test func consecutiveRewardsAreDifferentKinds() {
        let collection = PlayerCollection(fileURL: temporaryFile())
        let first = collection.awardNext()
        let second = collection.awardNext()
        #expect(kind(first) != kind(second))
    }

    @Test func onceEverythingIsOwnedACleanStillRevealsASticker() {
        let collection = PlayerCollection(fileURL: temporaryFile())
        while !PlayerCollection.unlockOrder.allSatisfy(collection.owns) { collection.awardNext() }
        #expect(collection.state.stickers.isEmpty)
        let before = collection.state
        for _ in 0..<(Sticker.allCases.count * 2) {
            guard case .sticker = collection.awardNext() else {
                Issue.record("Expected a sticker once everything is owned")
                return
            }
        }
        #expect(collection.state.stickers.count == Sticker.allCases.count * 2)
        #expect(collection.state.models == before.models)
        #expect(collection.state.colours == before.colours)
        #expect(collection.state.rooms == before.rooms)
    }

    @Test func rewardsAreNeverTakenAway() {
        let collection = PlayerCollection(fileURL: temporaryFile())
        var owned: [Reward] = PlayerCollection.unlockOrder.filter(collection.owns)
        for _ in 0..<(ownableCount + 3) {
            owned.append(collection.awardNext())
            #expect(owned.allSatisfy(collection.owns))
        }
    }

    @Test func selectionOnlyAcceptsOwnedItems() {
        let collection = PlayerCollection(fileURL: temporaryFile())
        collection.selectModel(3)
        collection.selectColour(.red)
        collection.selectRoom(.bathroom)
        #expect(collection.state.selectedModel == 1)
        #expect(collection.state.selectedColour == .charcoal)
        #expect(collection.state.selectedRoom == .livingRoom)
    }

    @Test func unreadableFileStartsFresh() throws {
        let url = temporaryFile()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: url)
        #expect(PlayerCollection(fileURL: url).state == .starting)
    }

    private func kind(_ reward: Reward) -> String {
        switch reward {
        case .model: "model"
        case .colour: "colour"
        case .room: "room"
        case .sticker: "sticker"
        }
    }
}
