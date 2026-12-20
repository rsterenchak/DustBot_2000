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

    @Test func theRoomsHandedOutAreExactlyTheKitchenAndTheBedroom() {
        let collection = PlayerCollection(fileURL: temporaryFile())
        var rooms: [Room] = []
        while !PlayerCollection.unlockOrder.allSatisfy(collection.owns) {
            if case .room(let room) = collection.awardNext() { rooms.append(room) }
        }
        #expect(rooms == [.kitchen, .bedroom])
        let unowned = PlayerCollection.unlockOrder.compactMap { reward -> Room? in
            guard case .room(let room) = reward, !CollectionState.starting.rooms.contains(room) else { return nil }
            return room
        }
        #expect(unowned == [.kitchen, .bedroom])
    }

    @Test func everyRoomRewardIsARoomOfTheHome() {
        let homeRooms = Set(FloorPlan.standard.rooms.map(\.kind))
        for reward in PlayerCollection.unlockOrder {
            if case .room(let room) = reward {
                #expect(homeRooms.contains(room.kind), "\(room) is not a room of the home")
            }
        }
        #expect(Set(Room.allCases.map(\.kind)) == homeRooms)
    }

    @Test func aSaveListingTheHallwayLoadsWithoutItAndKeepsTheRest() throws {
        let url = temporaryFile()
        try write("""
            {"models":[1,2],"colours":["charcoal","teal"],"rooms":["livingRoom","hallway","kitchen","bathroom"],
             "stickers":["star"],"selectedModel":2,"selectedColour":"teal","selectedRoom":"kitchen"}
            """, to: url)
        let state = PlayerCollection(fileURL: url).state
        #expect(state.rooms == [.livingRoom, .kitchen])
        #expect(state.models == [1, 2])
        #expect(state.colours == [.charcoal, .teal])
        #expect(state.stickers == [.star])
        #expect(state.selectedModel == 2)
        #expect(state.selectedColour == .teal)
        #expect(state.selectedRoom == .kitchen)
    }

    @Test func aSaveHoldingTheRetiredRocketLoadsWithItsOtherItems() throws {
        let url = temporaryFile()
        try write("""
            {"models":[1,2],"colours":["charcoal","teal"],"rooms":["livingRoom","kitchen"],
             "stickers":["star","rocket","heart"],"selectedModel":2,"selectedColour":"teal","selectedRoom":"kitchen"}
            """, to: url)
        let state = PlayerCollection(fileURL: url).state
        #expect(state.stickers == [.star, .heart])
        #expect(state.models == [1, 2])
        #expect(state.colours == [.charcoal, .teal])
        #expect(state.rooms == [.livingRoom, .kitchen])
        #expect(state.selectedModel == 2)
        #expect(state.selectedColour == .teal)
        #expect(state.selectedRoom == .kitchen)
    }

    @Test func thereIsNoSpaceThemedSticker() {
        #expect(Sticker(rawValue: "rocket") == nil)
        #expect(Sticker.allCases.contains(.house))
    }

    @Test func anEarnedModelOrColourBecomesTheSelectedOne() {
        let url = temporaryFile()
        let collection = PlayerCollection(fileURL: url)
        collection.awardNext() // a room
        let colour = collection.awardNext()
        let model = collection.awardNext()
        guard case .colour(let earnedColour) = colour, case .model(let earnedModel) = model else {
            Issue.record("expected a colour then a model, got \(colour) and \(model)")
            return
        }
        collection.selectEarned(colour)
        collection.selectEarned(model)
        #expect(collection.state.selectedColour == earnedColour)
        #expect(collection.state.selectedModel == earnedModel)
        let reloaded = PlayerCollection(fileURL: url).state
        #expect(reloaded.selectedColour == earnedColour)
        #expect(reloaded.selectedModel == earnedModel)
    }

    @Test func anEarnedRoomOrStickerLeavesTheSelectionAlone() {
        let collection = PlayerCollection(fileURL: temporaryFile())
        let before = collection.state
        collection.selectEarned(collection.awardNext()) // the kitchen
        collection.selectEarned(.sticker(.star))
        #expect(collection.state.selectedModel == before.selectedModel)
        #expect(collection.state.selectedColour == before.selectedColour)
        #expect(collection.state.selectedRoom == before.selectedRoom)
    }

    @Test func selectionOnlyAcceptsOwnedItems() {
        let collection = PlayerCollection(fileURL: temporaryFile())
        collection.selectModel(3)
        collection.selectColour(.red)
        collection.selectRoom(.bedroom)
        #expect(collection.state.selectedModel == 1)
        #expect(collection.state.selectedColour == .charcoal)
        #expect(collection.state.selectedRoom == .livingRoom)
    }

    @Test func unreadableFileStartsFresh() throws {
        let url = temporaryFile()
        let bytes = Data("not json".utf8)
        try write(bytes, to: url)
        #expect(PlayerCollection(fileURL: url).state == .starting)
        let movedAside = url.deletingLastPathComponent().appending(path: "collection.unreadable.json")
        #expect(try Data(contentsOf: movedAside) == bytes)
    }

    @Test func unreadableFileReplacesAnEarlierMovedAsideFile() throws {
        let url = temporaryFile()
        let movedAside = url.deletingLastPathComponent().appending(path: "collection.unreadable.json")
        try write(Data("older".utf8), to: movedAside)
        try write(Data("newer".utf8), to: url)
        #expect(PlayerCollection(fileURL: url).state == .starting)
        #expect(try Data(contentsOf: movedAside) == Data("newer".utf8))
    }

    @Test func missingFileMovesNothingAside() {
        let url = temporaryFile()
        #expect(PlayerCollection(fileURL: url).state == .starting)
        let movedAside = url.deletingLastPathComponent().appending(path: "collection.unreadable.json")
        #expect(!FileManager.default.fileExists(atPath: movedAside.path))
    }

    // MARK: Lenient loading

    @Test func saveMissingStickersKeepsEverythingElse() throws {
        let url = temporaryFile()
        try write("""
            {"models":[1,2],"colours":["charcoal","teal"],"rooms":["livingRoom","kitchen"],
             "selectedModel":2,"selectedColour":"teal","selectedRoom":"kitchen"}
            """, to: url)
        let state = PlayerCollection(fileURL: url).state
        #expect(state.models == [1, 2])
        #expect(state.colours == [.charcoal, .teal])
        #expect(state.rooms == [.livingRoom, .kitchen])
        #expect(state.stickers.isEmpty)
        #expect(state.selectedModel == 2)
        #expect(state.selectedColour == .teal)
        #expect(state.selectedRoom == .kitchen)
    }

    @Test func unknownColourIsSkippedAndTheKnownOnesKept() throws {
        let url = temporaryFile()
        try write("""
            {"models":[1],"colours":["charcoal","mauve","red"],"rooms":["livingRoom"],"stickers":["star"],
             "selectedModel":1,"selectedColour":"red","selectedRoom":"livingRoom"}
            """, to: url)
        let state = PlayerCollection(fileURL: url).state
        #expect(state.colours == [.charcoal, .red])
        #expect(state.stickers == [.star])
        #expect(state.selectedColour == .red)
    }

    @Test func unknownIdsOfEveryKindAreSkipped() throws {
        let url = temporaryFile()
        try write("""
            {"models":[1,99,3],"colours":["charcoal"],"rooms":["livingRoom","garage","bedroom"],
             "stickers":["star","moon"],"selectedModel":1,"selectedColour":"charcoal","selectedRoom":"livingRoom"}
            """, to: url)
        let state = PlayerCollection(fileURL: url).state
        #expect(state.models == [1, 3])
        #expect(state.rooms == [.livingRoom, .bedroom])
        #expect(state.stickers == [.star])
    }

    @Test func selectedModelThatIsNotOwnedFallsBackToModelOne() throws {
        let url = temporaryFile()
        try write("""
            {"models":[1,2],"colours":["charcoal"],"rooms":["livingRoom"],"stickers":[],
             "selectedModel":3,"selectedColour":"charcoal","selectedRoom":"livingRoom"}
            """, to: url)
        let state = PlayerCollection(fileURL: url).state
        #expect(state.models == [1, 2])
        #expect(state.selectedModel == 1)
    }

    @Test func unknownOrUnownedSelectionsFallBackToTheStartingOnes() throws {
        let url = temporaryFile()
        try write("""
            {"models":[1],"colours":["charcoal"],"rooms":["livingRoom"],"stickers":[],
             "selectedColour":"mauve","selectedRoom":"bathroom"}
            """, to: url)
        let state = PlayerCollection(fileURL: url).state
        #expect(state.selectedModel == 1)
        #expect(state.selectedColour == .charcoal)
        #expect(state.selectedRoom == .livingRoom)
    }

    @Test func startingItemsAreAlwaysOwnedAfterALoad() throws {
        let url = temporaryFile()
        try write("""
            {"models":[2],"colours":["teal"],"rooms":["kitchen"],"stickers":[],
             "selectedModel":2,"selectedColour":"teal","selectedRoom":"kitchen"}
            """, to: url)
        let collection = PlayerCollection(fileURL: url)
        #expect(collection.owns(.model(1)) && collection.owns(.model(2)))
        #expect(collection.owns(.colour(.charcoal)) && collection.owns(.colour(.teal)))
        #expect(collection.owns(.room(.livingRoom)) && collection.owns(.room(.kitchen)))
        #expect(collection.state.selectedModel == 2)
    }

    @Test func emptyObjectLoadsAsTheStartingCollection() throws {
        let url = temporaryFile()
        try write("{}", to: url)
        #expect(PlayerCollection(fileURL: url).state == .starting)
    }

    @Test func savedKeyNamesAreUnchanged() throws {
        let url = temporaryFile()
        PlayerCollection(fileURL: url).awardNext()
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        #expect(Set(object.map { Array($0.keys) } ?? []) == [
            "models", "colours", "rooms", "stickers", "selectedModel", "selectedColour", "selectedRoom",
        ])
    }

    private func write(_ json: String, to url: URL) throws {
        try write(Data(json.utf8), to: url)
    }

    private func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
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
