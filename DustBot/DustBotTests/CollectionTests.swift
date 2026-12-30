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

    @Test func catalogHasTheSevenModels() {
        #expect(RobotCatalog.models.map(\.id) == [1, 2, 3, 4, 5, 6, 7])
        #expect(RobotCatalog.models.map(\.bodyShape)
            == [.round, .squareFront, .compact, .sweeper, .slim, .scrubber, .drumVac])
    }

    @Test func eachModelHasItsParts() {
        func count(_ model: RobotModel) -> [PartKind: Int] {
            model.parts.reduce(into: [:]) { $0[$1.kind, default: 0] += 1 }
        }
        #expect(count(RobotCatalog.round) == [.sideBrush: 1, .rollerBrush: 1, .mopPad: 2, .wheel: 2])
        #expect(count(RobotCatalog.squareFront) == [.sideBrush: 2, .rollerBrush: 2, .mopPlate: 1, .wheel: 2])
        #expect(count(RobotCatalog.compact) == [.sideBrush: 2, .rollerBrush: 1, .dustbin: 1, .wheel: 2])
        #expect(count(RobotCatalog.sweeper) == [.bigBrush: 2, .rollerBrush: 1, .hopper: 1, .wheel: 2])
        #expect(count(RobotCatalog.slim) == [.camera: 1, .sideBrush: 1, .rollerBrush: 1, .battery: 1, .wheel: 2])
        #expect(count(RobotCatalog.scrubber) == [.scrubPad: 1, .waterTank: 1, .squeegee: 1, .wheel: 2])
        #expect(count(RobotCatalog.drumVac) == [.nozzle: 1, .hose: 1, .filter: 1, .wheel: 2])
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

    @Test func theRoomsHandedOutAreTheRestOfTheHomeThenTheWarehouseAndThenTheGarage() {
        let collection = PlayerCollection(fileURL: temporaryFile())
        var rooms: [Room] = []
        while !PlayerCollection.unlockOrder.allSatisfy(collection.owns) {
            if case .room(let room) = collection.awardNext() { rooms.append(room) }
        }
        #expect(rooms == [.kitchen, .bedroom, .loadingBay, .aisles, .racking, .carBay, .workshop, .storage])
        let unowned = PlayerCollection.unlockOrder.compactMap { reward -> Room? in
            guard case .room(let room) = reward, !CollectionState.starting.rooms.contains(room) else { return nil }
            return room
        }
        #expect(unowned == [.kitchen, .bedroom, .loadingBay, .aisles, .racking, .carBay, .workshop, .storage])
    }

    @Test func theRewardOrderIsExactlyAsListed() {
        let collection = PlayerCollection(fileURL: temporaryFile())
        let earned = (0..<19).map { _ in collection.awardNext() }
        #expect(earned == [
            .room(.kitchen), .colour(.white), .room(.bedroom), .model(2), .room(.loadingBay),
            .colour(.teal), .model(3), .colour(.sand), .model(4), .colour(.red), .model(5), .colour(.blue),
            .model(6), .room(.aisles), .room(.racking), .room(.carBay), .model(7), .room(.workshop), .room(.storage),
        ])
        guard case .sticker = collection.awardNext() else {
            Issue.record("Expected stickers once everything is owned")
            return
        }
    }

    @Test func everyRoomRewardIsARoomOfItsPlace() {
        for reward in PlayerCollection.unlockOrder {
            if case .room(let room) = reward {
                let plan = room.kind.place.plan
                #expect(plan.rooms.contains { $0.kind == room.kind }, "\(room) is not a room of its place")
            }
        }
        // Every room there is can be earned.
        #expect(Room.allCases.map(\.kind) == RoomKind.allCases)
    }

    @Test func aSaveOwningEverythingElseEarnsTheAislesNext() throws {
        let url = temporaryFile()
        try write("""
            {"models":[1,2,3,4,5,6],"colours":["charcoal","white","teal","sand","red","blue"],
             "rooms":["livingRoom","kitchen","bedroom","loadingBay"],"stickers":["star","heart"],
             "selectedModel":3,"selectedColour":"blue","selectedRoom":"livingRoom","selectedPlace":"warehouse"}
            """, to: url)
        let collection = PlayerCollection(fileURL: url)
        #expect(collection.state.planToClean == FloorPlan.warehouse.opening(only: [.loadingBay]))

        let earned = collection.awardNext()
        #expect(earned == .room(.aisles))
        collection.selectEarned(earned)
        #expect(collection.state.planToClean == FloorPlan.warehouse.opening(only: [.loadingBay, .aisles]))
        #expect(collection.state.planToClean.closedDoorways.map(\.room) == [.racking])

        // The racking comes straight after, and the aisles stay.
        #expect(collection.awardNext() == .room(.racking))
        #expect(PlayerCollection(fileURL: url).state.rooms.suffix(2) == [.aisles, .racking])
    }

    @Test func aSaveOwningEverythingUpToTheAislesEarnsTheRackingNext() throws {
        let url = temporaryFile()
        try write("""
            {"models":[1,2,3,4,5,6],"colours":["charcoal","white","teal","sand","red","blue"],
             "rooms":["livingRoom","kitchen","bedroom","loadingBay","aisles"],"stickers":["star","heart"],
             "selectedModel":3,"selectedColour":"blue","selectedRoom":"livingRoom","selectedPlace":"warehouse"}
            """, to: url)
        let collection = PlayerCollection(fileURL: url)
        #expect(collection.state.planToClean == FloorPlan.warehouse.opening(only: [.loadingBay, .aisles]))

        let earned = collection.awardNext()
        #expect(earned == .room(.racking))
        collection.selectEarned(earned)
        #expect(collection.state.planToClean == FloorPlan.warehouse)
        #expect(collection.state.planToClean.closedDoorways.isEmpty)

        // The car bay comes straight after, and the racking stays.
        #expect(collection.awardNext() == .room(.carBay))
        #expect(PlayerCollection(fileURL: url).state.rooms.suffix(2) == [.racking, .carBay])
    }

    @Test func aSaveOwningEverythingUpToTheRackingEarnsTheCarBayNext() throws {
        let url = temporaryFile()
        try write("""
            {"models":[1,2,3,4,5,6],"colours":["charcoal","white","teal","sand","red","blue"],
             "rooms":["livingRoom","kitchen","bedroom","loadingBay","aisles","racking"],
             "stickers":["star","heart"],
             "selectedModel":3,"selectedColour":"blue","selectedRoom":"livingRoom","selectedPlace":"warehouse"}
            """, to: url)
        let collection = PlayerCollection(fileURL: url)
        // Until the car bay is earned the save plays as it did.
        #expect(collection.state.planToClean == FloorPlan.warehouse)
        #expect(collection.state.stickers == [.star, .heart])

        let earned = collection.awardNext()
        #expect(earned == .room(.carBay))
        // On Home again, before the player goes on, the place has not moved.
        #expect(collection.state.selectedPlace == .warehouse)
        collection.selectEarned(earned)
        #expect(collection.state.selectedPlace == .garage)
        #expect(collection.state.planToClean == FloorPlan.garage.opening(only: [.carBay]))
        #expect(collection.state.planToClean.closedDoorways.map(\.room) == [.workshop, .storage])

        // The drum vacuum comes straight after and then the workshop, and the
        // car bay stays.
        #expect(collection.awardNext() == .model(7))
        #expect(collection.awardNext() == .room(.workshop))
        #expect(PlayerCollection(fileURL: url).state.rooms.suffix(2) == [.carBay, .workshop])
    }

    @Test func aSaveOwningEverythingUpToTheCarBayEarnsTheWorkshopNext() throws {
        let url = temporaryFile()
        try write("""
            {"models":[1,2,3,4,5,6,7],"colours":["charcoal","white","teal","sand","red","blue"],
             "rooms":["livingRoom","kitchen","bedroom","loadingBay","aisles","racking","carBay"],
             "stickers":["star","heart"],
             "selectedModel":3,"selectedColour":"blue","selectedRoom":"livingRoom","selectedPlace":"garage"}
            """, to: url)
        let collection = PlayerCollection(fileURL: url)
        // Until the workshop is earned the save plays as it did.
        #expect(collection.state.planToClean == FloorPlan.garage.opening(only: [.carBay]))
        #expect(collection.state.stickers == [.star, .heart])

        let earned = collection.awardNext()
        #expect(earned == .room(.workshop))
        collection.selectEarned(earned)
        #expect(collection.state.planToClean == FloorPlan.garage.opening(only: [.carBay, .workshop]))
        #expect(collection.state.planToClean.closedDoorways.map(\.room) == [.storage])

        // The storage comes straight after, and the workshop stays.
        #expect(collection.awardNext() == .room(.storage))
        #expect(PlayerCollection(fileURL: url).state.rooms.suffix(2) == [.workshop, .storage])
    }

    @Test func aSaveOwningEverythingElseEarnsTheStorageNextAndThenStickers() throws {
        let url = temporaryFile()
        try write("""
            {"models":[1,2,3,4,5,6,7],"colours":["charcoal","white","teal","sand","red","blue"],
             "rooms":["livingRoom","kitchen","bedroom","loadingBay","aisles","racking","carBay","workshop"],
             "stickers":["star","heart"],
             "selectedModel":3,"selectedColour":"blue","selectedRoom":"livingRoom","selectedPlace":"garage"}
            """, to: url)
        let collection = PlayerCollection(fileURL: url)
        // Until the storage is earned the save plays as it did.
        #expect(collection.state.planToClean == FloorPlan.garage.opening(only: [.carBay, .workshop]))
        #expect(collection.state.stickers == [.star, .heart])

        let earned = collection.awardNext()
        #expect(earned == .room(.storage))
        collection.selectEarned(earned)
        #expect(collection.state.planToClean == FloorPlan.garage)
        #expect(collection.state.planToClean.closedDoorways.isEmpty)

        // The stickers carry on where they left off, and the garage stays.
        let sticker = collection.awardNext()
        #expect(sticker == .sticker(.sparkle))
        collection.selectEarned(sticker)
        let reloaded = PlayerCollection(fileURL: url).state
        #expect(reloaded.selectedPlace == .garage)
        #expect(reloaded.rooms.suffix(2) == [.workshop, .storage])

        // The other places can still be picked.
        collection.selectPlace(.warehouse)
        #expect(collection.state.planToClean == FloorPlan.warehouse)
        collection.selectPlace(.home)
        #expect(collection.state.planToClean == FloorPlan.standard)
    }

    @Test func aSaveOwningModelsOneToThreeAndEverythingElseEarnsTheOtherFourInOrder() throws {
        let url = temporaryFile()
        try write("""
            {"models":[1,2,3],"colours":["charcoal","white","teal","sand","red","blue"],
             "rooms":["livingRoom","kitchen","bedroom","loadingBay","aisles","racking","carBay","workshop","storage"],
             "stickers":["star","heart"],
             "selectedModel":3,"selectedColour":"blue","selectedRoom":"livingRoom","selectedPlace":"garage"}
            """, to: url)
        let collection = PlayerCollection(fileURL: url)
        let before = collection.state
        #expect(before.models == [1, 2, 3])
        #expect(before.selectedModel == 3)

        let earned = collection.awardNext()
        #expect(earned == .model(4))
        var expected = before
        expected.models.append(4)
        #expect(collection.state == expected)
        #expect(PlayerCollection(fileURL: url).state == expected)

        collection.selectEarned(earned)
        #expect(PlayerCollection(fileURL: url).state.selectedModel == 4)

        // The slim robot comes straight after, and the sweeper stays.
        #expect(collection.awardNext() == .model(5))
        expected.models.append(5)
        expected.selectedModel = 4
        #expect(PlayerCollection(fileURL: url).state == expected)

        // And the scrubber after that.
        #expect(collection.awardNext() == .model(6))
        expected.models.append(6)
        #expect(PlayerCollection(fileURL: url).state == expected)

        // And the drum vacuum last.
        #expect(collection.awardNext() == .model(7))
        expected.models.append(7)
        #expect(PlayerCollection(fileURL: url).state == expected)
    }

    @Test func aSaveOwningEverythingButTheSlimRobotEarnsItNextAndThenStickers() throws {
        let url = temporaryFile()
        try write("""
            {"models":[1,2,3,4,6,7],"colours":["charcoal","white","teal","sand","red","blue"],
             "rooms":["livingRoom","kitchen","bedroom","loadingBay","aisles","racking","carBay","workshop","storage"],
             "stickers":["star","heart"],
             "selectedModel":4,"selectedColour":"blue","selectedRoom":"livingRoom","selectedPlace":"garage"}
            """, to: url)
        let collection = PlayerCollection(fileURL: url)
        let before = collection.state
        #expect(before.models == [1, 2, 3, 4, 6, 7])
        #expect(before.selectedModel == 4)

        let earned = collection.awardNext()
        #expect(earned == .model(5))
        var expected = before
        expected.models.append(5)
        #expect(collection.state == expected)
        #expect(PlayerCollection(fileURL: url).state == expected)

        collection.selectEarned(earned)
        #expect(PlayerCollection(fileURL: url).state.selectedModel == 5)

        // The stickers carry on where they left off.
        #expect(collection.awardNext() == .sticker(.sparkle))
        #expect(collection.awardNext() == .sticker(.house))
        #expect(PlayerCollection(fileURL: url).state.models == [1, 2, 3, 4, 6, 7, 5])
    }

    @Test func aSaveOwningEverythingButTheScrubberEarnsItNextAndThenStickers() throws {
        let url = temporaryFile()
        try write("""
            {"models":[1,2,3,4,5,7],"colours":["charcoal","white","teal","sand","red","blue"],
             "rooms":["livingRoom","kitchen","bedroom","loadingBay","aisles","racking","carBay","workshop","storage"],
             "stickers":["star","heart"],
             "selectedModel":4,"selectedColour":"blue","selectedRoom":"livingRoom","selectedPlace":"garage"}
            """, to: url)
        let collection = PlayerCollection(fileURL: url)
        let before = collection.state
        #expect(before.models == [1, 2, 3, 4, 5, 7])
        #expect(before.selectedModel == 4)

        let earned = collection.awardNext()
        #expect(earned == .model(6))
        var expected = before
        expected.models.append(6)
        #expect(collection.state == expected)
        #expect(PlayerCollection(fileURL: url).state == expected)

        collection.selectEarned(earned)
        #expect(PlayerCollection(fileURL: url).state.selectedModel == 6)

        // The stickers carry on where they left off.
        #expect(collection.awardNext() == .sticker(.sparkle))
        #expect(collection.awardNext() == .sticker(.house))
        #expect(PlayerCollection(fileURL: url).state.models == [1, 2, 3, 4, 5, 7, 6])
    }

    @Test func aSaveOwningEverythingButTheDrumVacuumEarnsItNextAndThenStickers() throws {
        let url = temporaryFile()
        try write("""
            {"models":[1,2,3,4,5,6],"colours":["charcoal","white","teal","sand","red","blue"],
             "rooms":["livingRoom","kitchen","bedroom","loadingBay","aisles","racking","carBay","workshop","storage"],
             "stickers":["star","heart"],
             "selectedModel":4,"selectedColour":"blue","selectedRoom":"livingRoom","selectedPlace":"garage"}
            """, to: url)
        let collection = PlayerCollection(fileURL: url)
        let before = collection.state
        #expect(before.models == [1, 2, 3, 4, 5, 6])
        #expect(before.selectedModel == 4)

        let earned = collection.awardNext()
        #expect(earned == .model(7))
        var expected = before
        expected.models.append(7)
        #expect(collection.state == expected)
        #expect(PlayerCollection(fileURL: url).state == expected)

        collection.selectEarned(earned)
        #expect(PlayerCollection(fileURL: url).state.selectedModel == 7)

        // The stickers carry on where they left off.
        #expect(collection.awardNext() == .sticker(.sparkle))
        #expect(collection.awardNext() == .sticker(.house))
        #expect(PlayerCollection(fileURL: url).state.models == [1, 2, 3, 4, 5, 6, 7])
    }

    // MARK: Places

    @Test func aFirstPlayCleansTheHomeWithOnlyTheLivingRoomOpen() {
        let state = PlayerCollection(fileURL: temporaryFile()).state
        #expect(state.selectedPlace == .home)
        #expect(state.planToClean == FloorPlan.standard.opening(only: [.livingRoom]))
    }

    @Test func thePlaceChangesWhenTheLoadingBayIsEarnedAndThePlayerGoesOn() {
        let url = temporaryFile()
        let collection = PlayerCollection(fileURL: url)
        for _ in 0..<4 {
            collection.selectEarned(collection.awardNext())
            #expect(collection.state.selectedPlace == .home)
            #expect(collection.state.planToClean.place == .home)
        }
        #expect(collection.state.planToClean == FloorPlan.standard)

        let loadingBay = collection.awardNext()
        #expect(loadingBay == .room(.loadingBay))
        // On Home again, before the player goes on, the place has not moved.
        #expect(collection.state.selectedPlace == .home)

        collection.selectEarned(loadingBay)
        #expect(collection.state.selectedPlace == .warehouse)
        #expect(PlayerCollection(fileURL: url).state.selectedPlace == .warehouse)

        // The next clean is in the warehouse, the other two zones shut.
        let plan = collection.state.planToClean
        #expect(plan.place == .warehouse)
        #expect(plan.openRooms == [.loadingBay])
        #expect(Set(plan.closedDoorways.map(\.room)) == [.aisles, .racking])
        #expect(plan == FloorPlan.warehouse.opening(only: [.loadingBay]))

        // Later rewards keep the warehouse.
        collection.selectEarned(collection.awardNext())
        #expect(collection.state.selectedPlace == .warehouse)
    }

    @Test func aPickedModelIsSavedAndSurvivesAReload() {
        let url = temporaryFile()
        let collection = PlayerCollection(fileURL: url)
        while collection.state.models.count < 2 { collection.selectEarned(collection.awardNext()) }
        #expect(collection.state.selectedModel == RobotCatalog.squareFront.id)

        collection.selectModel(RobotCatalog.round.id)
        #expect(PlayerCollection(fileURL: url).state.selectedModel == RobotCatalog.round.id)

        collection.selectModel(RobotCatalog.squareFront.id)
        #expect(PlayerCollection(fileURL: url).state.selectedModel == RobotCatalog.squareFront.id)
    }

    @Test func aPickedColourAndPlaceAreSavedAndSurviveAReload() {
        let url = temporaryFile()
        let collection = PlayerCollection(fileURL: url)
        // Up to the loading bay: charcoal and white owned, the warehouse picked.
        for _ in 0..<5 { collection.selectEarned(collection.awardNext()) }
        #expect(collection.state.colours == [.charcoal, .white])
        #expect(collection.state.selectedColour == .white)
        #expect(collection.state.selectedPlace == .warehouse)

        collection.selectColour(.charcoal)
        collection.selectPlace(.home)
        let reloaded = PlayerCollection(fileURL: url).state
        #expect(reloaded.selectedColour == .charcoal)
        #expect(reloaded.selectedPlace == .home)

        collection.selectPlace(.warehouse)
        #expect(PlayerCollection(fileURL: url).state.selectedPlace == .warehouse)
    }

    @Test func pickingTheHomeAfterTheLoadingBayCleansTheWholeHomeAgain() {
        let collection = PlayerCollection(fileURL: temporaryFile())
        for _ in 0..<5 { collection.selectEarned(collection.awardNext()) }
        #expect(collection.state.planToClean.place == .warehouse)

        collection.selectPlace(.home)
        #expect(collection.state.planToClean == FloorPlan.standard)

        collection.selectPlace(.warehouse)
        #expect(collection.state.planToClean == FloorPlan.warehouse.opening(only: [.loadingBay]))
    }

    @Test func aPlaceWithNoRoomOwnedCannotBePicked() {
        let collection = PlayerCollection(fileURL: temporaryFile())
        collection.selectPlace(.warehouse)
        #expect(collection.state.selectedPlace == .home)
    }

    @Test func anOldSaveLoadsWithEverythingInItAndTheHomeAsThePlace() throws {
        let url = temporaryFile()
        try write("""
            {"models":[1,2],"colours":["charcoal","white"],"rooms":["livingRoom","kitchen","bedroom"],
             "stickers":[],"selectedModel":2,"selectedColour":"white","selectedRoom":"kitchen"}
            """, to: url)
        let collection = PlayerCollection(fileURL: url)
        let state = collection.state
        #expect(state.models == [1, 2])
        #expect(state.colours == [.charcoal, .white])
        #expect(state.rooms == [.livingRoom, .kitchen, .bedroom])
        #expect(state.selectedModel == 2)
        #expect(state.selectedColour == .white)
        #expect(state.selectedRoom == .kitchen)
        #expect(state.selectedPlace == .home)
        #expect(state.planToClean == FloorPlan.standard)
        // The next reward for this save is the loading bay.
        #expect(collection.awardNext() == .room(.loadingBay))
    }

    @Test func aSavedPlaceWithNoRoomOwnedOrUnknownFallsBackToTheHome() throws {
        for place in ["warehouse", "garage", "moon"] {
            let url = temporaryFile()
            try write("""
                {"models":[1],"colours":["charcoal"],"rooms":["livingRoom"],"stickers":[],
                 "selectedModel":1,"selectedColour":"charcoal","selectedRoom":"livingRoom","selectedPlace":"\(place)"}
                """, to: url)
            #expect(PlayerCollection(fileURL: url).state.selectedPlace == .home)
        }
    }

    @Test func aSavedWarehouseWithTheLoadingBayOwnedIsKept() throws {
        let url = temporaryFile()
        try write("""
            {"models":[1],"colours":["charcoal"],"rooms":["livingRoom","loadingBay"],"stickers":[],
             "selectedModel":1,"selectedColour":"charcoal","selectedRoom":"livingRoom","selectedPlace":"warehouse"}
            """, to: url)
        #expect(PlayerCollection(fileURL: url).state.selectedPlace == .warehouse)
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
        collection.awardNext() // the kitchen
        let colour = collection.awardNext()
        collection.awardNext() // the bedroom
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
        #expect(collection.state.selectedPlace == before.selectedPlace)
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

    @Test func savedKeyNamesAreUnchangedWithThePlaceAdded() throws {
        let url = temporaryFile()
        PlayerCollection(fileURL: url).awardNext()
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        #expect(Set(object.map { Array($0.keys) } ?? []) == [
            "models", "colours", "rooms", "stickers", "selectedModel", "selectedColour", "selectedRoom",
            "selectedPlace",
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
