//
//  CameraSceneTests.swift
//  DustBotTests
//

import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import DustBot

@MainActor
struct CameraSceneTests {

    private let plan = FloorPlan.standard
    private let tolerance = 1e-9

    private func isClose(_ a: ScenePoint, _ b: ScenePoint) -> Bool {
        abs(a.x - b.x) < 1e-9 && abs(a.y - b.y) < 1e-9 && abs(a.z - b.z) < 1e-9
    }

    // MARK: - Furniture

    @Test(arguments: Place.allCases)
    func everyFurnitureSolidLiesInsideItsFootprint(place: Place) {
        let plan = place.plan
        let solids = CameraScene.solids(for: plan)
        for piece in plan.furniture {
            // A plan may hold more than one piece of a kind; these are the
            // solids standing on this one.
            let parts = solids.filter {
                $0.kind == .furniture(piece.kind) && piece.footprint.contains($0.centre.onMap)
            }
            #expect(parts.count >= 1, "\(piece.kind) has no solids")
            for part in parts {
                for corner in part.floorCorners {
                    #expect(corner.x >= piece.footprint.minX - tolerance && corner.x <= piece.footprint.maxX + tolerance,
                            "\(piece.kind) pokes out of its footprint at x \(corner.x)")
                    #expect(corner.y >= piece.footprint.minY - tolerance && corner.y <= piece.footprint.maxY + tolerance,
                            "\(piece.kind) pokes out of its footprint at y \(corner.y)")
                }
                #expect(part.bottom >= -tolerance, "\(piece.kind) sinks into the floor")
            }
        }
        // And no furniture solid stands anywhere but on a piece of its kind.
        let furnitureSolids = solids.filter { if case .furniture = $0.kind { true } else { false } }
        let placed = plan.furniture.reduce(0) { count, piece in
            count + solids.filter { $0.kind == .furniture(piece.kind) && piece.footprint.contains($0.centre.onMap) }.count
        }
        #expect(placed == furnitureSolids.count)
    }

    @Test func tablesAreOpenUnderneath() {
        let solids = CameraScene.solids(for: plan)
        for kind in [FurnitureKind.coffeeTable, .kitchenTable] {
            let parts = solids.filter { $0.kind == .furniture(kind) }
            let top = parts.max { $0.top < $1.top }!
            let legs = parts.filter { $0 != top }
            #expect(legs.count == 4)
            // Nothing but the legs reaches down below the top.
            #expect(parts.filter { $0.bottom < top.bottom - tolerance }.count == 4)
        }
    }

    // MARK: - Walls and doorways

    @Test func theTwoDoorwaysAreFoundWhereThePlanLeavesGaps() {
        let doorways = CameraScene.doorways(in: plan)
        let spans = doorways.map { wall -> (Double, Double, Double) in
            (wall.start.x, min(wall.start.y, wall.end.y), max(wall.start.y, wall.end.y))
        }.sorted { $0.1 < $1.1 }

        #expect(spans.count == 2)
        #expect(spans.allSatisfy { abs($0.0 - 300) < tolerance })
        #expect(abs(spans[0].1 - 58) < tolerance && abs(spans[0].2 - 108) < tolerance)
        #expect(abs(spans[1].1 - 228) < tolerance && abs(spans[1].2 - 278) < tolerance)
    }

    @Test func noWallCoversADoorwayBelowTwoMetres() {
        let blocking = CameraScene.solids(for: plan).filter {
            ($0.kind == .wall || $0.kind == .skirting) && $0.bottom < CameraScene.doorwayHeight - tolerance
        }
        for doorway in CameraScene.doorways(in: plan) {
            for step in 1..<50 {
                let spot = doorway.start + (doorway.end - doorway.start) * (Double(step) / 50)
                #expect(!blocking.contains { $0.floorDistance(to: spot) == 0 },
                        "a wall blocks the doorway at \(spot.x), \(spot.y)")
            }
        }
    }

    @Test func theWallContinuesAboveEachDoorway() {
        let walls = CameraScene.solids(for: plan).filter { $0.kind == .wall }
        for doorway in CameraScene.doorways(in: plan) {
            let middle = (doorway.start + doorway.end) * 0.5
            let above = walls.filter { $0.floorDistance(to: middle) == 0 }
            #expect(above.count == 1)
            #expect(abs((above.first?.bottom ?? 0) - CameraScene.doorwayHeight) < tolerance)
            #expect(abs((above.first?.top ?? 0) - CameraScene.wallHeight) < tolerance)
        }
    }

    @Test func everyWallIsFullHeightAndHasSkirting() {
        let solids = CameraScene.solids(for: plan)
        let fullWalls = solids.filter { $0.kind == .wall && $0.bottom == 0 }
        let skirting = solids.filter { $0.kind == .skirting }
        #expect(fullWalls.count == plan.walls.count)
        #expect(skirting.count == plan.walls.count)
        #expect(fullWalls.allSatisfy { abs($0.top - 250) < tolerance })
    }

    // MARK: - Closed doors

    @Test func aClosedDoorwayHasADoorFillingItBelowTwoMetres() {
        let closed = plan.opening(only: [.livingRoom, .bedroom])
        let solids = CameraScene.solids(for: closed)
        let doors = solids.filter { $0.kind == .door || $0.kind == .doorFrame }
        let kitchenDoorway = try! #require(closed.closedDoorways.first { $0.room == .kitchen }).span

        #expect(solids.contains { $0.kind == .door })
        #expect(solids.contains { $0.kind == .doorFrame })
        for step in 0...50 {
            let spot = kitchenDoorway.start + (kitchenDoorway.end - kitchenDoorway.start) * (Double(step) / 50)
            for height in [0.5, 50, 100, 150, CameraScene.doorwayHeight - 0.5] {
                #expect(doors.contains { $0.floorDistance(to: spot) == 0 && $0.bottom <= height && $0.top >= height },
                        "nothing fills the closed doorway at \(spot.y), \(height) up")
            }
        }
        // Nothing of the door stands above the doorway or outside it.
        for door in doors {
            #expect(door.bottom >= -tolerance && door.top <= CameraScene.doorwayHeight + tolerance)
            #expect(door.floorCorners.allSatisfy { $0.y >= 58 - tolerance && $0.y <= 108 + tolerance })
        }
    }

    @Test func anOpenDoorwayHasNoDoor() {
        let closed = plan.opening(only: [.livingRoom, .bedroom])
        let doors = CameraScene.solids(for: closed).filter { $0.kind == .door || $0.kind == .doorFrame }
        let bedroomDoorway = try! #require(CameraScene.doorways(in: closed).first { $0.start.y > 200 })
        let middle = (bedroomDoorway.start + bedroomDoorway.end) * 0.5
        #expect(!doors.contains { $0.floorDistance(to: middle) == 0 })

        #expect(!CameraScene.solids(for: plan).contains { $0.kind == .door || $0.kind == .doorFrame })
    }

    @Test func closingARoomLeavesTheWallsAndDoorwaysAsTheyWere() {
        let closed = plan.opening(only: [.livingRoom])
        #expect(CameraScene.doorways(in: closed) == CameraScene.doorways(in: plan))
        let walls = { (p: FloorPlan) in CameraScene.solids(for: p).filter { $0.kind == .wall || $0.kind == .skirting } }
        #expect(walls(closed) == walls(plan))
    }

    // MARK: - The warehouse

    private var loadingBayOnly: FloorPlan { FloorPlan.warehouse.opening(only: [.loadingBay]) }

    @Test func everyNewFurnitureKindHasSolidsInTheWarehouse() {
        let solids = CameraScene.solids(for: FloorPlan.warehouse)
        for kind in [FurnitureKind.palletOfBoxes, .crateStack, .barrel, .shelfUnit, .forklift] {
            #expect(solids.filter { $0.kind == .furniture(kind) }.count >= 2, "\(kind) is too plain")
        }
    }

    @Test func aShutWarehouseDoorwayHasARollerDoorFillingItBelowTwoMetres() {
        let closed = loadingBayOnly
        let solids = CameraScene.solids(for: closed)
        let doors = solids.filter { $0.kind == .door || $0.kind == .doorFrame }
        for doorway in closed.closedDoorways.map(\.span) {
            let low = min(doorway.start.y, doorway.end.y), high = max(doorway.start.y, doorway.end.y)
            let here = doors.filter { door in door.floorCorners.allSatisfy { $0.y >= low - tolerance && $0.y <= high + tolerance } }
            for step in 0...50 {
                let spot = doorway.start + (doorway.end - doorway.start) * (Double(step) / 50)
                for height in [0.5, 50, 100, 150, CameraScene.doorwayHeight - 0.5] {
                    #expect(here.contains { $0.floorDistance(to: spot) == 0 && $0.bottom <= height && $0.top >= height },
                            "nothing fills the shut doorway at \(spot.y), \(height) up")
                }
            }
            // Slatted: more than one panel across it.
            #expect(here.filter { $0.kind == .door }.count > 3)
        }
        for door in doors {
            #expect(door.bottom >= -tolerance && door.top <= CameraScene.doorwayHeight + tolerance)
            #expect(door.floorCorners.allSatisfy { abs($0.x - 300) < CameraScene.wallThickness })
        }
        // A roller door, not the home's oak door.
        let oak = CameraScene.solids(for: plan.opening(only: [.livingRoom])).filter { $0.kind == .door }
        #expect(Set(doors.filter { $0.kind == .door }.map(\.colour)).isDisjoint(with: oak.map(\.colour)))
    }

    @Test func theYellowLineLiesFlatInsideTheOpenLoadingBay() {
        let closed = loadingBayOnly
        let bay = closed.rooms.first { $0.kind == .loadingBay }!.frame
        let line = CameraScene.solids(for: closed).filter { $0.kind == .floorLine }
        #expect(line.count == 4)
        for strip in line {
            #expect(strip.bottom >= 0 && strip.top < 1)
            #expect(strip.floorCorners.allSatisfy { bay.contains($0) })
        }
        #expect(!CameraScene.solids(for: plan).contains { $0.kind == .floorLine })
    }

    @Test func theWarehouseWallsAreNotTheHomesColour() {
        let homeWall = CameraScene.solids(for: plan).first { $0.kind == .wall }!.colour
        let warehouseWalls = CameraScene.solids(for: FloorPlan.warehouse).filter { $0.kind == .wall }
        #expect(!warehouseWalls.isEmpty)
        #expect(warehouseWalls.allSatisfy { $0.colour != homeWall })
    }

    @Test func everyShelfUnitIsUprightsAndTwoBoardsOfBoxesInsideItsFootprint() {
        let plan = FloorPlan.warehouse
        let shelves = plan.furniture.filter { $0.kind == .shelfUnit }.map(\.footprint)
        let solids = CameraScene.solids(for: plan).filter { $0.kind == .furniture(.shelfUnit) }
        #expect(shelves.count == 5)
        for shelf in shelves {
            let parts = solids.filter { shelf.contains($0.centre.onMap) }
            // Six uprights, two boards and four boxes on each.
            #expect(parts.count == 16)
            #expect(parts.filter { $0.bottom == 0 && $0.top == 150 }.count == 6)
            #expect(parts.filter { $0.colour == SceneColour(hex: CameraScene.shelfUprightHex) }.count == 6)
            let boards = parts.filter { $0.colour == SceneColour(hex: CameraScene.shelfBoardHex) }
            #expect(boards.count == 2)
            for board in boards {
                #expect(parts.filter { abs($0.bottom - board.top) < tolerance }.count == 4)
            }
            for part in parts {
                #expect(part.bottom >= 0 && part.top <= 150)
                #expect(part.floorCorners.allSatisfy {
                    $0.x >= shelf.minX - tolerance && $0.x <= shelf.maxX + tolerance
                        && $0.y >= shelf.minY - tolerance && $0.y <= shelf.maxY + tolerance
                })
            }
        }
        #expect(solids.count == 5 * 16)
    }

    @Test func theForkliftIsInsideItsFootprintWithATallMastAndForksOnTheFloor() throws {
        let plan = FloorPlan.warehouse
        let f = try #require(plan.furniture.first { $0.kind == .forklift }).footprint
        let solids = CameraScene.solids(for: plan).filter { $0.kind == .furniture(.forklift) }
        for solid in solids {
            #expect(solid.bottom >= 0 && solid.top <= CameraScene.forkliftHeight + tolerance)
            #expect(solid.floorCorners.allSatisfy {
                $0.x >= f.minX - tolerance && $0.x <= f.maxX + tolerance
                    && $0.y >= f.minY - tolerance && $0.y <= f.maxY + tolerance
            })
        }
        func parts(_ hex: UInt32) -> [SceneSolid] { solids.filter { $0.colour == SceneColour(hex: hex) } }
        let forks = parts(CameraScene.forkliftForkHex)
        #expect(forks.count == 2)
        #expect(forks.allSatisfy { $0.bottom == 0 && $0.top < 5 })
        let mast = parts(CameraScene.forkliftMastHex)
        #expect(mast.filter { $0.bottom == 0 && abs($0.top - 200) < tolerance }.count == 2)
        let wheels = parts(CameraScene.forkliftWheelHex)
        #expect(wheels.count == 4)
        #expect(wheels.allSatisfy { abs($0.bottom) < tolerance })
        #expect(parts(CameraScene.forkliftBodyHex).count == 1)
        #expect(parts(CameraScene.forkliftSeatHex).count == 2)
        // The mast stands in front of the body, the forks in front of it.
        let body = try #require(parts(CameraScene.forkliftBodyHex).first)
        #expect(mast.allSatisfy { $0.centre.x < body.centre.x })
        #expect(forks.allSatisfy { fork in mast.allSatisfy { fork.centre.x < $0.centre.x } })
    }

    /// Wherever the robot can be in the loading bay, nothing standing at the
    /// camera's height is close enough for the nearest drawn slice to cut
    /// into it.
    @Test func theCameraNeverReachesIntoAnythingInTheLoadingBay() {
        let closed = loadingBayOnly
        let world = HomeWorld(plan: closed)
        let reach = CameraScene.nearReach
        let height = CameraScene.cameraHeight
        let nearby = CameraScene.solids(for: closed).filter { $0.bottom < height + reach && $0.top > height - reach }
        var checked = 0
        var y = 0.0
        while y <= closed.size.y {
            var x = 0.0
            while x <= 300 {
                let spot = HomePoint(x: x, y: y)
                if !world.isBlocked(at: spot) {
                    checked += 1
                    for solid in nearby {
                        #expect(solid.floorDistance(to: spot) > reach, "the camera at \(x), \(y) reaches into \(solid.kind)")
                    }
                }
                x += 4
            }
            y += 4
        }
        #expect(checked > 1000)
    }

    // MARK: - The garage

    private var carBayOnly: FloorPlan { FloorPlan.garage.opening(only: [.carBay]) }

    @Test func theCarIsSolidToTheFloorInsideItsFootprintAndNoTallerThan110() throws {
        let plan = FloorPlan.garage
        let f = try #require(plan.furniture.first { $0.kind == .car }).footprint
        let solids = CameraScene.solids(for: plan).filter { $0.kind == .furniture(.car) }
        for solid in solids {
            #expect(solid.bottom >= -tolerance && solid.top <= 110 + tolerance)
            #expect(solid.floorCorners.allSatisfy {
                $0.x >= f.minX - tolerance && $0.x <= f.maxX + tolerance
                    && $0.y >= f.minY - tolerance && $0.y <= f.maxY + tolerance
            })
        }
        #expect(abs((solids.map(\.top).max() ?? 0) - 110) < tolerance)

        func parts(_ hex: UInt32) -> [SceneSolid] { solids.filter { $0.colour == SceneColour(hex: hex) } }
        let wheels = parts(CameraScene.carWheelHex)
        #expect(wheels.count == 4)
        #expect(wheels.allSatisfy { abs($0.bottom) < tolerance })
        // Nothing of the body leaves a way in underneath.
        let body = parts(CameraScene.carBodyHex)
        #expect(body.filter { $0.bottom < 50 }.allSatisfy { abs($0.bottom) < tolerance })
        for x in stride(from: f.minX + 6, through: f.maxX - 6, by: 7) {
            let spot = HomePoint(x: x, y: f.center.y)
            #expect(body.contains { $0.bottom < 1 && $0.floorDistance(to: spot) < tolerance })
        }
        // The windows stand on the body, under the roof.
        let windows = parts(CameraScene.carWindowHex)
        #expect(!windows.isEmpty)
        #expect(windows.allSatisfy { window in
            body.contains { abs($0.top - window.bottom) < tolerance } && body.contains { abs($0.bottom - window.top) < tolerance }
        })
    }

    @Test func eachTyreStackIsThreeTyresInsideItsFootprintAndNoTallerThan70() {
        let plan = FloorPlan.garage
        let stacks = plan.furniture.filter { $0.kind == .tyreStack }.map(\.footprint)
        let solids = CameraScene.solids(for: plan).filter { $0.kind == .furniture(.tyreStack) }
        #expect(stacks.count == 2)
        for f in stacks {
            let parts = solids.filter { f.contains($0.centre.onMap) }
            for part in parts {
                #expect(part.shape == .cylinder)
                #expect(part.bottom >= -tolerance && part.top <= 70 + tolerance)
                #expect(part.floorCorners.allSatisfy {
                    $0.x >= f.minX - tolerance && $0.x <= f.maxX + tolerance
                        && $0.y >= f.minY - tolerance && $0.y <= f.maxY + tolerance
                })
            }
            #expect(abs((parts.map(\.top).max() ?? 0) - 70) < tolerance)
            let tyres = parts.filter { $0.colour == SceneColour(hex: CameraScene.tyreHex) }.sorted { $0.bottom < $1.bottom }
            #expect(tyres.count == 3)
            #expect(tyres.first?.bottom == 0)
            #expect(tyres.allSatisfy { $0.size.x == 56 && $0.size.z == 56 })
            #expect(zip(tyres, tyres.dropFirst()).allSatisfy { $0.top < $1.bottom })
        }
    }

    /// The solids of the garage's one piece of `kind`, checked to lie inside
    /// its footprint and to reach exactly `height` up.
    private func solids(of kind: FurnitureKind, upTo height: Double) throws -> [SceneSolid] {
        let plan = FloorPlan.garage
        let f = try #require(plan.furniture.first { $0.kind == kind }).footprint
        let solids = CameraScene.solids(for: plan).filter { $0.kind == .furniture(kind) }
        for solid in solids {
            #expect(solid.bottom >= -tolerance && solid.top <= height + tolerance)
            #expect(solid.floorCorners.allSatisfy {
                $0.x >= f.minX - tolerance && $0.x <= f.maxX + tolerance
                    && $0.y >= f.minY - tolerance && $0.y <= f.maxY + tolerance
            })
        }
        #expect(abs((solids.map(\.top).max() ?? 0) - height) < tolerance)
        return solids
    }

    private func parts(_ hex: UInt32, of solids: [SceneSolid]) -> [SceneSolid] {
        solids.filter { $0.colour == SceneColour(hex: hex) }
    }

    @Test func theWorkbenchIsAThickTopOnLegsWithAViceUpTo90() throws {
        let solids = try solids(of: .workbench, upTo: 90)
        let top = try #require(parts(CameraScene.workbenchTopHex, of: solids).first)
        #expect(top.size.x == 300 && top.size.z == 50 && top.size.y >= 8)
        let legs = parts(CameraScene.workshopSteelHex, of: solids)
        #expect(legs.count == 6)
        #expect(legs.allSatisfy { $0.bottom == 0 && abs($0.top - top.bottom) < tolerance })
        let vice = parts(CameraScene.viceHex, of: solids)
        #expect(vice.count == 3)
        #expect(vice.allSatisfy { abs($0.bottom - top.top) < tolerance })
    }

    @Test func theStoolIsARoundSeatOnFourLegsUpTo60() throws {
        let solids = try solids(of: .stool, upTo: 60)
        let seat = try #require(parts(CameraScene.stoolSeatHex, of: solids).first)
        #expect(seat.shape == .cylinder && seat.size.x == 36 && seat.size.z == 36)
        let legs = parts(CameraScene.workshopSteelHex, of: solids)
        #expect(legs.count == 4 && legs.allSatisfy { $0.bottom == 0 })
        // The legs are under the seat, not out at the corners around it.
        #expect(legs.flatMap(\.floorCorners).allSatisfy { $0.distance(to: seat.centre.onMap) < 18 })
    }

    @Test func theToolChestIsACabinetOfDrawersOnWheelsUpTo110() throws {
        let solids = try solids(of: .toolChest, upTo: 110)
        let wheels = parts(CameraScene.toolChestWheelHex, of: solids)
        #expect(wheels.count == 4 && wheels.allSatisfy { abs($0.bottom) < tolerance })
        let cabinet = try #require(parts(CameraScene.toolChestHex, of: solids).first)
        #expect(wheels.allSatisfy { abs($0.top - cabinet.bottom) < tolerance })
        let handles = parts(CameraScene.toolChestHandleHex, of: solids).sorted { $0.bottom < $1.bottom }
        let drawers = parts(CameraScene.toolChestDrawerHex, of: solids).filter { $0.top < cabinet.top }
            .sorted { $0.bottom < $1.bottom }
        #expect(handles.count == 5 && drawers.count == 5)
        for (drawer, handle) in zip(drawers, handles) {
            #expect(handle.bottom > drawer.bottom && handle.top < drawer.top)
            #expect(handle.centre.x < drawer.centre.x)
        }
        #expect(zip(drawers, drawers.dropFirst()).allSatisfy { $0.top < $1.bottom })
        #expect(drawers.allSatisfy { $0.bottom > cabinet.bottom })
    }

    @Test func theSawTablesBladeStandsHalfOutOfItsTopUpTo85() throws {
        let solids = try solids(of: .sawTable, upTo: 85)
        let blade = try #require(parts(CameraScene.sawBladeHex, of: solids).first)
        // Round from the side, and thin.
        #expect(abs(blade.size.y - blade.size.z) < tolerance && blade.size.x < 5)
        #expect(abs(blade.top - 85) < tolerance)
        let top = try #require(parts(CameraScene.sawTableHex, of: solids).first)
        #expect(top.size.x == 120 && top.size.z == 70)
        #expect(abs(blade.centre.y - top.top) < tolerance)
        // Nothing else stands above the top but the hair of the slot.
        #expect(solids.filter { $0 != blade }.allSatisfy { $0.top < top.top + 1 })
        // The half below it is hidden in the housing.
        let housing = try #require(parts(CameraScene.sawHousingHex, of: solids).first)
        #expect(blade.floorCorners.allSatisfy { housing.floorDistance(to: $0) == 0 })
        #expect(housing.bottom < blade.bottom && abs(housing.top - top.bottom) < tolerance)
        #expect(parts(CameraScene.workshopSteelHex, of: solids).count == 4)
    }

    @Test func theBikesAreABlueOneAndASmallerYellowOneUpTo100() throws {
        let solids = try solids(of: .bikes, upTo: 100)
        let wheels = parts(CameraScene.bikeWheelHex, of: solids)
        #expect(wheels.count == 4)
        for wheel in wheels {
            // Round from the side, thin, and standing on the floor.
            #expect(abs(wheel.size.x - wheel.size.y) < tolerance && wheel.size.z < 6)
            #expect(abs(wheel.bottom) < tolerance)
        }
        let frames = [CameraScene.largerBikeHex, CameraScene.smallerBikeHex].map { parts($0, of: solids) }
        #expect(frames.allSatisfy { $0.count == 5 })
        let bars = parts(CameraScene.handlebarsHex, of: solids).sorted { $0.top > $1.top }
        #expect(bars.count == 2)
        for (frame, bar) in zip(frames, bars) {
            // The fork carries the handlebars, right across the bike.
            #expect(abs((frame.map(\.top).max() ?? 0) - bar.bottom) < tolerance)
            #expect(bar.size.z > 4 * bar.size.x)
        }
        #expect(bars[1].top < bars[0].top - 15)
        // The smaller one stands further from the wall.
        #expect(bars[1].centre.z > bars[0].centre.z)
    }

    @Test func theMowerIsABodyOnFourWheelsWithAHandleClimbingBackUpTo95() throws {
        let solids = try solids(of: .mower, upTo: 95)
        let wheels = parts(CameraScene.mowerWheelHex, of: solids)
        #expect(wheels.count == 4 && wheels.allSatisfy { abs($0.bottom) < tolerance })
        let body = try #require(parts(CameraScene.mowerBodyHex, of: solids).first)
        #expect(wheels.allSatisfy { $0.top > body.bottom && $0.top < body.top })
        // Up each side the handle goes back and up without a gap, from inside
        // the body to the grip.
        let handle = parts(CameraScene.mowerHandleHex, of: solids)
        let grip = try #require(handle.max { $0.size.x < $1.size.x })
        for side in [handle.filter { $0.centre.x < body.centre.x - 1 }, handle.filter { $0.centre.x > body.centre.x + 1 }] {
            #expect(side.count == MowerShape.handleSteps)
            #expect((side.first?.bottom ?? 0) < body.top)
            #expect(zip(side, side.dropFirst()).allSatisfy {
                $1.centre.z > $0.centre.z && $1.top > $0.top && $1.bottom < $0.top
            })
            #expect(abs((side.last?.top ?? 0) - 95) < tolerance)
        }
        #expect(abs(grip.top - 95) < tolerance && grip.centre.z > body.centre.z)
    }

    @Test func thePaintTinsAreThreeSteelTinsWithTheirOwnLidsUpTo60() throws {
        let solids = try solids(of: .paintTins, upTo: 60)
        #expect(solids.allSatisfy { $0.shape == .cylinder })
        let tins = parts(CameraScene.paintTinHex, of: solids)
        #expect(tins.count == 3)
        #expect(tins.filter { $0.bottom == 0 }.count == 2)
        #expect(Set(CameraScene.paintLidHexes).count == 3)
        for hex in CameraScene.paintLidHexes {
            let lid = try #require(parts(hex, of: solids).first)
            #expect(tins.contains { $0.centre.onMap == lid.centre.onMap && abs($0.top - lid.bottom) < tolerance })
        }
        // The third stands on the lids of the other two.
        #expect(tins.contains { abs($0.bottom - 30) < tolerance })
    }

    /// Wherever the robot can be in the workshop or the storage, nothing
    /// standing at the camera's height is close enough for the nearest drawn
    /// slice to cut into it.
    @Test func theCameraNeverReachesIntoAnythingInTheWorkshopOrTheStorage() {
        let plan = FloorPlan.garage
        let world = HomeWorld(plan: plan)
        let reach = CameraScene.nearReach
        let height = CameraScene.cameraHeight
        let nearby = CameraScene.solids(for: plan).filter { $0.bottom < height + reach && $0.top > height - reach }
        for kind in [FurnitureKind.workbench, .stool, .toolChest, .sawTable, .shelfUnit, .bikes, .mower, .paintTins] {
            #expect(nearby.contains { $0.kind == .furniture(kind) })
        }
        var checked = 0
        for y in stride(from: 0.0, through: plan.size.y, by: 4) {
            for x in stride(from: 300.0, through: plan.size.x, by: 4) {
                let spot = HomePoint(x: x, y: y)
                guard !world.isBlocked(at: spot) else { continue }
                checked += 1
                let near = nearby.first { $0.floorDistance(to: spot) <= reach }
                #expect(near == nil, "the camera at \(x), \(y) reaches too near")
            }
        }
        #expect(checked > 2000)
    }

    @Test func theGarageHasTheHomesSkirtingAndDoorsAndNoPaintedLine() throws {
        let garage = CameraScene.solids(for: carBayOnly)
        let home = CameraScene.solids(for: plan.opening(only: [.livingRoom]))
        func colours(_ kind: SceneSolid.Kind, in solids: [SceneSolid]) -> Set<SceneColour> {
            Set(solids.filter { $0.kind == kind }.map(\.colour))
        }
        #expect(!garage.contains { $0.kind == .floorLine || $0.kind == .rug })
        for kind in [SceneSolid.Kind.skirting, .door, .doorFrame] {
            #expect(!colours(kind, in: garage).isEmpty)
            #expect(colours(kind, in: garage) == colours(kind, in: home))
        }
        #expect(garage.filter { $0.kind == .door }.count == 2)
        let warehouse = CameraScene.solids(for: loadingBayOnly)
        #expect(colours(.wall, in: garage).isDisjoint(with: colours(.wall, in: home).union(colours(.wall, in: warehouse))))
        // One smooth mid grey, neither pale nor dark.
        let floor = try #require(garage.first { $0.kind == .floor(.carBay) }).colour
        #expect((0.5...0.75).contains(floor.red) && abs(floor.red - floor.blue) < 0.05)
    }

    /// Wherever the robot can be in the car bay, nothing standing at the
    /// camera's height is close enough for the nearest drawn slice to cut
    /// into it.
    @Test func theCameraNeverReachesIntoAnythingInTheCarBay() {
        let closed = carBayOnly
        let world = HomeWorld(plan: closed)
        let reach = CameraScene.nearReach
        let height = CameraScene.cameraHeight
        let nearby = CameraScene.solids(for: closed).filter { $0.bottom < height + reach && $0.top > height - reach }
        #expect(nearby.contains { $0.kind == .furniture(.car) } && nearby.contains { $0.kind == .furniture(.tyreStack) })
        var checked = 0
        for y in stride(from: 0.0, through: closed.size.y, by: 4) {
            for x in stride(from: 0.0, through: 300, by: 4) {
                let spot = HomePoint(x: x, y: y)
                guard !world.isBlocked(at: spot) else { continue }
                checked += 1
                let near = nearby.first { $0.floorDistance(to: spot) <= reach }
                #expect(near == nil, "the camera at \(x), \(y) reaches too near")
            }
        }
        #expect(checked > 1000)
    }

    // MARK: - The camera

    @Test func headingZeroLooksAlongMapX() {
        let pose = CameraScene.cameraPose(robot: HomePoint(x: 100, y: 200), heading: 0)
        #expect(isClose(pose.forward, ScenePoint(x: 1, y: 0, z: 0)))
    }

    @Test func headingQuarterTurnLooksAlongMapY() {
        let pose = CameraScene.cameraPose(robot: HomePoint(x: 100, y: 200), heading: .pi / 2)
        #expect(isClose(pose.forward, ScenePoint(x: 0, y: 0, z: 1)))
    }

    @Test(arguments: [0.0, 0.4, .pi / 2, 2.2, .pi, -1.1, 5.0])
    func theRightVectorIsForwardTurnedClockwiseOnTheMap(heading: Double) {
        let pose = CameraScene.cameraPose(robot: HomePoint(x: 50, y: 60), heading: heading)
        // On a map with y pointing down, turning clockwise takes (x, y) to (-y, x).
        let forward = pose.forward.onMap
        let expected = HomePoint(x: -forward.y, y: forward.x)
        #expect(abs(pose.right.onMap.x - expected.x) < tolerance)
        #expect(abs(pose.right.onMap.y - expected.y) < tolerance)
        #expect(abs(pose.right.y) < tolerance)
        // And it is the camera's own right in the 3D scene, so the picture is
        // never mirrored: forward × up = right.
        #expect(isClose(pose.forward.cross(.up), pose.right))
    }

    @Test func facingEastTheRobotsRightIsDownTheMap() {
        let pose = CameraScene.cameraPose(robot: HomePoint(x: 50, y: 60), heading: 0)
        #expect(isClose(pose.right, ScenePoint(x: 0, y: 0, z: 1)))
    }

    @Test func theCameraSitsAtTheRobotAtTheSetHeight() {
        let robot = HomePoint(x: 123, y: 87)
        let pose = CameraScene.cameraPose(robot: robot, heading: 1.3)
        #expect(isClose(pose.position, ScenePoint(x: 123, y: CameraScene.cameraHeight, z: 87)))
        #expect(CameraScene.cameraHeight >= 10 && CameraScene.cameraHeight <= 20)
    }

    @Test func theViewIsWideAndClipsCloseEnough() {
        #expect(CameraScene.horizontalFieldOfView >= 75 && CameraScene.horizontalFieldOfView <= 80)
        #expect(CameraScene.nearDistance <= 5)
        // A landscape phone screen keeps the full width of view.
        let aspect = 844.0 / 390
        let vertical = CameraScene.verticalFieldOfView(aspect: aspect) * .pi / 180
        let horizontal = 2 * atan(tan(vertical / 2) * aspect) * 180 / .pi
        #expect(abs(horizontal - CameraScene.horizontalFieldOfView) < 1e-6)
    }

    /// Wherever the robot can be, nothing standing at the camera's height is
    /// close enough for the nearest drawn slice to cut into it.
    @Test func theCameraNeverReachesIntoAWallOrFurniture() {
        let world = HomeWorld()
        let reach = CameraScene.nearReach
        let height = CameraScene.cameraHeight
        let nearby = CameraScene.solids(for: plan).filter { $0.bottom < height + reach && $0.top > height - reach }
        #expect(nearby.contains { $0.kind == .wall })
        #expect(nearby.contains { $0.kind == .furniture(.sofa) })

        var checked = 0
        var y = 0.0
        while y <= plan.size.y {
            var x = 0.0
            while x <= plan.size.x {
                let spot = HomePoint(x: x, y: y)
                if !world.isBlocked(at: spot) {
                    checked += 1
                    for solid in nearby {
                        #expect(solid.floorDistance(to: spot) > reach, "the camera at \(x), \(y) reaches into \(solid.kind)")
                    }
                }
                x += 4
            }
            y += 4
        }
        #expect(checked > 1000)
    }

    // MARK: - Floors, dock and mess

    @Test func eachRoomHasAFloorAndTheLivingRoomHasTheRug() {
        let solids = CameraScene.solids(for: plan)
        for room in plan.rooms {
            let floors = solids.filter { $0.kind == .floor(room.kind) }
            #expect(floors.count == 1)
            #expect(abs((floors.first?.top ?? 1) - 0) < tolerance)
        }
        let rug = solids.filter { $0.kind == .rug }
        #expect(rug.count == 1)
        #expect(rug.allSatisfy { $0.bottom >= 0 && $0.top < 2 })
    }

    @Test func theDockSitsAtTheDockPosition() {
        let dock = CameraScene.solids(for: plan).filter { $0.kind == .dock }
        // The parked robot stands over the middle of the charging pad, which
        // stays far below the view from its eye.
        let pad = dock.filter { $0.top <= 1.4 }
        #expect(pad.contains { $0.floorDistance(to: plan.dockPosition) == 0 })
        #expect(pad.allSatisfy { $0.top < CameraScene.cameraHeight - CameraScene.nearReach })
        // The tower stands behind the robot's centre.
        let tower = dock.filter { $0.top > 1.4 }
        #expect(!tower.isEmpty)
        let out = HomePoint(angle: plan.dockHeading)
        #expect(tower.flatMap(\.floorCorners).allSatisfy { ($0 - plan.dockPosition).dot(out) < -9 })
    }

    @Test func thereIsOneCrumbClusterPerMess() {
        let world = HomeWorld()
        let clusters = CameraScene.crumbClusters(for: world.messes)
        #expect(clusters.count == world.messes.count)
        #expect(clusters.map(\.messID) == world.messes.map(\.id))
        for (cluster, mess) in zip(clusters, world.messes) {
            #expect(!cluster.crumbs.isEmpty)
            for crumb in cluster.crumbs {
                #expect(crumb.kind == .crumb)
                #expect(crumb.centre.onMap.distance(to: mess.position) < HomeWorld.robotRadius)
                #expect(crumb.bottom >= -tolerance && crumb.top < 5)
            }
        }
    }

    @Test func aCleanedMessHasNoCluster() {
        let world = HomeWorld()
        let remaining = Array(world.messes.dropFirst(3))
        let clusters = CameraScene.crumbClusters(for: remaining)
        #expect(clusters.map(\.messID) == remaining.map(\.id))
    }

    // MARK: - The spill and its prints

    @Test func theSpillIsAFlatPuddleInsideItsRadius() throws {
        let plan = FloorPlan.warehouse
        let clusters = CameraScene.crumbClusters(for: HomeWorld(plan: plan).messes)
        try #require(plan.spills.count == 2)
        #expect(clusters.dropLast(2).allSatisfy { $0.crumbs.allSatisfy { $0.kind == .crumb } })
        for (spill, cluster) in zip(plan.spills, clusters.suffix(2)) {
            let puddle = cluster.crumbs
            #expect(puddle.allSatisfy { $0.kind == .spill && $0.shape == .cylinder })
            for solid in puddle {
                #expect(solid.bottom >= -tolerance && solid.top <= 1)
                #expect(solid.size.x == solid.size.z)
                #expect(solid.centre.onMap.distance(to: spill.centre) + solid.size.x / 2 <= spill.radius + tolerance)
            }
            // The puddle itself fills the spill.
            #expect(puddle.contains { $0.centre.onMap == spill.centre && $0.size.x == 2 * spill.radius
                && $0.colour == SceneColour(hex: CameraScene.spillHex) })
        }
    }

    @Test(arguments: [0, 0.7, Double.pi / 2, -2.4])
    func aPrintIsTwoFlatBarsTurnedToItsHeading(heading: Double) throws {
        let spot = HomePoint(x: 180, y: 345)
        let mess = Mess(id: 12, position: spot, kind: .wheelPrint(heading: heading))
        let bars = try #require(CameraScene.crumbClusters(for: [mess]).first).crumbs
        try #require(bars.count == 2)
        for bar in bars {
            #expect(bar.kind == .wheelPrint)
            #expect(bar.colour == SceneColour(hex: CameraScene.spillHex))
            #expect(bar.yaw == heading)
            #expect(bar.size.x > bar.size.z)
            #expect(bar.bottom >= -tolerance && bar.top <= 1)
        }
        // Side by side across the heading, a wheel's width between them.
        let between = bars[1].centre.onMap - bars[0].centre.onMap
        #expect(abs(between.dot(HomePoint(angle: heading))) < tolerance)
        #expect(abs(between.length - bars[0].size.z - WheelPrint.wheelWidth) < tolerance)
        #expect(((bars[0].centre.onMap + bars[1].centre.onMap) * 0.5).distance(to: spot) < tolerance)
    }

    @Test func aCleanedSpillShrinksWhereItLies() {
        let centre = HomePoint(x: 110, y: 320)
        let mess = Mess(id: 9, position: centre, kind: .spill(radius: 34))
        let placement = CameraScene.clusterPlacement(for: PickUpFlight(mess: mess, position: centre, scale: 0.4))
        #expect(placement.scale == 0.4)
        #expect(placement.place(ScenePoint(centre, height: 0)).onMap.distance(to: centre) < tolerance)
    }

    // MARK: - The wet floor

    @Test func eachWetPatchIsOneFlatShineThatFadesAsItDries() {
        let world = HomeWorld(mops: true)
        world.driveOff()
        for _ in 0..<120 { world.tick(dt: 1.0 / 60) }
        #expect(!world.wetPatches.isEmpty)
        let shines = CameraScene.wetShines(for: world.wetPatches, in: plan)
        #expect(shines.count == world.wetPatches.count)
        for (patch, shine) in zip(world.wetPatches, shines) {
            #expect(shine.kind == .wetShine)
            #expect(shine.centre.onMap == patch.position)
            #expect(shine.yaw == patch.heading)
            #expect(shine.size.x == HomeWorld.wetPatchLength && shine.size.z == HomeWorld.wetPatchWidth)
            #expect(shine.colour == SceneColour(hex: CameraScene.wetShineHex))
            #expect(abs(shine.opacity - 0.35 * patch.wetness) < tolerance)
        }
        // The oldest, laid first, is the faintest.
        #expect(zip(shines, shines.dropFirst()).allSatisfy { $0.opacity < $1.opacity })
    }

    @Test func aDryingShineStepsDownThroughAFewEvenLevels() {
        #expect(CameraScene.wetShineLevels == 24)
        let step = CameraScene.wetShineStrength / 23
        let frames = Int(HomeWorld.wetPatchLifetime * 60)
        var levels: [Int] = []
        for frame in 0...frames {
            let exact = CameraScene.wetShineStrength * (1 - Double(frame) / Double(frames))
            let level = CameraScene.wetShineLevel(for: exact)
            let shown = CameraScene.wetShineOpacity(atLevel: level)
            #expect(abs(shown - exact) <= step + tolerance)
            if let last = levels.last {
                #expect(level <= last)
                #expect(shown <= CameraScene.wetShineOpacity(atLevel: last))
            }
            levels.append(level)
        }
        #expect(Set(levels).count <= 24)
        // From as wet as it gets all the way to nothing.
        #expect(CameraScene.wetShineOpacity(atLevel: levels[0]) == CameraScene.wetShineStrength)
        #expect(CameraScene.wetShineOpacity(atLevel: levels[frames]) == 0)
    }

    @Test func aRobotWithNoMopLeavesNoShine() {
        let world = HomeWorld()
        world.driveOff()
        for _ in 0..<120 { world.tick(dt: 1.0 / 60) }
        #expect(CameraScene.wetShines(for: world.wetPatches, in: plan).isEmpty)
        #expect(!CameraScene.solids(for: plan).contains { $0.kind == .wetShine })
    }

    @Test func theShineLiesOverTheFloorAndUnderCrumbsSpillsAndPrints() throws {
        let warehouse = FloorPlan.warehouse
        let line = try #require(CameraScene.solids(for: warehouse).first { $0.kind == .floorLine })
        let spot = HomePoint(x: 110, y: 320)
        let messes = [Mess(id: 0, position: spot), Mess(id: 1, position: spot, kind: .spill(radius: 34)),
                      Mess(id: 2, position: spot, kind: .wheelPrint(heading: 0))]
        let lowest = try #require(CameraScene.crumbClusters(for: messes).flatMap(\.crumbs).map(\.top).min())
        let patches = [WetPatch(id: 0, position: spot, heading: 0),
                       WetPatch(id: 1, position: spot + HomePoint(x: 12, y: 0), heading: 0)]
        let shines = CameraScene.wetShines(for: patches, in: warehouse)
        for shine in shines {
            #expect(shine.bottom > line.top && shine.top < lowest)
        }
        // Where neighbours overlap, one is on top.
        #expect(shines[0].top != shines[1].top)
    }

    @Test func theShineShowsOnTopOfTheRugAndUnderItsCrumbs() throws {
        let rug = try #require(CameraScene.solids(for: plan).first { $0.kind == .rug })
        let crumbs = CameraScene.crumbClusters(for: [Mess(id: 0, position: rug.centre.onMap)]).flatMap(\.crumbs)
        let lowest = try #require(crumbs.map(\.top).min())
        // In its middle, and lying half over its edge.
        for spot in [rug.centre.onMap, rug.centre.onMap + HomePoint(x: rug.size.x / 2, y: 0)] {
            for id in 0...1 {
                let shine = try #require(CameraScene.wetShines(
                    for: [WetPatch(id: id, position: spot, heading: 0.4)], in: plan).first)
                #expect(shine.bottom > rug.top && shine.top < lowest)
            }
        }
    }

    // MARK: - Swinging after the heading

    @Test func aSmallSwingReachesTheHeading() {
        let shown = CameraScene.swung(from: 0.5, toward: 0.55, elapsed: 1.0 / 60)
        #expect(shown == 0.55)
    }

    @Test func aLargeSwingIsLimitedToTheSwingRate() {
        let elapsed = 1.0 / 60
        let up = CameraScene.swung(from: 0, toward: 2, elapsed: elapsed)
        #expect(abs(up - CameraScene.swingRate * elapsed) < tolerance)
        let down = CameraScene.swung(from: 0, toward: -2, elapsed: elapsed)
        #expect(abs(down + CameraScene.swingRate * elapsed) < tolerance)
        // About 300° a second.
        #expect(abs(CameraScene.swingRate * 180 / .pi - 300) < tolerance)
    }

    @Test func aSwingCrossesTheBackTheShortWay() {
        let elapsed = 1.0 / 60
        // Just short of π to just past −π is a small turn up through π.
        let shown = CameraScene.swung(from: 3.0, toward: -3.0, elapsed: elapsed)
        #expect(abs(shown - (3.0 + CameraScene.swingRate * elapsed)) < tolerance)
        let back = CameraScene.swung(from: -3.0, toward: 3.0, elapsed: elapsed)
        #expect(abs(back - (-3.0 - CameraScene.swingRate * elapsed)) < tolerance)
    }

    @Test func aSwingNeverOvershootsAndArrivesInTime() {
        var shown = 0.0
        let target = 2.0
        let frame = 1.0 / 60
        var frames = 0
        while shown != target && frames < 1000 {
            let next = CameraScene.swung(from: shown, toward: target, elapsed: frame)
            #expect(abs(next - shown) <= CameraScene.swingRate * frame + tolerance)
            #expect(next <= target)
            shown = next
            frames += 1
        }
        #expect(shown == target)
        #expect(Double(frames) * frame < target / CameraScene.swingRate + 2 * frame)
    }

    @Test func noTimeMeansNoSwing() {
        #expect(CameraScene.swung(from: 1, toward: 2, elapsed: 0) == 1)
        #expect(CameraScene.swung(from: 1, toward: 2, elapsed: -1) == 1)
    }

    // MARK: - Crumbs sliding into the robot

    @Test func aCrumbJustCaughtStaysWhereItLay() {
        let mess = Mess(id: 4, position: HomePoint(x: 200, y: 250))
        let placement = CameraScene.clusterPlacement(for: PickUpFlight(mess: mess, position: mess.position, scale: 1))
        for crumb in CameraScene.crumbClusters(for: [mess])[0].crumbs {
            let placed = placement.place(crumb.centre)
            #expect(abs(placed.x - crumb.centre.x) < 1e-9)
            #expect(abs(placed.y - crumb.centre.y) < 1e-9)
            #expect(abs(placed.z - crumb.centre.z) < 1e-9)
        }
    }

    @Test func aCrumbInFlightIsCarriedToItsPickUpAndShrunk() {
        let mess = Mess(id: 4, position: HomePoint(x: 200, y: 250))
        let flight = PickUpFlight(mess: mess, position: HomePoint(x: 180, y: 252), scale: 0.5)
        let placement = CameraScene.clusterPlacement(for: flight)

        // The mess's own spot goes to where the pick-up is now.
        let spot = placement.place(ScenePoint(mess.position, height: 0))
        #expect(spot.onMap.distance(to: flight.position) < 1e-9)
        #expect(abs(spot.y) < 1e-9)
        #expect(placement.scale == 0.5)

        // Each crumb keeps its place in the cluster at half the size, and
        // stays on the floor.
        for crumb in CameraScene.crumbClusters(for: [mess])[0].crumbs {
            let placed = placement.place(crumb.centre)
            let before = crumb.centre.onMap - mess.position
            let after = placed.onMap - flight.position
            #expect((after - before * 0.5).length < 1e-9)
            #expect(abs(placed.y - crumb.centre.y * 0.5) < 1e-9)
        }
    }

    @Test func aCrumbArrivingShrinksToNothingAtThePickUp() {
        let mess = Mess(id: 1, position: HomePoint(x: 200, y: 250))
        let flight = PickUpFlight(mess: mess, position: HomePoint(x: 166, y: 250), scale: 0)
        let placement = CameraScene.clusterPlacement(for: flight)
        for crumb in CameraScene.crumbClusters(for: [mess])[0].crumbs {
            #expect(placement.place(crumb.centre).onMap.distance(to: flight.position) < 1e-9)
        }
    }
}

@MainActor
struct WaitingParcelSceneTests {

    private func world(withMessAt messes: [HomePoint]) -> HomeWorld {
        let standard = FloorPlan.standard
        return HomeWorld(plan: FloorPlan(
            size: standard.size, rooms: standard.rooms, walls: standard.walls, doorways: standard.doorways,
            openRooms: standard.openRooms, furniture: standard.furniture,
            dockPosition: standard.dockPosition, dockHeading: standard.dockHeading,
            parcelPosition: standard.parcelPosition, messPositions: messes
        ))
    }

    @Test func theSceneHasNoParcelWhileMessRemains() {
        let world = HomeWorld()
        #expect(CameraScene.parcel(at: world.parcelSpot).isEmpty)
        #expect(!CameraScene.solids(for: world.plan).contains { $0.kind == .parcel || $0.kind == .parcelGlow })
    }

    @Test func theSceneHasAParcelBesideTheDockOnceTheHomeIsAllClean() {
        let world = world(withMessAt: [HomePoint(x: 150, y: 250)])
        world.place(at: HomePoint(x: 150, y: 250), heading: 0)
        world.tick(dt: 1.0 / 60)
        #expect(world.isAllClean)

        let solids = CameraScene.parcel(at: world.parcelSpot)
        #expect(solids.contains { $0.kind == .parcel })
        #expect(solids.filter { $0.kind == .parcelGlow }.count == 1)
        let spot = world.plan.parcelPosition
        for solid in solids {
            #expect(solid.bottom >= 0)
            #expect(solid.centre.onMap.distance(to: spot) <= CameraScene.parcelGlowDiameter / 2)
        }
        let box = solids.filter { $0.kind == .parcel }.max { $0.size.x * $0.size.z < $1.size.x * $1.size.z }!
        #expect(abs(box.size.x - 30) <= 2)
        #expect(abs(box.size.z - 30) <= 2)
    }

    @Test(arguments: Place.allCases)
    func theDrawnParcelIsAsWideAsTheSolidOne(place: Place) throws {
        let solid = place.plan.parcelFootprint
        // The box itself: the part that stands on the floor.
        let box = try #require(CameraScene.parcel(at: place.plan.parcelPosition)
            .first { $0.kind == .parcel && $0.bottom < 1e-9 })
        #expect(abs(box.size.x - solid.width) < 1e-9)
        #expect(abs(box.size.z - solid.height) < 1e-9)
        #expect(box.centre.onMap.distance(to: solid.center) < 1e-9)
    }

    @Test func theParcelInTheRoomUsesHomeAgainsColours() {
        let solids = CameraScene.parcel(at: FloorPlan.standard.parcelPosition)
        let colours = Set(solids.filter { $0.kind == .parcel }.map(\.colour))
        #expect(colours.contains(SceneColour(hex: ParcelColours.cardboardTop)))
        #expect(colours.contains(SceneColour(hex: ParcelColours.tape)))
        #expect(solids.first { $0.kind == .parcelGlow }?.colour == SceneColour(hex: Palette.accentTealHex))
    }

    // MARK: - The dock's glow

    @Test(arguments: Place.allCases)
    func theDockGlowLiesOnTheFloorCentredOnTheDockAndWiderThanIt(place: Place) {
        let plan = place.plan
        let glow = CameraScene.dockGlow(for: plan)
        let dock = CameraScene.solids(for: plan).filter { $0.kind == .dock }
        #expect(!dock.isEmpty)
        let body = dock.max { $0.size.x * $0.size.z < $1.size.x * $1.size.z }!

        #expect(glow.kind == .dockGlow)
        #expect(glow.centre.onMap.distance(to: body.centre.onMap) < 1e-9)
        #expect(glow.bottom >= 0)
        #expect(glow.top < 1)
        #expect(glow.size.x > max(body.size.x, body.size.z))
        #expect(glow.size.z > max(body.size.x, body.size.z))
        #expect(glow.colour == SceneColour(hex: Palette.accentTealHex))
        #expect(!CameraScene.solids(for: plan).contains { $0.kind == .dockGlow })
    }

    @Test func theDockGlowSwellsAndFadesOncePerPulse() {
        let start = CameraScene.dockGlowStrength(at: 0)
        let middle = CameraScene.dockGlowStrength(at: 0.5)
        let end = CameraScene.dockGlowStrength(at: 1)
        #expect(start > 0)
        #expect(middle > start)
        #expect(abs(start - end) < 1e-9)
        #expect(abs(middle - CameraScene.dockGlowStillStrength) < 1e-9)
        #expect(CameraScene.dockGlowStrength(at: 0.25) < middle)
        #expect(CameraScene.dockGlowStrength(at: 0.75) < middle)
    }

    // MARK: - The trail home

    @Test func aTrailDotIsAFlatTealDiscLyingOnTheFloor() {
        let spot = HomePoint(x: 120, y: 200)
        let dot = CameraScene.trailDot(at: spot)
        #expect(dot.kind == .trailDot)
        #expect(dot.shape == .cylinder)
        #expect(dot.size.x == 6)
        #expect(dot.size.z == 6)
        #expect(dot.centre.onMap == spot)
        #expect(dot.bottom >= 0)
        #expect(dot.top <= 1)
        // Above the dock's glow, so the two never fight where they meet.
        #expect(dot.bottom >= CameraScene.dockGlow(for: .standard).top)
        #expect(dot.colour == SceneColour(hex: Palette.accentTealHex))
        #expect(CameraScene.trailDotStrength == 0.35)
    }

    @Test func aTrailDotShowsOnTopOfTheRugAndOfAWetPatchOnIt() throws {
        let plan = FloorPlan.standard
        let rug = try #require(CameraScene.solids(for: plan).first { $0.kind == .rug })
        let spot = rug.centre.onMap
        let dot = CameraScene.trailDot(at: spot)
        #expect(dot.bottom > rug.top)
        #expect(dot.bottom >= 0.8)
        // Neighbouring wet patches lie at two heights, and the dot clears both.
        let patches = (0...1).map { WetPatch(id: $0, position: spot, heading: 0.4) }
        for shine in CameraScene.wetShines(for: patches, in: plan) {
            #expect(shine.bottom > rug.top)
            #expect(dot.bottom > shine.top)
        }
    }
}

/// The robot's own body, seen from behind while auto clean drives.
@MainActor
struct RobotBodyTests {

    private let spot = HomePoint(x: 210, y: 140)

    /// How far the farthest point of `solid` is from `point` across the floor.
    private func reach(of solid: SceneSolid, from point: HomePoint) -> Double {
        switch solid.shape {
        case .box, .wheel: solid.floorCorners.map { $0.distance(to: point) }.max() ?? 0
        case .cylinder, .sphere: solid.centre.onMap.distance(to: point) + max(solid.size.x, solid.size.z) / 2
        }
    }

    @Test(arguments: BodyShape.allCases, [0, 0.7, Double.pi / 2, -2.4])
    func everyPartLiesWithinTheRobotsRadius(shape: BodyShape, heading: Double) {
        let solids = CameraScene.robot(shape, colour: .teal, at: spot, heading: heading)
        #expect(!solids.isEmpty)
        for solid in solids {
            #expect(reach(of: solid, from: spot) <= HomeWorld.robotRadius, "\(shape) is wider than the robot")
            #expect(solid.bottom >= 0)
        }
        // And it is about as large as the robot is.
        #expect((solids.map { reach(of: $0, from: spot) }.max() ?? 0) > HomeWorld.robotRadius - 1)
    }

    @Test(arguments: RobotColour.allCases)
    func theShellIsThePickedColourOverAGraphiteBase(colour: RobotColour) throws {
        let solids = CameraScene.robot(.round, colour: colour, at: spot, heading: 0)
        let widest = solids.sorted { $0.size.x > $1.size.x }
        try #require(widest.count > 2)
        let base = widest[0], shell = widest[1]
        #expect(base.colour == SceneColour(hex: 0x2A2F36))
        #expect(shell.colour == SceneColour(hex: colour.shellHex.light))
        #expect(shell.size.x < base.size.x)
        #expect(shell.bottom >= base.top)
    }

    @Test(arguments: BodyShape.allCases, [0, 0.7, Double.pi / 2, -2.4])
    func theTealLightIsAtTheFrontAndTheRoundSensorOnTop(shape: BodyShape, heading: Double) throws {
        let solids = CameraScene.robot(shape, colour: .white, at: spot, heading: heading)
        let lights = solids.filter { $0.kind == .robotLight }
        #expect(lights.count == 1)
        let light = try #require(lights.first)
        #expect(light.colour == SceneColour(hex: Palette.accentTealHex))
        let offset = light.centre.onMap - spot
        #expect(offset.dot(HomePoint(angle: heading)) > HomeWorld.robotRadius / 2)
        #expect(abs(offset.dot(HomePoint(angle: heading + .pi / 2))) < 1e-9)

        let highest = try #require(solids.max { $0.top < $1.top })
        #expect(highest.shape == .cylinder)
        #expect(highest.size.x == highest.size.z)
    }

    @Test func theThreeShapesLookDifferent() {
        let shapes = BodyShape.allCases.map { CameraScene.robot($0, colour: .teal, at: .zero, heading: 0) }
        for (index, solids) in shapes.enumerated() {
            #expect(shapes.dropFirst(index + 1).allSatisfy { $0 != solids })
        }
        // The square front is wider across its front edge than the round one.
        func frontWidth(_ solids: [SceneSolid]) -> Double {
            solids.filter { $0.kind == .robotBody && $0.shape == .box && $0.bottom < 5 }
                .filter { $0.centre.x + $0.size.x / 2 > 11 }.map(\.size.z).max() ?? 0
        }
        #expect(frontWidth(shapes[BodyShape.allCases.firstIndex(of: .squareFront)!]) > 15)
        #expect(frontWidth(shapes[BodyShape.allCases.firstIndex(of: .round)!]) == 0)
    }

    /// Moving and turning the parts made at the origin, as the view does,
    /// puts them where they would be made.
    @Test func theBodyTurnsAsOnePiece() {
        let heading = 1.1
        let still = CameraScene.robot(.squareFront, colour: .red, at: .zero, heading: 0)
        let turned = CameraScene.robot(.squareFront, colour: .red, at: spot, heading: heading)
        let ahead = HomePoint(angle: heading), right = HomePoint(angle: heading + .pi / 2)
        #expect(still.count == turned.count)
        for (a, b) in zip(still, turned) {
            let expected = spot + ahead * a.centre.x + right * a.centre.z
            #expect(expected.distance(to: b.centre.onMap) < 1e-9)
            #expect(a.centre.y == b.centre.y && a.size == b.size)
            #expect(b.yaw == heading)
        }
    }

    @Test(arguments: [0, 0.7, Double.pi / 2, -2.4])
    func aWheelStandsOnTheFloorWhereABoxOfTheSameSizeDoes(heading: Double) {
        func solid(_ shape: SceneSolid.Shape) -> SceneSolid {
            SceneSolid(kind: .robotBody, shape: shape, centre: ScenePoint(spot, height: 4),
                       size: ScenePoint(x: 8, y: 8, z: 3), yaw: heading, colour: SceneColour(hex: 0x1E2227))
        }
        let wheel = solid(.wheel)
        #expect(wheel.floorCorners == solid(.box).floorCorners)
        #expect(wheel.bottom == 0 && wheel.top == 8)
        // As long as it is tall the way it rolls, and as wide as its axle.
        let ahead = HomePoint(angle: heading), right = HomePoint(angle: heading + .pi / 2)
        #expect(wheel.floorCorners.count == 4)
        for corner in wheel.floorCorners {
            #expect(abs(abs((corner - spot).dot(ahead)) - 4) < 1e-9)
            #expect(abs(abs((corner - spot).dot(right)) - 1.5) < 1e-9)
        }
    }

    // MARK: The sweeper

    @Test func theSweeperStandsClearOfTheFloorAndIsMadeOfFewParts() {
        let solids = CameraScene.robot(.sweeper, colour: .teal, at: spot, heading: 0)
        #expect(solids.count <= 30)
        #expect(solids.allSatisfy { $0.bottom >= 1.5 - 1e-9 && $0.top <= 20 })
    }

    @Test(arguments: RobotColour.allCases)
    func onlyTheSweepersHousingIsInThePickedColour(colour: RobotColour) {
        let solids = CameraScene.robot(.sweeper, colour: colour, at: spot, heading: 0)
        func between(_ bottom: Double, _ top: Double) -> [SceneSolid] {
            solids.filter { abs($0.bottom - bottom) < 1e-9 && abs($0.top - top) < 1e-9 }
        }
        let picked = SceneColour(hex: colour.shellHex.light)
        let housing = between(11, 16.5), body = between(2.8, 11)
        #expect(!housing.isEmpty && !body.isEmpty)
        #expect(housing.allSatisfy { $0.colour == picked })
        #expect(solids.filter { $0.colour == picked }.count == housing.count)
        #expect(body.allSatisfy { $0.colour == SceneColour(hex: 0xF2B61F) })
    }

    @Test func theSweepersWheelsStandAtItsSidesWithTheirHubsOutermost() {
        let solids = CameraScene.robot(.sweeper, colour: .teal, at: .zero, heading: 0)
        let wheels = solids.filter { $0.shape == .wheel }
        #expect(wheels.count == 4)
        let sides = solids.filter { $0.shape == .box }.flatMap(\.floorCorners).map { abs($0.y) }.max() ?? 0
        #expect(wheels.allSatisfy { abs($0.centre.z) - $0.size.z / 2 >= sides - 1e-9 })
        #expect(wheels.allSatisfy { abs($0.size.x - $0.size.y) < 1e-9 && abs($0.centre.y - 5.8) < 1e-9 })
        let widest = wheels.max { abs($0.centre.z) + $0.size.z / 2 < abs($1.centre.z) + $1.size.z / 2 }
        #expect(widest?.colour == SceneColour(hex: 0xA9B0B8))
    }

    /// The Shelf's dashed outline, the body itself and the ring of a picked
    /// robot.
    @Test(arguments: [4, 0, -10] as [CGFloat])
    func fromAboveTheSweeperHasOneEdgeRoundItsBodyBrushesAndWheels(inset: CGFloat) {
        let outline = RobotTopArt.outline(.sweeper, inset: inset)
        var pieces = 0
        outline.forEach { if case .move = $0 { pieces += 1 } }
        #expect(pieces == 1)

        // Where the parts reach in home points, at 9.16 to a home point.
        let edge = outline.boundingRect
        #expect(abs(edge.minX - (150 - 12.5 * 9.16 + inset)) < 0.1)
        #expect(abs(edge.maxX - (150 + 12.5 * 9.16 - inset)) < 0.1)
        #expect(abs(edge.minY - (150 - 12.8 * 9.16 + inset)) < 0.1)
        #expect(abs(edge.maxY - (150 + 12.5 * 9.16 - inset)) < 0.1)
        for side in [-1.0, 1] {
            // A brush, and a wheel's far edge.
            #expect(outline.contains(CGPoint(x: 150 + side * 7.9 * 9.16, y: 150 - 8.2 * 9.16)))
            #expect(outline.contains(CGPoint(x: 150 + side * (10.5 * 9.16 - inset), y: 150 + 6 * 9.16)))
        }
    }

    // MARK: The slim robot

    @Test func theSlimRobotIsFlatAndMadeOfFewParts() {
        let solids = CameraScene.robot(.slim, colour: .teal, at: spot, heading: 0)
        #expect(solids.count <= 30)
        #expect(solids.allSatisfy { $0.bottom >= 1.5 - 1e-9 && $0.top <= 7.2 + 1e-9 })
    }

    @Test(arguments: RobotColour.allCases)
    func theSlimRobotsShellAndLidAreTheTwoShadesOfThePickedColour(colour: RobotColour) {
        let solids = CameraScene.robot(.slim, colour: colour, at: spot, heading: 0)
        func between(_ bottom: Double, _ top: Double) -> [SceneSolid] {
            solids.filter { $0.kind == .robotBody && abs($0.bottom - bottom) < 1e-9 && abs($0.top - top) < 1e-9 }
        }
        let base = between(1.5, 2.8), shell = between(2.8, 6.4), lid = between(6.4, 6.8)
        #expect(!base.isEmpty && !shell.isEmpty && !lid.isEmpty)
        #expect(base.allSatisfy { $0.colour == SceneColour(hex: 0x2A2F36) })
        #expect(shell.allSatisfy { $0.colour == SceneColour(hex: colour.shellHex.light) })
        #expect(lid.allSatisfy { $0.colour == SceneColour(hex: colour.shellHex.dark) })
    }

    @Test func theSlimRobotsLensIsItsFrontmostPart() throws {
        let solids = CameraScene.robot(.slim, colour: .teal, at: .zero, heading: 0)
        let frontmost = try #require(solids.max { $0.centre.x + $0.size.x / 2 < $1.centre.x + $1.size.x / 2 })
        #expect(frontmost.colour == SceneColour(hex: 0x5F7F9C))
        #expect(abs(frontmost.centre.x + frontmost.size.x / 2 - 14.4) < 1e-9)
    }

    @Test(arguments: [4, 0, -10] as [CGFloat])
    func fromAboveTheSlimRobotsEdgeIsItsBases(inset: CGFloat) {
        let edge = RobotTopArt.outline(.slim, inset: inset).boundingRect
        #expect(abs(edge.minX - (150 - 11.5 * 9.16 + inset)) < 0.1)
        #expect(abs(edge.maxX - (150 + 11.5 * 9.16 - inset)) < 0.1)
        #expect(abs(edge.minY - (150 - 14 * 9.16 + inset)) < 0.1)
        #expect(abs(edge.maxY - (150 + 14 * 9.16 - inset)) < 0.1)
    }

    // MARK: The scrubber

    @Test func theScrubberStandsClearOfTheFloorAndIsMadeOfFewParts() {
        let solids = CameraScene.robot(.scrubber, colour: .teal, at: spot, heading: 0)
        #expect(solids.count <= 30)
        #expect(solids.allSatisfy { $0.bottom >= 1.5 - 1e-9 && $0.top <= 20 })
    }

    @Test(arguments: RobotColour.allCases)
    func onlyTheScrubbersTankIsInThePickedColour(colour: RobotColour) {
        let solids = CameraScene.robot(.scrubber, colour: colour, at: spot, heading: 0)
        func between(_ bottom: Double, _ top: Double) -> [SceneSolid] {
            solids.filter { abs($0.bottom - bottom) < 1e-9 && abs($0.top - top) < 1e-9 }
        }
        let picked = SceneColour(hex: colour.shellHex.light)
        let tank = between(12, 17.4), body = between(3, 11.5)
        #expect(!tank.isEmpty && !body.isEmpty)
        #expect(tank.allSatisfy { $0.colour == picked })
        #expect(solids.filter { $0.colour == picked }.count == tank.count)
        #expect(body.allSatisfy { $0.colour == SceneColour(hex: 0x2F74C0) })
    }

    @Test func theScrubbersPadIsInFrontItsSqueegeeBehindAndItsWaterAtBothSides() throws {
        let solids = CameraScene.robot(.scrubber, colour: .teal, at: .zero, heading: 0)
        func ahead(_ solid: SceneSolid) -> ClosedRange<Double> {
            (solid.centre.x - solid.size.x / 2)...(solid.centre.x + solid.size.x / 2)
        }
        let foremost = try #require(solids.max { ahead($0).upperBound < ahead($1).upperBound })
        #expect(foremost.shape == .cylinder && foremost.colour == SceneColour(hex: 0xDFE4EA))
        #expect(abs(ahead(foremost).upperBound - 15.8) < 1e-9)
        let rearmost = try #require(solids.min { ahead($0).lowerBound < ahead($1).lowerBound })
        #expect(rearmost.colour == SceneColour(hex: 0x1E2227) && abs(ahead(rearmost).lowerBound + 12.8) < 1e-9)

        // Past the window, which is past the body.
        for (hex, reach) in [(0x1D4F8A, 8.2), (0x8FD0EE, 8.4)] as [(UInt32, Double)] {
            let across = solids.filter { $0.colour == SceneColour(hex: hex) }.flatMap(\.floorCorners).map(\.y)
            #expect(abs((across.max() ?? 0) - reach) < 1e-9 && abs((across.min() ?? 0) + reach) < 1e-9)
        }
    }

    /// The dark line under the tank follows the body's round corners: set in
    /// all the way round, and nowhere by much more than it is along the sides.
    @Test func theScrubbersSeamIsSetInFromItsBodyAllTheWayRound() {
        let seam = CameraScene.robot(.scrubber, colour: .teal, at: .zero, heading: 0)
            .filter { abs($0.bottom - 11.5) < 1e-9 && abs($0.top - 12) < 1e-9 }
        func isCovered(_ ahead: Double, _ across: Double) -> Bool {
            seam.contains { abs(ahead - $0.centre.x) <= $0.size.x / 2 && abs(across - $0.centre.z) <= $0.size.z / 2 }
        }
        #expect(!seam.isEmpty)
        #expect(isCovered(8.49, 0) && !isCovered(8.51, 0) && isCovered(-10.49, 0) && !isCovered(-10.51, 0))
        #expect(isCovered(0, 7.49) && !isCovered(0, 7.51))
        for degree in 0...90 {
            // Round the front corner, whose middle is 5.5 ahead and 4.5 across.
            let angle = Double(degree) * .pi / 180
            #expect(!isCovered(5.5 + 3.45 * cos(angle), 4.5 + 3.45 * sin(angle)))
            #expect(isCovered(5.5 + 2.8 * cos(angle), 4.5 + 2.8 * sin(angle)))
        }
    }

    /// The Shelf's dashed outline, the body itself and the ring of a picked
    /// robot.
    @Test(arguments: [4, 0, -10] as [CGFloat])
    func fromAboveTheScrubberHasOneEdgeRoundItsBodyPadSqueegeeAndWheels(inset: CGFloat) {
        let outline = RobotTopArt.outline(.scrubber, inset: inset)
        var pieces = 0
        outline.forEach { if case .move = $0 { pieces += 1 } }
        #expect(pieces == 1)

        // Where the parts reach in home points, at 9.16 to a home point.
        let edge = outline.boundingRect
        #expect(abs(edge.minX - (150 - 10.2 * 9.16 + inset)) < 0.1)
        #expect(abs(edge.maxX - (150 + 10.2 * 9.16 - inset)) < 0.1)
        #expect(abs(edge.minY - (150 - 15.8 * 9.16 + inset)) < 0.1)
        #expect(abs(edge.maxY - (150 + 12.8 * 9.16 - inset)) < 0.1)
        for side in [-1.0, 1] {
            // An end of the squeegee, a side of the pad and a wheel.
            #expect(outline.contains(CGPoint(x: 150 + side * 8.8 * 9.16, y: 150 + 12.1 * 9.16)))
            #expect(outline.contains(CGPoint(x: 150 + side * 8.6 * 9.16, y: 150 - 6.6 * 9.16)))
            #expect(outline.contains(CGPoint(x: 150 + side * 9.6 * 9.16, y: 150 + 6.5 * 9.16)))
        }
    }

    // MARK: The drum vacuum

    @Test func theDrumVacuumStandsClearOfTheFloorAndIsMadeOfFewParts() {
        let solids = CameraScene.robot(.drumVac, colour: .teal, at: spot, heading: 0)
        #expect(solids.count <= 30)
        #expect(solids.allSatisfy { $0.bottom >= 1.5 - 1e-9 && $0.top <= 20 })
    }

    @Test(arguments: RobotColour.allCases)
    func onlyTheDrumVacuumsLidIsInThePickedColour(colour: RobotColour) {
        let solids = CameraScene.robot(.drumVac, colour: colour, at: spot, heading: 0)
        func between(_ bottom: Double, _ top: Double) -> [SceneSolid] {
            solids.filter { abs($0.bottom - bottom) < 1e-9 && abs($0.top - top) < 1e-9 }
        }
        let picked = SceneColour(hex: colour.shellHex.light)
        let lid = between(14.2, 16.6), drum = between(4.5, 13.2)
        #expect(!lid.isEmpty && !drum.isEmpty)
        #expect(lid.allSatisfy { $0.colour == picked })
        #expect(solids.filter { $0.colour == picked }.count == lid.count)
        #expect(drum.allSatisfy { $0.colour == SceneColour(hex: 0x3F8F63) })
    }

    /// Five balls, each overlapping the next, from inside the drum down to the
    /// nozzle.
    @Test func theDrumVacuumsHoseRunsUnbrokenFromItsDrumToItsNozzle() throws {
        let solids = CameraScene.robot(.drumVac, colour: .teal, at: .zero, heading: 0)
        let hose = solids.filter { $0.shape == .sphere }
        #expect(hose.count == 5)
        #expect(hose.allSatisfy { $0.colour == SceneColour(hex: 0x4B525B) && $0.kind == .robotBody })
        for (ball, next) in zip(hose, hose.dropFirst()) {
            let gap = ScenePoint(x: next.centre.x - ball.centre.x, y: next.centre.y - ball.centre.y,
                                 z: next.centre.z - ball.centre.z)
            #expect((gap.x * gap.x + gap.y * gap.y + gap.z * gap.z).squareRoot() < 3.4)
            #expect(next.centre.y < ball.centre.y)
        }
        let first = try #require(hose.first), last = try #require(hose.last)
        #expect(first.centre.onMap.length - 1.7 < 9.5)
        // It leaves the drum on the robot's right.
        #expect(first.centre.z > 0)
        #expect(last.bottom < 4.6 && last.centre.x < 12.8)
    }

    @Test func theDrumVacuumsNozzleIsInFrontAndItsHubsAreOutermost() throws {
        let solids = CameraScene.robot(.drumVac, colour: .teal, at: .zero, heading: 0)
        // The hose bends out past the nozzle, higher up.
        let onTheFloor = solids.filter { $0.shape != .sphere }
        let foremost = try #require(onTheFloor.max { $0.centre.x + $0.size.x / 2 < $1.centre.x + $1.size.x / 2 })
        #expect(foremost.colour == SceneColour(hex: 0x2A2F36) && foremost.size.z == 17)
        #expect(abs(foremost.centre.x + foremost.size.x / 2 - 13.5) < 1e-9)
        let widest = try #require(solids.max { abs($0.centre.z) + $0.size.z / 2 < abs($1.centre.z) + $1.size.z / 2 })
        #expect(widest.shape == .wheel && widest.colour == SceneColour(hex: 0xA9B0B8))
        #expect(abs(abs(widest.centre.z) + widest.size.z / 2 - 11.2) < 1e-9)
    }

    /// The Shelf's dashed outline, the body itself and the ring of a picked
    /// robot.
    @Test(arguments: [4, 0, -10] as [CGFloat])
    func fromAboveTheDrumVacuumHasOneEdgeRoundItsDrumNozzleAndWheels(inset: CGFloat) {
        let outline = RobotTopArt.outline(.drumVac, inset: inset)
        var pieces = 0
        outline.forEach { if case .move = $0 { pieces += 1 } }
        #expect(pieces == 1)

        // Where the parts reach in home points, at 9.16 to a home point.
        let edge = outline.boundingRect
        #expect(abs(edge.minX - (150 - 11 * 9.16 + inset)) < 0.1)
        #expect(abs(edge.maxX - (150 + 11 * 9.16 - inset)) < 0.1)
        #expect(abs(edge.minY - (150 - 13.5 * 9.16 + inset)) < 0.1)
        #expect(abs(edge.maxY - (150 + 11.5 * 9.16 - inset)) < 0.1)
        for side in [-1.0, 1] {
            // An end of the nozzle, and the back of a wheel.
            #expect(outline.contains(CGPoint(x: 150 + side * 8 * 9.16, y: 150 - 11.5 * 9.16)))
            #expect(outline.contains(CGPoint(x: 150 + side * 9.8 * 9.16, y: 150 + 11 * 9.16)))
        }
        // Behind the drum there is nothing between the wheels.
        #expect(outline.contains(CGPoint(x: 150, y: 150 + 9.4 * 9.16)))
        #expect(!outline.contains(CGPoint(x: 150, y: 150 + 11.2 * 9.16)))
    }

    /// The strips that hold the outline together when it is pulled in add
    /// nothing to it at full size.
    @Test func fromAboveTheDrumVacuumsOutlineIsOnlyItsParts() {
        let outline = RobotTopArt.outline(.drumVac, inset: 0)
        func isOnAPart(_ ahead: Double, _ across: Double) -> Bool {
            let isOnDrum = hypot(ahead, across) < 9.9
            let isOnNozzle = (9.4...13.5).contains(ahead) && abs(across) < 8.5
            let isOnWheel = (-11.5 ... -1.5).contains(ahead) && (8.6...11).contains(abs(across))
            return isOnDrum || isOnNozzle || isOnWheel
        }
        var wrong: [String] = []
        for ahead in stride(from: -14.95, through: 15, by: 0.2) {
            for across in stride(from: -11.95, through: 12, by: 0.2) {
                // A path tells points apart only to about a quarter of a picture
                // point on a curve, so leave out those half a point from it.
                guard abs(hypot(ahead, across) - 9.9) * 9.16 > 0.5 else { continue }
                let point = CGPoint(x: 150 + across * 9.16, y: 150 - ahead * 9.16)
                if outline.contains(point) != isOnAPart(ahead, across) { wrong.append("\(ahead), \(across)") }
            }
        }
        #expect(wrong.isEmpty)
    }

    @Test func theBodyShowsOnTopOfTheDocksPadButNotInTheRobotsEye() {
        let plan = FloorPlan.standard
        let solids = CameraScene.robot(.round, colour: .teal, at: .zero, heading: 0)
        let dock = CameraScene.solids(for: plan).filter { $0.kind == .dock }
        let padTop = dock.map(\.top).filter { $0 <= 1.4 }.max() ?? 0
        #expect(padTop > 0)
        #expect(solids.allSatisfy { $0.bottom > padTop })
        // Everything higher stands behind the parked robot's centre.
        let out = HomePoint(angle: plan.dockHeading)
        #expect(dock.filter { $0.top > padTop }.flatMap(\.floorCorners)
            .allSatisfy { ($0 - plan.dockPosition).dot(out) < 0 })
        // The lowest the nearest drawn slice reaches from the robot's eye, on
        // a screen no taller than it is wide.
        let slice = CameraScene.nearDistance * tan(CameraScene.horizontalFieldOfView * .pi / 360)
        #expect(solids.allSatisfy { $0.top < CameraScene.cameraHeight - slice })
    }

    @Test func theHomeItselfHasNoRobotInIt() {
        for place in Place.allCases {
            #expect(!CameraScene.solids(for: place.plan).contains { $0.kind == .robotBody || $0.kind == .robotLight })
        }
    }
}

/// The self-emptying dock: a charging pad, and a tower that the back of the
/// parked robot fits under.
@MainActor
struct DockSceneTests {

    private func dock(in plan: FloorPlan) -> [SceneSolid] {
        CameraScene.solids(for: plan).filter { $0.kind == .dock || $0.kind == .dockLight }
    }

    /// The charging pad, its grip lines and its contacts, all below the
    /// underside of the robot.
    private func pad(in plan: FloorPlan) -> [SceneSolid] { dock(in: plan).filter { $0.top <= 1.4 } }

    /// Everything but the pad: the tower, its opening and its legs.
    private func tower(in plan: FloorPlan) -> [SceneSolid] { dock(in: plan).filter { $0.top > 1.4 } }

    private func solids(_ hex: UInt32, in solids: [SceneSolid]) -> [SceneSolid] {
        solids.filter { $0.colour == SceneColour(hex: hex) }
    }

    /// The stretch of floor `solids` cover: how far out from the middle of the
    /// wall behind the dock, and how far to either side of it.
    private func floor(under solids: [SceneSolid], in plan: FloorPlan) -> (out: ClosedRange<Double>, across: ClosedRange<Double>) {
        let ahead = HomePoint(angle: plan.dockHeading), right = HomePoint(angle: plan.dockHeading + .pi / 2)
        let corners = solids.flatMap(\.floorCorners).map { $0 - (plan.dockPosition - ahead * 24) }
        let out = corners.map { $0.dot(ahead) }, across = corners.map { $0.dot(right) }
        return ((out.min() ?? 0)...(out.max() ?? 0), (across.min() ?? 0)...(across.max() ?? 0))
    }

    private func isClose(_ a: ClosedRange<Double>, _ b: ClosedRange<Double>) -> Bool {
        abs(a.lowerBound - b.lowerBound) < 1e-9 && abs(a.upperBound - b.upperBound) < 1e-9
    }

    /// How far `camera` is from the nearest of `solids`, up and down as well
    /// as across the floor.
    private func distance(from camera: ScenePoint, to solids: [SceneSolid]) -> Double {
        solids.map { solid in
            let up = max(solid.bottom - camera.y, camera.y - solid.top, 0)
            return HomePoint(x: solid.floorDistance(to: camera.onMap), y: up).length
        }.min() ?? .infinity
    }

    /// Everywhere near the dock the robot's centre can be, right down to the
    /// wall.
    private func spotsNearTheDock(in plan: FloorPlan, spacing: Double) -> [HomePoint] {
        let world = HomeWorld(plan: plan)
        let radius = HomeWorld.robotRadius
        return stride(from: radius, through: 160, by: spacing).flatMap { x in
            stride(from: plan.dockPosition.y - 120, through: plan.size.y - radius, by: spacing).map { HomePoint(x: x, y: $0) }
        }.filter { !world.isBlocked(at: $0) }
    }

    // MARK: - Its parts

    @Test(arguments: Place.allCases)
    func thePadIsALowGraphiteRectangleCentredWhereTheRobotBacksOn(place: Place) {
        let plan = place.plan
        let base = solids(0x2A2F36, in: pad(in: plan))
        let floor = floor(under: base, in: plan)
        #expect(isClose(floor.out, 5.5...32.5))
        #expect(isClose(floor.across, -21...21))
        #expect(base.allSatisfy { $0.bottom == 0 && abs($0.top - 1.2) < 1e-9 })
        #expect(base.filter { $0.shape == .cylinder }.count == 4)

        // The glow stays centred on the pad and shows all the way round it.
        let glow = CameraScene.dockGlow(for: plan)
        let middle = plan.dockPosition - HomePoint(angle: plan.dockHeading) * 5
        #expect(glow.centre.onMap.distance(to: middle) < 1e-9)
        #expect(glow.size.x == 60 && glow.size.z == 60)
        #expect(base.flatMap(\.floorCorners).allSatisfy { $0.distance(to: middle) < 30 })
    }

    @Test func twoGoldContactsAndFourGripLinesLieOnThePadClearOfTheRobot() {
        let plan = FloorPlan.standard
        let contacts = solids(0xC9A24B, in: pad(in: plan)), grips = solids(0x464D56, in: pad(in: plan))
        #expect(contacts.count == 2)
        #expect(grips.count == 4)
        #expect(contacts.allSatisfy { $0.size.x == 9 && $0.size.z == 3 })
        // Side by side, with the middle of the parked robot between them.
        let under = floor(under: contacts, in: plan)
        #expect(isClose(under.out, 19.5...28.5))
        #expect(abs(under.across.lowerBound + under.across.upperBound) < 1e-9)
        #expect(contacts[0].centre.onMap.distance(to: contacts[1].centre.onMap) > 3)
        for grip in grips {
            let across = floor(under: [grip], in: plan).across
            #expect(across.lowerBound > under.across.upperBound || across.upperBound < under.across.lowerBound)
        }
        let robotBottom = CameraScene.robot(.round, colour: .teal, at: .zero, heading: 0).map(\.bottom).min() ?? 0
        for solid in contacts + grips {
            #expect(abs(solid.bottom - 1.2) < 1e-9)
            #expect(solid.top > 1.2 && solid.top < robotBottom)
        }
        #expect(isClose(floor(under: pad(in: plan), in: plan).out, 5.5...32.5))
        #expect(isClose(floor(under: pad(in: plan), in: plan).across, -21...21))
    }

    @Test func theTowerStandsOnTwoLegsOverADarkOpening() {
        let plan = FloorPlan.standard
        let tower = tower(in: plan)
        let panel = solids(0x14171B, in: tower)
        #expect(panel.count == 1)
        #expect(isClose(floor(under: panel, in: plan).out, 5.5...7.5))
        #expect(panel.allSatisfy { $0.bottom == 0 && $0.top == 21 })

        let white = solids(0xF4F5F7, in: tower)
        let legs = white.filter { $0.bottom == 0 }
        #expect(legs.count == 2)
        for leg in legs {
            let floor = floor(under: [leg], in: plan)
            #expect(isClose(floor.out, 5.5...10))
            #expect(isClose(floor.across, 19...23) || isClose(floor.across, -23 ... -19))
            #expect(leg.top == 21)
        }

        let body = white.filter { $0.bottom > 0 }, lid = solids(0x2A2F36, in: tower)
        for part in [body, lid] {
            #expect(isClose(floor(under: part, in: plan).out, 5.5...14))
            #expect(isClose(floor(under: part, in: plan).across, -23...23))
            #expect(part.filter { $0.shape == .cylinder }.count == 2)
        }
        #expect(body.allSatisfy { $0.bottom == 21 && $0.top == 46 })
        #expect(lid.allSatisfy { $0.bottom == 46 && $0.top == 49 })
    }

    @Test func theTealLightIsOnTheTowersFrontUnderTheBinDoorsLine() throws {
        let plan = FloorPlan.standard
        let lights = dock(in: plan).filter { $0.kind == .dockLight }
        #expect(lights.count == 1)
        let light = try #require(lights.first)
        #expect(light.colour == SceneColour(hex: Palette.accentTealHex))
        #expect(light.size.z == 14)
        let line = try #require(solids(CameraScene.dockDoorLineHex, in: tower(in: plan)).first)
        #expect(line.size.y < 1)
        #expect(line.bottom > light.top)
        for part in [light, line] {
            let floor = floor(under: [part], in: plan)
            #expect(floor.out.lowerBound > 14 - 1e-9 && floor.out.upperBound < 15)
            #expect(abs(floor.across.lowerBound + floor.across.upperBound) < 1e-9)
            #expect(part.bottom > 21 && part.top < 46)
        }
    }

    @Test func theDockIsTheSameInEveryPlace() {
        let home = FloorPlan.standard
        for place in Place.allCases {
            let here = dock(in: place.plan)
            #expect(here.count == dock(in: home).count)
            for (a, b) in zip(here, dock(in: home)) {
                #expect(a.kind == b.kind && a.shape == b.shape && a.colour == b.colour && a.yaw == b.yaw)
                #expect(a.size == b.size && a.centre.y == b.centre.y)
                let offset = (a.centre.onMap - place.plan.dockPosition) - (b.centre.onMap - home.dockPosition)
                #expect(offset.length < 1e-9)
            }
        }
    }

    // MARK: - What is round it

    @Test(arguments: Place.allCases)
    func noPartReachesIntoAWallOrAnythingElse(place: Place) {
        let plan = place.plan
        let around = CameraScene.solids(for: plan).filter {
            switch $0.kind {
            case .wall, .skirting, .door, .doorFrame, .furniture: true
            default: false
            }
        } + CameraScene.parcel(at: plan.parcelPosition).filter { $0.kind == .parcel }
        #expect(around.contains { $0.kind == .wall } && around.contains { $0.kind == .skirting })
        /// How far two solids reach into each other, 0 or less when they only
        /// touch. Every one of these stands square to the map.
        func overlap(_ a: SceneSolid, _ b: SceneSolid) -> Double {
            func shared(_ side: KeyPath<HomePoint, Double>) -> Double {
                let p = a.floorCorners.map { $0[keyPath: side] }, q = b.floorCorners.map { $0[keyPath: side] }
                return min(p.max()!, q.max()!) - max(p.min()!, q.min()!)
            }
            return min(shared(\.x), shared(\.y), min(a.top, b.top) - max(a.bottom, b.bottom))
        }
        for part in dock(in: plan) {
            for solid in around {
                #expect(overlap(part, solid) < 1e-9, "the dock reaches into \(solid.kind)")
            }
        }
    }

    @Test(arguments: Place.allCases, BodyShape.allCases)
    func theParkedRobotTucksUnderTheTowerWithoutTouchingIt(place: Place, shape: BodyShape) {
        let plan = place.plan
        let robot = CameraScene.robot(shape, colour: .teal, at: plan.dockPosition, heading: plan.dockHeading)
        for part in robot {
            let body = floor(under: [part], in: plan)
            for solid in tower(in: plan) {
                let other = floor(under: [solid], in: plan)
                let isClear = part.top < solid.bottom || part.bottom > solid.top
                    || !body.out.overlaps(other.out) || !body.across.overlaps(other.across)
                #expect(isClear, "the \(shape) robot touches the tower")
            }
            #expect(part.bottom > (pad(in: plan).map(\.top).max() ?? 0))
        }
        #expect(floor(under: robot, in: plan).out.lowerBound < 14)
    }

    // MARK: - The cameras

    @Test(arguments: Place.allCases)
    func theRobotsEyeNeverReachesIntoTheTower(place: Place) {
        let plan = place.plan
        let tower = tower(in: plan)
        let spots = spotsNearTheDock(in: plan, spacing: 2)
        #expect(spots.count > 1000)
        // Right up against the wall in front of the dock too.
        #expect(spots.contains { $0.x == HomeWorld.robotRadius && abs($0.y - plan.dockPosition.y) <= 2 })
        let nearest = spots.map { spot in
            distance(from: CameraScene.cameraPose(robot: spot, heading: 0).position, to: tower)
        }.min() ?? 0
        #expect(nearest >= CameraScene.nearReach)
    }

    @Test(arguments: Place.allCases)
    func theFollowCameraNeverReachesIntoTheTower(place: Place) {
        let plan = place.plan
        let tower = tower(in: plan)
        let headings = (0..<8).map { Double($0) * .pi / 4 }
        let spots = spotsNearTheDock(in: plan, spacing: 8) + [plan.dockPosition]
        let nearest = spots.flatMap { spot in
            headings.map { heading in
                distance(from: CameraScene.cameraPose(robot: spot, heading: heading, glide: 1, in: plan).position, to: tower)
            }
        }.min() ?? 0
        #expect(nearest >= CameraScene.nearReach)
    }

    @Test(arguments: Place.allCases)
    func theGlideOutOfTheParkedRobotsEyeClearsTheTower(place: Place) {
        let plan = place.plan
        let tower = tower(in: plan)
        for step in 0...200 {
            let camera = CameraScene.cameraPose(robot: plan.dockPosition, heading: plan.dockHeading,
                                                glide: Double(step) / 200, in: plan).position
            #expect(distance(from: camera, to: tower) >= CameraScene.nearReach, "\(step) of 200 of the way out")
        }
    }

    // MARK: - From above

    /// The Map view's dock, the Dock screen's and the pause screen's small one.
    @Test(arguments: [CGRect(x: 8, y: 278, width: 22, height: 46), CGRect(x: 0, y: 0, width: 72, height: 264),
                      CGRect(x: 0, y: 0, width: 14, height: 51)])
    func fromAboveTheTowerIsAlongTheWallWithThePadInFrontOfIt(frame: CGRect) {
        let dock = DockFromAbove(in: frame)
        let slack = 1e-9
        // The two fill the picture exactly, so the dock keeps its size.
        #expect(abs(dock.tower.minX - frame.minX) < slack && abs(dock.pad.maxX - frame.maxX) < slack)
        #expect(abs(dock.tower.minY - frame.minY) < slack && abs(dock.tower.maxY - frame.maxY) < slack)
        #expect(abs(dock.tower.maxX - dock.pad.minX) < slack)
        #expect(abs(dock.tower.width - frame.width * 0.4) < slack)
        #expect(abs(dock.light.maxX - dock.tower.maxX) < slack)
        #expect(abs(dock.light.width - frame.width * 0.12) < slack)
        #expect(dock.light.minX > dock.tower.minX)
        #expect(dock.light.minY > dock.tower.minY && dock.light.maxY < dock.tower.maxY)

        #expect(dock.contacts.count == 2)
        #expect(dock.contacts.allSatisfy { dock.pad.contains($0) })
        #expect(!dock.contacts[0].intersects(dock.contacts[1]))
        let middle = (dock.contacts[0].midY + dock.contacts[1].midY) / 2
        for part in [dock.tower.midY, dock.pad.midY, dock.light.midY, middle] {
            #expect(abs(part - frame.midY) < slack)
        }
    }

    @Test(arguments: Place.allCases)
    func onTheMapTheTowerCoversTheParkedRobotsBackButNotItsBin(place: Place) {
        let plan = place.plan
        let robot = plan.dockPosition
        // The Map draws the dock with the wall on its left, so the robot has
        // to park facing right.
        #expect(plan.dockHeading == 0)
        let dock = DockFromAbove(in: MapArt.dockFrame(at: robot))

        let robotBack = robot.x - MapArt.bodyRadius
        #expect(dock.tower.maxX > robotBack + 5)
        #expect(dock.tower.minY < robot.y - MapArt.bodyRadius && dock.tower.maxY > robot.y + MapArt.bodyRadius)

        let wallLine = robot.x - DockShape.parkedOut
        #expect(dock.light.minX > wallLine && dock.light.minX > robotBack)
        #expect(abs(dock.light.midY - robot.y) < 1e-9)

        let binBack = robot.x - MapArt.binWindowSize.x / 2
        #expect(dock.tower.maxX - binBack <= 1)
    }
}

/// The camera behind the robot, and the glide to it and back.
@MainActor
struct FollowCameraTests {

    private static let headings = (0..<8).map { Double($0) * .pi / 4 }
    /// Both places with every room open and with only their first one open.
    private static let plans = Place.allCases.flatMap { place in
        [place.plan, place.plan.opening(only: [place.rooms[0]])]
    }
    /// The middle of the living room, with nothing near it.
    private let openFloor = HomePoint(x: 180, y: 250)

    private func followPose(robot: HomePoint, heading: Double, in plan: FloorPlan? = nil) -> CameraPose {
        CameraScene.cameraPose(robot: robot, heading: heading, glide: 1, in: plan ?? .standard)
    }

    private func dot(_ a: ScenePoint, _ b: ScenePoint) -> Double { a.x * b.x + a.y * b.y + a.z * b.z }

    /// How far down from level the camera sees `point`, less how far down it
    /// looks: how far below the middle of the picture the point is.
    private func angleBelowCentre(of point: ScenePoint, from pose: CameraPose) -> Double {
        let offset = ScenePoint(x: point.x - pose.position.x, y: point.y - pose.position.y, z: point.z - pose.position.z)
        return atan2(-dot(offset, pose.up), dot(offset, pose.forward))
    }

    /// Everywhere the camera is most likely to be squeezed: on the dock, in
    /// each open doorway, and up against both sides of each wall.
    private func tightSpots(in plan: FloorPlan) -> [HomePoint] {
        let doorways = plan.doorways.filter { plan.openRooms.contains($0.room) }
            .map { ($0.span.start + $0.span.end) * 0.5 }
        let world = HomeWorld(plan: plan)
        let besideWalls = plan.walls.flatMap { wall -> [HomePoint] in
            let along = wall.end - wall.start
            let out = HomePoint(angle: along.angle + .pi / 2) * HomeWorld.robotRadius
            return stride(from: 0.05, to: 1, by: 0.05).flatMap { share in
                [wall.start + along * share + out, wall.start + along * share - out]
            }.filter { !world.isBlocked(at: $0) }
        }
        return [plan.dockPosition] + doorways + besideWalls
    }

    @Test(arguments: headings)
    func onOpenFloorItSitsBehindAndAboveLookingDownAtTheRobot(heading: Double) {
        let robot = openFloor
        let pose = followPose(robot: robot, heading: heading)
        let offset = pose.position.onMap - robot
        #expect(offset.dot(HomePoint(angle: heading)) < 0)
        #expect(abs(offset.dot(HomePoint(angle: heading + .pi / 2))) < 1e-9)
        #expect(pose.position.y > CameraScene.cameraHeight)
        #expect(pose.forward.y < 0)
        #expect(pose.forward.onMap.dot(HomePoint(angle: heading)) > 0)
    }

    @Test func withNothingBehindTheRobotItSitsAtItsFullDistance() {
        let pose = followPose(robot: openFloor, heading: 0)
        #expect(abs(pose.position.x - (openFloor.x - CameraScene.followDistance)) < 1e-9)
        #expect(abs(pose.position.y - CameraScene.followHeight) < 1e-9)
    }

    @Test(arguments: headings)
    func theFollowPictureIsNeitherMirroredNorTurnedOver(heading: Double) {
        let pose = followPose(robot: openFloor, heading: heading)
        let eye = CameraScene.cameraPose(robot: openFloor, heading: heading)
        #expect(pose.right == eye.right)
        #expect(pose.up.y > 0)
        #expect(abs(dot(pose.forward, pose.forward) - 1) < 1e-9)
        #expect(abs(dot(pose.up, pose.up) - 1) < 1e-9)
        #expect(abs(dot(pose.forward, pose.right)) < 1e-9)
        #expect(abs(dot(pose.forward, pose.up)) < 1e-9)
    }

    @Test func fromTheRobotsEyeUpIsStraightUp() {
        #expect(CameraScene.cameraPose(robot: openFloor, heading: 0.8).up.y == 1)
    }

    @Test(arguments: plans)
    func inTightSpotsItNeverLeavesTheRobotsSideOfAWall(plan: FloorPlan) {
        let reach = CameraScene.nearReach
        let solids = CameraScene.solids(for: plan).filter { $0.kind == .wall || $0.kind == .door || $0.kind == .doorFrame }
        let spots = tightSpots(in: plan)
        #expect(spots.count > 20)
        for robot in spots {
            for heading in Self.headings {
                let pose = followPose(robot: robot, heading: heading, in: plan)
                let camera = pose.position
                let place = "robot at \(robot.x), \(robot.y) facing \(heading)"
                #expect(camera.y > CameraScene.cameraHeight)
                #expect((camera.onMap - robot).dot(HomePoint(angle: heading)) < 0, "not behind: \(place)")
                for solid in solids where solid.bottom < camera.y + reach && solid.top > camera.y - reach {
                    #expect(solid.floorDistance(to: camera.onMap) >= reach, "too near a \(solid.kind): \(place)")
                }
                // The whole line of sight from the robot's top to the camera.
                let blocked = (0...40).contains { step in
                    let share = Double(step) / 40
                    let height = 10 + (camera.y - 10) * share
                    let point = robot + (camera.onMap - robot) * share
                    return solids.contains { $0.bottom <= height && $0.top >= height && $0.floorDistance(to: point) == 0 }
                }
                #expect(!blocked, "a wall is in the way: \(place)")
                // Still low in the middle of the picture, inside its height on
                // a wide phone screen.
                let below = angleBelowCentre(of: ScenePoint(robot, height: 0), from: pose)
                let half = CameraScene.verticalFieldOfView(aspect: 932.0 / 430) * .pi / 360
                #expect(below > 0 && below < half * 0.6, "robot out of place in the picture: \(place)")
            }
        }
    }

    @Test func aWallCloseBehindBringsItInAndUp() {
        let open = followPose(robot: openFloor, heading: 0)
        let robot = HomePoint(x: HomeWorld.robotRadius, y: 200)
        let squeezed = followPose(robot: robot, heading: 0)
        #expect(squeezed.position.onMap.distance(to: robot) < 16)
        #expect(squeezed.position.x > 0)
        #expect(squeezed.position.y > open.position.y)
        // Never up to the wall over a doorway.
        #expect(squeezed.position.y + CameraScene.nearReach < CameraScene.doorwayHeight)
    }

    @Test func furnitureNeverStandsBetweenItAndTheRobot() {
        for plan in Self.plans {
            for piece in plan.furniture {
                let f = piece.footprint
                let gap = HomeWorld.robotRadius
                let world = HomeWorld(plan: plan)
                let spots = [HomePoint(x: f.minX - gap, y: f.center.y), HomePoint(x: f.maxX + gap, y: f.center.y),
                             HomePoint(x: f.center.x, y: f.minY - gap), HomePoint(x: f.center.x, y: f.maxY + gap)]
                for robot in spots where !world.isBlocked(at: robot) {
                    for heading in Self.headings {
                        let camera = followPose(robot: robot, heading: heading, in: plan).position.onMap
                        for step in 0...40 {
                            let point = robot + (camera - robot) * (Double(step) / 40)
                            #expect(!f.contains(point), "\(piece.kind) hides the robot")
                        }
                    }
                }
            }
        }
    }

    @Test(arguments: headings)
    func inEveryLaneOfTheAislesItStaysOutOfTheShelfUnits(heading: Double) {
        let plan = FloorPlan.warehouse.opening(only: [.loadingBay, .aisles])
        let world = HomeWorld(plan: plan)
        let shelves = plan.furniture.filter { $0.kind == .shelfUnit }.map(\.footprint)
        // The middle of each lane and both sides of it, up against the shelves.
        for x in [316.0, 355, 394, 470, 507, 544, 620, 657, 694, 770, 817, 864] {
            for y in stride(from: 16.0, through: 254, by: 34) {
                let robot = HomePoint(x: x, y: y)
                #expect(!world.isBlocked(at: robot))
                let camera = followPose(robot: robot, heading: heading, in: plan).position.onMap
                for step in 0...40 {
                    let point = robot + (camera - robot) * (Double(step) / 40)
                    #expect(!shelves.contains { $0.closestPoint(to: point).distance(to: point) < CameraScene.nearReach - 1e-9 },
                            "robot at \(x), \(y): a shelf unit is in the way")
                }
            }
        }
    }

    @Test(arguments: headings)
    func inTheRackingItStaysOutOfTheForkliftAndTheRacks(heading: Double) throws {
        let plan = FloorPlan.warehouse
        let world = HomeWorld(plan: plan)
        let footprints = plan.furniture.map(\.footprint)
        let forklift = try #require(plan.furniture.first { $0.kind == .forklift }).footprint
        // Right up against the forklift all the way round, and a little out.
        var spots: [HomePoint] = []
        for gap in [16.0, 26] {
            for x in stride(from: forklift.minX, through: forklift.maxX, by: 26) {
                spots += [HomePoint(x: x, y: forklift.minY - gap), HomePoint(x: x, y: forklift.maxY + gap)]
            }
            for y in stride(from: forklift.minY, through: forklift.maxY, by: 14) {
                spots += [HomePoint(x: forklift.minX - gap, y: y), HomePoint(x: forklift.maxX + gap, y: y)]
            }
        }
        // Along the racks on the top wall and the right one.
        spots += stride(from: 350.0, through: 630, by: 40).map { HomePoint(x: $0, y: 330) }
        spots += stride(from: 310.0, through: 500, by: 38).map { HomePoint(x: 820, y: $0) }
        for robot in spots {
            #expect(!world.isBlocked(at: robot), "\(robot.x), \(robot.y) is no open floor")
            let camera = followPose(robot: robot, heading: heading, in: plan).position.onMap
            for step in 0...40 {
                let point = robot + (camera - robot) * (Double(step) / 40)
                #expect(!footprints.contains { $0.closestPoint(to: point).distance(to: point) < CameraScene.nearReach - 1e-9 },
                        "robot at \(robot.x), \(robot.y): something is in the way")
            }
        }
    }

    @Test(arguments: headings)
    func roundTheCarItStaysOutOfItAndOfTheTyres(heading: Double) throws {
        let plan = FloorPlan.garage.opening(only: [.carBay])
        let world = HomeWorld(plan: plan)
        let footprints = plan.furniture.map(\.footprint)
        let car = try #require(plan.furniture.first { $0.kind == .car }).footprint
        // Right up against the car on every side, and further out.
        var spots: [HomePoint] = []
        for gap in [16.0, 30, 60] {
            for y in stride(from: car.minY, through: car.maxY, by: 44) {
                spots += [HomePoint(x: car.minX - gap, y: y), HomePoint(x: car.maxX + gap, y: y)]
            }
            for x in stride(from: car.minX, through: car.maxX, by: 22) {
                spots.append(HomePoint(x: x, y: car.maxY + gap))
            }
        }
        for gap in [16.0, 26] {
            for x in stride(from: 105.0, through: 200, by: 19) { spots.append(HomePoint(x: x, y: car.minY - gap)) }
        }
        for robot in spots {
            #expect(!world.isBlocked(at: robot), "\(robot.x), \(robot.y) is no open floor")
            let camera = followPose(robot: robot, heading: heading, in: plan).position.onMap
            #expect(!car.contains(camera), "robot at \(robot.x), \(robot.y): the camera is in the car")
            for step in 0...40 {
                let point = robot + (camera - robot) * (Double(step) / 40)
                #expect(!footprints.contains { $0.closestPoint(to: point).distance(to: point) < CameraScene.nearReach - 1e-9 },
                        "robot at \(robot.x), \(robot.y): something is in the way")
            }
        }
    }

    @Test(arguments: headings)
    func inTheWorkshopItStaysOutOfEveryPiece(heading: Double) throws {
        let plan = FloorPlan.garage.opening(only: [.carBay, .workshop])
        let world = HomeWorld(plan: plan)
        let footprints = plan.furniture.map(\.footprint)
        let table = try #require(plan.furniture.first { $0.kind == .sawTable }).footprint
        let chest = try #require(plan.furniture.first { $0.kind == .toolChest }).footprint
        // Right up against the saw table all the way round, and a little out.
        var spots: [HomePoint] = []
        for gap in [16.0, 28] {
            for x in stride(from: table.minX, through: table.maxX, by: 30) {
                spots += [HomePoint(x: x, y: table.minY - gap), HomePoint(x: x, y: table.maxY + gap)]
            }
            for y in stride(from: table.minY, through: table.maxY, by: 14) {
                spots += [HomePoint(x: table.minX - gap, y: y), HomePoint(x: table.maxX + gap, y: y)]
            }
        }
        // Along the workbench on both sides of the stool, and by the stool and
        // the tool chest.
        spots += [420.0, 460, 500, 580, 620, 660, 700].map { HomePoint(x: $0, y: 68) }
        spots += [HomePoint(x: 538, y: 104), HomePoint(x: chest.minX - 18, y: chest.center.y)]
        for robot in spots {
            #expect(!world.isBlocked(at: robot), "\(robot.x), \(robot.y) is no open floor")
            let camera = followPose(robot: robot, heading: heading, in: plan).position.onMap
            for step in 0...40 {
                let point = robot + (camera - robot) * (Double(step) / 40)
                #expect(!footprints.contains { $0.closestPoint(to: point).distance(to: point) < CameraScene.nearReach - 1e-9 },
                        "robot at \(robot.x), \(robot.y): something is in the way")
            }
        }
    }

    @Test(arguments: headings)
    func inTheStorageItStaysOutOfEveryPiece(heading: Double) throws {
        let plan = FloorPlan.garage
        let world = HomeWorld(plan: plan)
        let footprints = plan.furniture.map(\.footprint)
        let mower = try #require(plan.furniture.first { $0.kind == .mower }).footprint
        // Right up against the mower all the way round, and a little out.
        var spots: [HomePoint] = []
        for gap in [16.0, 26] {
            for x in stride(from: mower.minX, through: mower.maxX, by: 14) {
                spots += [HomePoint(x: x, y: mower.minY - gap), HomePoint(x: x, y: mower.maxY + gap)]
            }
            for y in stride(from: mower.minY, through: mower.maxY, by: 18) {
                spots += [HomePoint(x: mower.minX - gap, y: y), HomePoint(x: mower.maxX + gap, y: y)]
            }
        }
        // Along the shelf unit and the bikes, and on the two open sides of the
        // paint tins.
        spots += stride(from: 420.0, through: 700, by: 40).map { HomePoint(x: $0, y: 458) }
        spots += stride(from: 380.0, through: 510, by: 26).map { HomePoint(x: $0, y: 338) }
        spots += [HomePoint(x: 812, y: 315), HomePoint(x: 855, y: 358)]
        for robot in spots {
            #expect(!world.isBlocked(at: robot), "\(robot.x), \(robot.y) is no open floor")
            let camera = followPose(robot: robot, heading: heading, in: plan).position.onMap
            for step in 0...40 {
                let point = robot + (camera - robot) * (Double(step) / 40)
                #expect(!footprints.contains { $0.closestPoint(to: point).distance(to: point) < CameraScene.nearReach - 1e-9 },
                        "robot at \(robot.x), \(robot.y): something is in the way")
            }
        }
    }

    /// Turning on the spot just past a doorway swings the camera past the end
    /// of the wall, where the way back changes from long to short.
    @Test func theCameraGlidesInRatherThanJumpingAsTheViewSwingsPastAWallsEnd() {
        let robot = HomePoint(x: 330, y: 253)
        let backs = (0...360).map { CameraScene.followBack(robot: robot, heading: Double($0) * .pi / 180, in: .standard) }
        #expect((backs.max() ?? 0) - (backs.min() ?? 0) > 40)
        #expect(zip(backs, backs.dropFirst()).allSatisfy { abs($0 - $1) < 15 })
    }

    // MARK: - The glide

    @Test(arguments: headings)
    func aGlideRunsFromTheRobotsEyeToTheFollowPose(heading: Double) {
        let robot = FloorPlan.standard.dockPosition
        let start = CameraScene.cameraPose(robot: robot, heading: heading, glide: 0, in: .standard)
        #expect(start == CameraScene.cameraPose(robot: robot, heading: heading))
        let end = followPose(robot: robot, heading: heading)
        // On the way it only ever moves back and up.
        let poses = stride(from: 0.0, through: 1, by: 0.05).map {
            CameraScene.cameraPose(robot: robot, heading: heading, glide: $0, in: .standard)
        }
        for (before, after) in zip(poses, poses.dropFirst()) {
            #expect(after.position.y > before.position.y)
            #expect(after.position.onMap.distance(to: robot) >= before.position.onMap.distance(to: robot))
        }
        #expect(CameraScene.cameraPose(robot: robot, heading: heading, glide: 2, in: .standard) == end)
    }

    @Test func theGlideTakesWellUnderASecondEachWay() {
        #expect(CameraScene.glideDuration < 0.8)
        let frame = 1.0 / 60
        for isFollowing in [true, false] {
            var glide = isFollowing ? 0.0 : 1.0
            let target = isFollowing ? 1.0 : 0.0
            var frames = 0
            while glide != target && frames < 1000 {
                let next = CameraScene.glided(from: glide, isFollowing: isFollowing, elapsed: frame, reduceMotion: false)
                #expect(abs(next - glide) <= frame / CameraScene.glideDuration + 1e-9)
                #expect((0...1).contains(next))
                glide = next
                frames += 1
            }
            #expect(glide == target)
            #expect(frames > 1)
            #expect(Double(frames) * frame < CameraScene.glideDuration + 2 * frame)
        }
    }

    @Test func withReduceMotionTheViewCuts() {
        #expect(CameraScene.glided(from: 0, isFollowing: true, elapsed: 0, reduceMotion: true) == 1)
        #expect(CameraScene.glided(from: 1, isFollowing: false, elapsed: 0, reduceMotion: true) == 0)
    }

    @Test func aViewAlreadyThereStaysThere() {
        #expect(CameraScene.glided(from: 1, isFollowing: true, elapsed: 5, reduceMotion: false) == 1)
        #expect(CameraScene.glided(from: 0, isFollowing: false, elapsed: 5, reduceMotion: false) == 0)
        #expect(CameraScene.glided(from: 0.4, isFollowing: true, elapsed: 0, reduceMotion: false) == 0.4)
    }
}

/// The high camera in the corner of the room the robot is in.
@MainActor
struct CornerCameraTests {

    /// Everywhere the robot can stand in `room`, on a coarse grid.
    private func spots(in room: HomeRoom, of plan: FloorPlan) -> [HomePoint] {
        let world = HomeWorld(plan: plan)
        let gap = HomeWorld.robotRadius
        let frame = room.frame
        return stride(from: frame.minX + gap, through: frame.maxX - gap, by: 24).flatMap { x in
            stride(from: frame.minY + gap, through: frame.maxY - gap, by: 24).map { HomePoint(x: x, y: $0) }
        }.filter { !world.isBlocked(at: $0) }
    }

    @Test(arguments: Place.allCases)
    func itSitsHighInsideTheRoomLookingAtTheRobot(place: Place) {
        let plan = place.plan
        let reach = CameraScene.nearReach
        let solids = CameraScene.solids(for: plan)
        for room in plan.rooms {
            let spots = spots(in: room, of: plan)
            #expect(spots.count > 10)
            for start in spots {
                let corner = CameraScene.farthestCorner(of: room, from: start)
                #expect(room.frame.contains(corner))
                // Watching from the shot's start and as the robot drives on.
                for robot in [start, spots[0], spots[spots.count / 2], spots[spots.count - 1]] {
                    let pose = CameraScene.cornerPose(at: corner, watching: robot)
                    let camera = pose.position
                    #expect(camera.onMap == corner)
                    #expect(camera.y + reach < CameraScene.wallHeight)

                    let sight = ScenePoint(x: robot.x - camera.x, y: -camera.y, z: robot.y - camera.z)
                    let distance = (sight.x * sight.x + sight.y * sight.y + sight.z * sight.z).squareRoot()
                    #expect(abs(pose.forward.x - sight.x / distance) < 1e-9)
                    #expect(abs(pose.forward.y - sight.y / distance) < 1e-9)
                    #expect(abs(pose.forward.z - sight.z / distance) < 1e-9)
                    // The right way up, and not mirrored.
                    #expect(pose.right.y == 0)
                    #expect(pose.up.y > 0)
                }
                for wall in plan.walls {
                    #expect(wall.closestPoint(to: corner).distance(to: corner) >= reach)
                }
                for solid in solids where solid.top > CameraScene.cornerHeight - reach {
                    #expect(solid.floorDistance(to: corner) >= reach - 1e-9, "too near a \(solid.kind)")
                }
            }
        }
    }

    @Test(arguments: Place.allCases)
    func itTakesTheCornerFarthestFromTheRobot(place: Place) {
        let plan = place.plan
        let inset = CameraScene.cornerInset
        for room in plan.rooms {
            let f = room.frame
            let corners = [f.minX + inset, f.maxX - inset].flatMap { x in
                [f.minY + inset, f.maxY - inset].map { HomePoint(x: x, y: $0) }
            }
            for robot in spots(in: room, of: plan) {
                let corner = CameraScene.farthestCorner(of: room, from: robot)
                #expect(corners.contains(corner))
                let farthest = corners.map { $0.distance(to: robot) }.max() ?? 0
                #expect(abs(corner.distance(to: robot) - farthest) < 1e-9)
            }
        }
    }

    @Test(arguments: Place.allCases)
    func itTakesTheFarthestOfTheCornersThatSeeTheRobot(place: Place) {
        let plan = place.plan
        let inset = CameraScene.cornerInset
        for room in plan.rooms {
            let f = room.frame
            let corners = [f.minX + inset, f.maxX - inset].flatMap { x in
                [f.minY + inset, f.maxY - inset].map { HomePoint(x: x, y: $0) }
            }
            for robot in spots(in: room, of: plan) {
                let seeing = corners.filter { CameraScene.isRobotSeen(at: robot, from: $0, in: plan) }
                let corner = CameraScene.farthestCornerSeeing(robot, in: room, of: plan)
                #expect((corner == nil) == seeing.isEmpty)
                if let corner {
                    #expect(seeing.contains(corner))
                    let farthest = seeing.map { $0.distance(to: robot) }.max() ?? 0
                    #expect(abs(corner.distance(to: robot) - farthest) < 1e-9)
                }
                // Nothing changes where the farthest corner of all sees it.
                let farthest = CameraScene.farthestCorner(of: room, from: robot)
                if seeing.contains(farthest) { #expect(corner == farthest) }
                // The car hides the car bay from its far corners, but no spot
                // in the garage from all four.
                if place == .garage { #expect(corner != nil, "hidden at \(robot.x), \(robot.y)") }
            }
        }
    }

    @Test func aRobotBesideTheCoffeeTableIsSeenOverIt() throws {
        let plan = FloorPlan.standard
        let table = try #require(plan.furniture.first { $0.kind == .coffeeTable }).footprint
        let robot = HomePoint(x: 215, y: 120)
        let corner = CameraScene.farthestCorner(of: plan.rooms[0], from: robot)
        // The line of sight does pass over the table.
        #expect((0...100).contains { table.contains(robot + (corner - robot) * (Double($0) / 100)) })
        #expect(CameraScene.isRobotSeen(at: robot, from: corner, in: plan))
        #expect(CameraScene.farthestCornerSeeing(robot, in: plan.rooms[0], of: plan) == corner)
        // Right up against the table it is too low behind it.
        #expect(!CameraScene.isRobotSeen(at: HomePoint(x: 194, y: 140), from: corner, in: plan))
    }

    @Test func aLineOfSightStraightAlongTheRoomIsBlockedOnlyByWhatIsUnderIt() {
        let plan = FloorPlan.garage
        // Over the car, and down the lane beside it, both ways.
        #expect(!CameraScene.isRobotSeen(at: HomePoint(x: 150, y: 380), from: HomePoint(x: 150, y: 10), in: plan))
        #expect(!CameraScene.isRobotSeen(at: HomePoint(x: 250, y: 240), from: HomePoint(x: 10, y: 240), in: plan))
        #expect(CameraScene.isRobotSeen(at: HomePoint(x: 40, y: 200), from: HomePoint(x: 40, y: 500), in: plan))
        #expect(CameraScene.isRobotSeen(at: HomePoint(x: 40, y: 400), from: HomePoint(x: 280, y: 400), in: plan))
    }

    @Test func everyPieceOfFurnitureIsAsTallAsItIsBuilt() {
        var measured: [FurnitureKind: Double] = [:]
        for place in Place.allCases {
            for solid in CameraScene.solids(for: place.plan) {
                if case .furniture(let kind) = solid.kind { measured[kind] = max(measured[kind] ?? 0, solid.top) }
            }
        }
        for kind in FurnitureKind.allCases {
            #expect(abs((measured[kind] ?? 0) - CameraScene.height(of: kind)) < 1e-9, "\(kind)")
        }
    }

    @Test func theRobotIsNeverRightUnderneath() {
        #expect(CameraScene.cornerInset < HomeWorld.robotRadius)
    }
}

/// Which shot shows when while auto clean runs, and the cuts between them.
@MainActor
struct AutoCleanFilmTests {

    private let plan = FloorPlan.standard
    private let livingRoom = HomePoint(x: 180, y: 250)
    private let kitchen = HomePoint(x: 400, y: 100)
    private let frame = 1.0 / 60

    private func kind(_ film: AutoCleanFilm) -> String {
        switch film.shot {
        case nil: "off"
        case .follow: "follow"
        case .corner: "corner"
        case .eye: "eye"
        }
    }

    private func step(_ film: inout AutoCleanFilm, to time: TimeInterval?, robot: HomePoint? = nil,
                      isOnTripHome: Bool = false, elapsed: TimeInterval = 1.0 / 60, reduceMotion: Bool = false) {
        film.advance(to: time, robot: robot ?? livingRoom, isOnTripHome: isOnTripHome, elapsed: elapsed,
                     reduceMotion: reduceMotion, in: plan)
    }

    /// A film running since auto clean was turned on, stepped to `time`.
    private func film(at time: TimeInterval) -> AutoCleanFilm {
        var film = AutoCleanFilm()
        step(&film, to: nil)
        for tick in 0..<Int(time * 4) { step(&film, to: Double(tick) / 4, elapsed: 0.25) }
        step(&film, to: time, elapsed: 0.25)
        return film
    }

    private func eyePose(_ robot: HomePoint) -> CameraPose { CameraScene.cameraPose(robot: robot, heading: 0) }
    private func followPose(_ robot: HomePoint) -> CameraPose {
        CameraScene.cameraPose(robot: robot, heading: 0, glide: 1, in: plan)
    }

    @Test func theShotsGoRoundInOrder() {
        var film = AutoCleanFilm()
        step(&film, to: nil)
        #expect(kind(film) == "off")
        let moments: [(TimeInterval, String)] = [
            (0, "follow"), (3, "follow"), (5.99, "follow"),
            (6, "corner"), (8, "corner"), (10.99, "corner"),
            (11, "eye"), (13, "eye"), (14.99, "eye"),
            (15, "follow"), (20.99, "follow"), (21, "corner"), (26, "eye"), (30, "follow"),
        ]
        for (time, expected) in moments {
            step(&film, to: time)
            #expect(kind(film) == expected, "at \(time) s")
        }
    }

    @Test func timeStandingStillHoldsTheShot() {
        var film = film(at: 7)
        let shot = film.shot
        for _ in 0..<1200 { step(&film, to: 7) }
        #expect(film.shot == shot)
        step(&film, to: 10.9)
        #expect(film.shot == shot)
    }

    @Test func theCornerIsKeptForTheWholeShot() {
        var film = film(at: 6)
        let camera = film.pose(robot: livingRoom, heading: 0, in: plan).position
        #expect(camera.onMap == CameraScene.farthestCorner(of: plan.rooms[0], from: livingRoom))
        // Right across the room, where another corner is the farthest.
        let across = HomePoint(x: 20, y: 90)
        #expect(CameraScene.farthestCorner(of: plan.rooms[0], from: across) != camera.onMap)
        step(&film, to: 8, robot: across)
        #expect(film.pose(robot: across, heading: 0, in: plan)
                == CameraScene.cornerPose(at: camera.onMap, watching: across))
    }

    @Test func leavingTheRoomDuringACornerShotCutsToTheFollowCamera() {
        var film = film(at: 7)
        #expect(kind(film) == "corner")
        step(&film, to: 7.5, robot: kitchen)
        #expect(film.shot == .follow)
        #expect(film.pose(robot: kitchen, heading: 0, in: plan) == followPose(kitchen))
        // The round carries on from there, with a whole follow shot and then
        // a corner of the new room.
        step(&film, to: 13.4, robot: kitchen)
        #expect(film.shot == .follow)
        step(&film, to: 13.5, robot: kitchen)
        #expect(film.shot == .corner(room: .kitchen, spot: CameraScene.farthestCorner(of: plan.rooms[1], from: kitchen)))
        step(&film, to: 18.5, robot: kitchen)
        #expect(film.shot == .eye)
    }

    @Test(arguments: [3.0, 7, 12])
    func theTripHomeIsShownFromTheFollowCameraThroughout(start: TimeInterval) {
        var film = film(at: start)
        for second in 1...40 {
            step(&film, to: start + Double(second), isOnTripHome: true)
            #expect(film.shot == .follow)
            #expect(film.pose(robot: livingRoom, heading: 0, in: plan) == followPose(livingRoom))
        }
    }

    @Test func inTheAislesTheRoundGoesBetweenTheFollowCameraAndTheEye() {
        let plan = FloorPlan.warehouse.opening(only: [.loadingBay, .aisles])
        let lane = HomePoint(x: 507, y: 135)
        var film = AutoCleanFilm()
        film.advance(to: nil, robot: lane, isOnTripHome: false, elapsed: frame, reduceMotion: false, in: plan)
        for tick in 0..<200 {
            let time = Double(tick) / 4
            film.advance(to: time, robot: lane, isOnTripHome: false, elapsed: 0.25, reduceMotion: false, in: plan)
            // Six seconds from behind, four from the eye, and round again.
            #expect(kind(film) == (time.truncatingRemainder(dividingBy: 10) < 6 ? "follow" : "eye"), "at \(time) s")
        }
        #expect(RoomKind.allCases.filter { !AutoCleanFilm.hasCornerShot(in: $0) } == [.aisles])
    }

    @Test func theRackingKeepsItsCornerShot() throws {
        let plan = FloorPlan.warehouse
        let racking = try #require(plan.rooms.first { $0.kind == .racking })
        let robot = HomePoint(x: 510, y: 400)
        #expect(AutoCleanFilm.hasCornerShot(in: .racking))
        var film = AutoCleanFilm()
        for time in [0.0, 6] {
            film.advance(to: time, robot: robot, isOnTripHome: false, elapsed: frame, reduceMotion: false, in: plan)
        }
        let corner = try #require(CameraScene.farthestCornerSeeing(robot, in: racking, of: plan))
        #expect(film.shot == .corner(room: .racking, spot: corner))
    }

    @Test func theCarBayKeepsAllThreeShots() {
        let plan = FloorPlan.garage.opening(only: [.carBay])
        let robot = HomePoint(x: 250, y: 300)
        #expect(AutoCleanFilm.hasCornerShot(in: .carBay))
        var film = AutoCleanFilm()
        var shots: [String] = []
        for time in stride(from: 0.0, through: 15, by: 0.25) {
            film.advance(to: time, robot: robot, isOnTripHome: false, elapsed: 0.25, reduceMotion: false, in: plan)
            if shots.last != kind(film) { shots.append(kind(film)) }
        }
        #expect(shots == ["follow", "corner", "eye", "follow"])
    }

    @Test func theWorkshopKeepsItsCornerShotClearOfItsFurniture() throws {
        let plan = FloorPlan.garage.opening(only: [.carBay, .workshop])
        let workshop = try #require(plan.rooms.first { $0.kind == .workshop })
        #expect(AutoCleanFilm.hasCornerShot(in: .workshop))
        for robot in [HomePoint(x: 510, y: 200), HomePoint(x: 720, y: 185)] {
            var film = AutoCleanFilm()
            for time in [0.0, 6] {
                film.advance(to: time, robot: robot, isOnTripHome: false, elapsed: frame, reduceMotion: false, in: plan)
            }
            let corner = try #require(CameraScene.farthestCornerSeeing(robot, in: workshop, of: plan))
            #expect(film.shot == .corner(room: .workshop, spot: corner))
            let camera = film.pose(robot: robot, heading: 0, in: plan).position
            #expect(workshop.frame.contains(camera.onMap))
            #expect(plan.furniture.allSatisfy { !$0.footprint.contains(camera.onMap) })
        }
    }

    /// From each of the four corners in turn.
    @Test func theStorageKeepsItsCornerShotClearOfItsFurniture() throws {
        let plan = FloorPlan.garage
        let storage = try #require(plan.rooms.first { $0.kind == .storage })
        #expect(AutoCleanFilm.hasCornerShot(in: .storage))
        var corners: Set<HomePoint> = []
        for robot in [HomePoint(x: 340, y: 340), HomePoint(x: 340, y: 450), HomePoint(x: 760, y: 340), HomePoint(x: 860, y: 390)] {
            var film = AutoCleanFilm()
            for time in [0.0, 6] {
                film.advance(to: time, robot: robot, isOnTripHome: false, elapsed: frame, reduceMotion: false, in: plan)
            }
            let corner = try #require(CameraScene.farthestCornerSeeing(robot, in: storage, of: plan))
            #expect(film.shot == .corner(room: .storage, spot: corner))
            let camera = film.pose(robot: robot, heading: 0, in: plan).position
            #expect(storage.frame.contains(camera.onMap))
            #expect(plan.furniture.allSatisfy { !$0.footprint.contains(camera.onMap) })
            corners.insert(corner)
        }
        #expect(corners.count == 4)
    }

    @Test func drivingIntoTheAislesEndsACornerShotOfTheLoadingBay() {
        let plan = FloorPlan.warehouse.opening(only: [.loadingBay, .aisles])
        var film = AutoCleanFilm()
        for (time, x) in [(0.0, 250.0), (6, 270), (7, 320)] {
            film.advance(to: time, robot: HomePoint(x: x, y: 135), isOnTripHome: false, elapsed: frame,
                         reduceMotion: false, in: plan)
            #expect(kind(film) == (time == 6 ? "corner" : "follow"))
        }
    }

    // MARK: - Corners that cannot see the robot

    /// In the lane to the right of the car, which the car hides from both of
    /// the car bay's left corners.
    private let rightOfCar = HomePoint(x: 250, y: 300)
    /// In the lane to its left, hidden from both right corners.
    private let leftOfCar = HomePoint(x: 50, y: 250)

    /// A film of the car bay, stepped a frame at a time to where a corner shot
    /// of a robot to the right of the car has run for a second.
    private func filmOfCarBay() -> AutoCleanFilm {
        var film = AutoCleanFilm()
        run(&film, from: 0, to: 7, robot: rightOfCar)
        return film
    }

    /// Steps `film` a frame at a time through the garage from one time up to,
    /// and with, another, with the robot at `robot` throughout.
    private func run(_ film: inout AutoCleanFilm, from start: TimeInterval, to end: TimeInterval, robot: HomePoint) {
        for tick in Int((start * 60).rounded())...Int((end * 60).rounded()) {
            film.advance(to: Double(tick) / 60, robot: robot, isOnTripHome: false, elapsed: frame,
                         reduceMotion: false, in: .garage)
        }
    }

    @Test func aRobotTheFarthestCornerCannotSeeIsFilmedFromAnother() {
        let plan = FloorPlan.garage
        let carBay = plan.rooms[0]
        let farthest = CameraScene.farthestCorner(of: carBay, from: rightOfCar)
        #expect(!CameraScene.isRobotSeen(at: rightOfCar, from: farthest, in: plan))
        // The top right corner, up the lane the robot is in.
        let inset = CameraScene.cornerInset
        let corner = HomePoint(x: carBay.frame.maxX - inset, y: carBay.frame.minY + inset)
        #expect(filmOfCarBay().shot == .corner(room: .carBay, spot: corner))
    }

    @Test func aRobotHiddenFromAllFourCornersGetsTheEyeShot() {
        // Between the sofa and the coffee table.
        let hidden = HomePoint(x: 120, y: 88)
        #expect(!HomeWorld(plan: plan).isBlocked(at: hidden))
        #expect(CameraScene.farthestCornerSeeing(hidden, in: plan.rooms[0], of: plan) == nil)
        var film = film(at: 5.9)
        step(&film, to: 6, robot: hidden)
        #expect(film.shot == .eye)
        step(&film, to: 9.9, robot: hidden)
        #expect(film.shot == .eye)
        step(&film, to: 10, robot: hidden)
        #expect(film.shot == .follow)
    }

    @Test func drivingBehindTheCarForHalfASecondCutsToTheFollowCamera() {
        var film = filmOfCarBay()
        let shot = film.shot
        run(&film, from: 7.25, to: 7.7, robot: leftOfCar)
        #expect(film.shot == shot)
        // Standing still with the clean paused is not staying hidden.
        for _ in 0..<120 { run(&film, from: 7.7, to: 7.7, robot: leftOfCar) }
        #expect(film.shot == shot)
        run(&film, from: 7.75, to: 7.75, robot: leftOfCar)
        #expect(film.shot == .follow)
        #expect(film.pose(robot: leftOfCar, heading: 0, in: .garage)
                == CameraScene.cameraPose(robot: leftOfCar, heading: 0, glide: 1, in: .garage))
        // A whole follow shot, then a corner that sees it there.
        run(&film, from: 7.75, to: 13.7, robot: leftOfCar)
        #expect(film.shot == .follow)
        run(&film, from: 13.75, to: 13.75, robot: leftOfCar)
        #expect(kind(film) == "corner")
        #expect(film.shot != shot)
    }

    @Test func beingHiddenForLessThanHalfASecondKeepsTheCornerShot() {
        var film = filmOfCarBay()
        let shot = film.shot
        // Twice, which together is longer than half a second.
        for start in [7.25, 8.25] {
            run(&film, from: start, to: start + 0.45, robot: leftOfCar)
            #expect(film.shot == shot)
            run(&film, from: start + 0.5, to: start + 0.95, robot: rightOfCar)
            #expect(film.shot == shot)
        }
        // It runs its full time.
        run(&film, from: 9.25, to: 10.95, robot: rightOfCar)
        #expect(film.shot == shot)
        run(&film, from: 11, to: 11, robot: rightOfCar)
        #expect(film.shot == .eye)
    }

    /// Every corner shot of a whole clean starts with the robot in sight and
    /// never loses it for longer than half a second.
    @Test(arguments: Place.allCases)
    func throughAWholeAutoCleanACornerShotKeepsTheRobotInSight(place: Place) {
        let world = HomeWorld(plan: place.plan)
        world.driveOff()
        world.setAutoCleaning(true)
        var film = AutoCleanFilm()
        var hiddenFrames = 0, cornerShots = 0
        for _ in 0..<(60 * 300) where !world.isDocked {
            world.tick(dt: frame)
            let before = film.shot
            film.advance(to: world.timeAutoCleaning, robot: world.robotPosition, isOnTripHome: world.isOnTripHome,
                         elapsed: frame, reduceMotion: false, in: world.plan)
            guard case .corner(_, let spot) = film.shot else { continue }
            let isSeen = CameraScene.isRobotSeen(at: world.robotPosition, from: spot, in: world.plan)
            if film.shot != before {
                cornerShots += 1
                #expect(isSeen)
            }
            hiddenFrames = isSeen ? 0 : hiddenFrames + 1
            #expect(hiddenFrames <= 31)
        }
        #expect(world.isDocked)
        #expect(cornerShots >= 2)
    }

    // MARK: - Looking along the route

    /// At the foot of the lane to the right of the car, level with the doorway
    /// to the storage.
    private let footOfLane = HomePoint(x: 250, y: 395)

    /// The camera's spot in the top right corner of the car bay, up the lane to
    /// the right of the car.
    private var topOfLane: HomePoint {
        let frame = FloorPlan.garage.rooms[0].frame
        return HomePoint(x: frame.maxX - CameraScene.cornerInset, y: frame.minY + CameraScene.cornerInset)
    }

    /// Steps `film` a frame at a time through `plan` from one time up to, and
    /// with, another, with the robot at `robot` and `route` ahead of it
    /// throughout.
    private func run(_ film: inout AutoCleanFilm, from start: TimeInterval, to end: TimeInterval, robot: HomePoint,
                     route: [HomePoint], in plan: FloorPlan = .garage) {
        for tick in Int((start * 60).rounded())...Int((end * 60).rounded()) {
            film.advance(to: Double(tick) / 60, robot: robot, route: route, isOnTripHome: false, elapsed: frame,
                         reduceMotion: false, in: plan)
        }
    }

    @Test func aRouteBehindTheCarGetsNoCutToTheCornerThatLosesTheRobot() {
        // By where the robot is now, the farthest corner that sees it is the
        // one up the lane.
        #expect(CameraScene.farthestCornerSeeing(footOfLane, in: FloorPlan.garage.rooms[0], of: .garage) == topOfLane)
        let behindCar = HomePoint(x: 150, y: 380)
        let soon = footOfLane + (behindCar - footOfLane) * 0.8
        #expect(footOfLane.distance(to: soon) < AutoCleanFilm.lookAhead * HomeWorld.driveSpeed)
        #expect(!CameraScene.isRobotSeen(at: soon, from: topOfLane, in: .garage))
        var film = AutoCleanFilm()
        run(&film, from: 0, to: 6, robot: footOfLane, route: [behindCar])
        #expect(film.shot != .corner(room: .carBay, spot: topOfLane))
        // Another corner sees it all the way there.
        #expect(kind(film) == "corner")
    }

    @Test func aRouteThatStaysInSightGetsTheCut() {
        var film = AutoCleanFilm()
        run(&film, from: 0, to: 5.95, robot: footOfLane, route: [HomePoint(x: 250, y: 200)])
        #expect(film.shot == .follow)
        run(&film, from: 6, to: 6, robot: footOfLane, route: [HomePoint(x: 250, y: 200)])
        #expect(film.shot == .corner(room: .carBay, spot: topOfLane))
    }

    @Test func aCornerThatLosesTheRobotOnlyPartOfTheWayGetsNoCut() throws {
        // Up the side of the coffee table, in sight of the top left corner at
        // both ends and hidden from it by the table in between.
        let room = plan.rooms[0]
        let start = HomePoint(x: 200, y: 200), end = HomePoint(x: 200, y: 110)
        let farthest = try #require(CameraScene.farthestCornerSeeing(start, in: room, of: plan))
        #expect(CameraScene.isRobotSeen(at: end, from: farthest, in: plan))
        #expect(!CameraScene.isRobotSeen(at: HomePoint(x: 200, y: 155), from: farthest, in: plan))
        var film = AutoCleanFilm()
        run(&film, from: 0, to: 6, robot: start, route: [end], in: plan)
        #expect(kind(film) == "corner")
        #expect(film.shot != .corner(room: .livingRoom, spot: farthest))
    }

    @Test func aRouteEndingTooSoonHoldsTheFollowShotUntilALongerOneComes() {
        var film = AutoCleanFilm()
        run(&film, from: 0, to: 6.95, robot: rightOfCar, route: [HomePoint(x: 250, y: 211)])
        #expect(film.shot == .follow)
        // Just long enough, a second later.
        run(&film, from: 7, to: 7, robot: rightOfCar, route: [HomePoint(x: 250, y: 250), HomePoint(x: 250, y: 210)])
        let shot = film.shot
        #expect(shot == .corner(room: .carBay, spot: topOfLane))
        // It then runs its own full time, whatever the route does.
        run(&film, from: 7, to: 11.95, robot: rightOfCar, route: [])
        #expect(film.shot == shot)
        run(&film, from: 12, to: 12, robot: rightOfCar, route: [])
        #expect(film.shot == .eye)
    }

    @Test func afterFourMoreSecondsWithoutACornerTheEyeShotComes() {
        var film = AutoCleanFilm()
        run(&film, from: 0, to: 9.95, robot: rightOfCar, route: [])
        #expect(film.shot == .follow)
        run(&film, from: 10, to: 13.95, robot: rightOfCar, route: [])
        #expect(film.shot == .eye)
        run(&film, from: 14, to: 14, robot: rightOfCar, route: [])
        #expect(film.shot == .follow)
    }

    @Test func aRouteOutOfTheRoomGetsNoCut() {
        // Through the doorway to the storage.
        let route = [HomePoint(x: 400, y: 395)]
        var film = AutoCleanFilm()
        run(&film, from: 0, to: 9.95, robot: footOfLane, route: route)
        #expect(film.shot == .follow)
        run(&film, from: 10, to: 10, robot: footOfLane, route: route)
        #expect(film.shot == .eye)
    }

    @Test func aRobotNoCornerSeesGetsTheEyeShotAtOnceWhateverItsRoute() {
        let hidden = HomePoint(x: 120, y: 88)
        let route = [HomePoint(x: 300, y: 88)]
        var film = AutoCleanFilm()
        run(&film, from: 0, to: 5.95, robot: hidden, route: route, in: plan)
        #expect(film.shot == .follow)
        run(&film, from: 6, to: 6, robot: hidden, route: route, in: plan)
        #expect(film.shot == .eye)

        // Lost from sight while the follow shot is held, it gets a whole eye
        // shot from then on.
        film = AutoCleanFilm()
        run(&film, from: 0, to: 7.95, robot: livingRoom, route: [], in: plan)
        #expect(film.shot == .follow)
        run(&film, from: 8, to: 11.95, robot: hidden, route: [], in: plan)
        #expect(film.shot == .eye)
        run(&film, from: 12, to: 12, robot: hidden, route: [], in: plan)
        #expect(film.shot == .follow)
    }

    @Test func inTheAislesTheEyeShotComesAtOnceWhateverTheRoute() {
        let lane = HomePoint(x: 507, y: 135)
        var film = AutoCleanFilm()
        run(&film, from: 0, to: 6, robot: lane, route: [], in: .warehouse)
        #expect(film.shot == .eye)
    }

    /// Every corner shot of a whole clean lasts nearly as long as the film
    /// looks ahead, but for one the robot was sent another way during.
    @Test(arguments: Place.allCases)
    func throughAWholeAutoCleanNoCornerShotIsOverAsSoonAsItBegan(place: Place) {
        let world = HomeWorld(plan: place.plan)
        world.driveOff()
        world.setAutoCleaning(true)
        var film = AutoCleanFilm()
        var cornerShots = 0, frames = 0
        var routeAtCut: [HomePoint] = []
        for _ in 0..<(60 * 300) where !world.isDocked {
            world.tick(dt: frame)
            let before = film.shot
            let route = world.plannedRoute
            film.advance(to: world.timeAutoCleaning, robot: world.robotPosition, route: route,
                         isOnTripHome: world.isOnTripHome, elapsed: frame, reduceMotion: false, in: world.plan)
            if film.shot != before {
                if case .corner = before, routeAtCut.suffix(route.count) == route[...] {
                    #expect(Double(frames) * frame >= AutoCleanFilm.lookAhead - 0.1)
                }
                if case .corner = film.shot {
                    cornerShots += 1
                    routeAtCut = route
                }
                frames = 0
            }
            frames += 1
        }
        #expect(world.isDocked)
        #expect(cornerShots >= 1)
    }

    // MARK: - Glides and cuts

    @Test func itStartsWithTheGlideOutToTheFollowCamera() {
        var film = AutoCleanFilm()
        step(&film, to: nil)
        #expect(film.pose(robot: livingRoom, heading: 0, in: plan) == eyePose(livingRoom))
        #expect(!film.isRobotShowing)
        step(&film, to: frame)
        let camera = film.pose(robot: livingRoom, heading: 0, in: plan).position
        #expect(camera.y > CameraScene.cameraHeight && camera.y < CameraScene.followHeight)
        #expect(film.isRobotShowing)
        step(&film, to: 1, elapsed: 1)
        #expect(film.pose(robot: livingRoom, heading: 0, in: plan) == followPose(livingRoom))
    }

    /// Whether a body reaching `top` high is in the picture, and how high the
    /// camera is, for each frame of the glide out of the robot's eye or back.
    private func glide(out: Bool, bodyTop top: Double, robot: HomePoint) -> [(isShown: Bool, camera: Double)] {
        var film = AutoCleanFilm()
        step(&film, to: nil, robot: robot)
        if !out { step(&film, to: 0, robot: robot, elapsed: 1) }
        return (1...40).map { tick in
            step(&film, to: out ? Double(tick) * frame : nil, robot: robot)
            let camera = film.pose(robot: robot, heading: 0, in: plan).position.y
            return (film.isRobotShowing && CameraScene.isBodyShown(reachingTo: top, cameraHeight: camera), camera)
        }
    }

    /// On open floor, and with a wall close behind.
    @Test(arguments: [HomePoint(x: 180, y: 250), HomePoint(x: HomeWorld.robotRadius, y: 200)])
    func aTallBodyIsOutOfThePictureWhileTheCameraIsInsideIt(robot: HomePoint) {
        let top = 19.6
        let out = glide(out: true, bodyTop: top, robot: robot)
        let back = glide(out: false, bodyTop: top, robot: robot)
        for moment in out + back where moment.camera - top < CameraScene.nearReach {
            #expect(!moment.isShown, "shown with the camera at \(moment.camera)")
        }
        // It comes into the picture once on the way out and goes once on the
        // way back.
        #expect(out.first?.isShown == false && out.last?.isShown == true)
        #expect(back.first?.isShown == true && back.last?.isShown == false)
        for frames in [out, back] {
            #expect(zip(frames, frames.dropFirst()).filter { $0.isShown != $1.isShown }.count == 1)
        }
    }

    @Test(arguments: RobotCatalog.models.filter { $0.id <= 3 })
    func theFirstThreeRobotsShowFromTheFirstFrameOfTheGlide(model: RobotModel) {
        let top = CameraScene.robot(model.bodyShape, colour: .teal, at: .zero, heading: 0).map(\.top).max() ?? 0
        #expect(top == 12)
        #expect(glide(out: true, bodyTop: top, robot: livingRoom).allSatisfy { $0.isShown })
        // And until the camera is back in the eye.
        let back = glide(out: false, bodyTop: top, robot: livingRoom)
        #expect(back.filter { $0.camera > CameraScene.cameraHeight }.allSatisfy { $0.isShown })
        #expect(back.last?.isShown == false)
    }

    @Test func aCornerShotShowsATallBody() {
        let film = film(at: 7)
        #expect(kind(film) == "corner")
        let camera = film.pose(robot: livingRoom, heading: 0, in: plan).position
        #expect(film.isRobotShowing && CameraScene.isBodyShown(reachingTo: 19.6, cameraHeight: camera.y))
    }

    @Test func withReduceMotionTheFirstGlideIsACutAndTheShotsStillChange() {
        var film = AutoCleanFilm()
        step(&film, to: nil, reduceMotion: true)
        step(&film, to: 0, reduceMotion: true)
        #expect(film.pose(robot: livingRoom, heading: 0, in: plan) == followPose(livingRoom))
        step(&film, to: 6, reduceMotion: true)
        #expect(kind(film) == "corner")
        step(&film, to: 11, reduceMotion: true)
        #expect(kind(film) == "eye")
    }

    @Test func everyChangeOfShotIsACut() {
        var film = film(at: 5.9)
        #expect(film.pose(robot: livingRoom, heading: 0, in: plan) == followPose(livingRoom))
        #expect(film.isRobotShowing)
        step(&film, to: 6)
        #expect(film.pose(robot: livingRoom, heading: 0, in: plan).position.y == CameraScene.cornerHeight)
        #expect(film.isRobotShowing)
        step(&film, to: 11)
        #expect(film.pose(robot: livingRoom, heading: 0, in: plan) == eyePose(livingRoom))
        #expect(!film.isRobotShowing)
        step(&film, to: 15)
        #expect(film.pose(robot: livingRoom, heading: 0, in: plan) == followPose(livingRoom))
        #expect(film.isRobotShowing)
    }

    @Test(arguments: [7.0, 12])
    func turnedOffDuringTheCornerOrEyeShotItCutsToTheRobotsEye(time: TimeInterval) {
        var film = film(at: time)
        #expect(film.shot != .follow)
        step(&film, to: nil)
        #expect(film.shot == nil)
        #expect(film.pose(robot: livingRoom, heading: 0, in: plan) == eyePose(livingRoom))
        #expect(!film.isRobotShowing)
    }

    @Test func turnedOffDuringTheFollowShotItGlidesBack() {
        var film = film(at: 3)
        step(&film, to: nil)
        let camera = film.pose(robot: livingRoom, heading: 0, in: plan).position
        #expect(camera.y > CameraScene.cameraHeight && camera.y < CameraScene.followHeight)
        #expect(film.isRobotShowing)
        step(&film, to: nil, elapsed: CameraScene.glideDuration)
        #expect(film.pose(robot: livingRoom, heading: 0, in: plan) == eyePose(livingRoom))
        #expect(!film.isRobotShowing)
    }

    @Test func turnedOnAgainItStartsFromTheFollowCamera() {
        var film = film(at: 12)
        step(&film, to: nil)
        step(&film, to: 0)
        #expect(film.shot == .follow)
        step(&film, to: 5.9)
        #expect(film.shot == .follow)
        step(&film, to: 6)
        #expect(kind(film) == "corner")
    }

    /// A whole clean: every corner shot is of the room the robot is in, the
    /// shots only ever change in order or back to the follow camera, and the
    /// way home and the docking are seen from behind.
    ///
    /// The home is small enough that the robot is through a doorway before a
    /// corner shot is over, and in the warehouse it is always through one or
    /// behind something by then, so only the garage gets from a corner shot to
    /// the eye shot. In the aisles that follows straight on from the follow
    /// camera.
    @Test(arguments: Place.allCases)
    func aWholeAutoCleanKeepsToTheRoundAndEndsBehindTheRobot(place: Place) {
        let world = HomeWorld(plan: place.plan)
        world.driveOff()
        world.setAutoCleaning(true)
        var film = AutoCleanFilm()
        var changes: Set<String> = []
        for _ in 0..<(60 * 300) where !world.isDocked {
            world.tick(dt: frame)
            let before = kind(film)
            film.advance(to: world.timeAutoCleaning, robot: world.robotPosition, isOnTripHome: world.isOnTripHome,
                         elapsed: frame, reduceMotion: false, in: world.plan)
            if kind(film) != before { changes.insert("\(before)>\(kind(film))") }
            if case .corner(let room, _) = film.shot {
                #expect(world.plan.room(containing: world.robotPosition)?.kind == room)
                #expect(room != .aisles)
            }
            if world.isOnTripHome { #expect(film.shot == .follow) }
        }
        #expect(world.isDocked)
        let round: Set = ["off>follow", "follow>corner", "corner>eye", "corner>follow", "eye>follow", "follow>off"]
        #expect(changes.isSubset(of: place == .warehouse ? round.union(["follow>eye"]) : round))
        #expect(changes.isSuperset(of: ["off>follow", "follow>corner", "follow>off"]))
        switch place {
        case .home: #expect(changes.contains("corner>follow"))
        case .warehouse: #expect(changes.isSuperset(of: ["corner>follow", "eye>follow", "follow>eye"]))
        case .garage: #expect(changes.isSuperset(of: ["corner>eye", "eye>follow"]))
        }
        // The view then glides back into the robot's eye, as it does for any
        // clean.
        #expect(film.isRobotShowing)
    }
}

/// The robot's body, the view and the follow camera easing round the corners
/// auto clean turns all at once.
@MainActor
struct EasedMotionTests {

    /// One of the two eased headings, with what it must keep to.
    enum Turner: CaseIterable {
        case body, view

        func start(at heading: Double) -> EasedTurn {
            switch self {
            case .body: .body(heading: heading)
            case .view: .view(heading: heading)
            }
        }

        /// When a 90° corner is about 95% turned.
        var cornerTime: TimeInterval { self == .body ? 0.4 : 0.9 }
        /// The fastest it may turn, in degrees a second.
        var topSpeed: Double { self == .body ? 500 : 180 }
    }

    private static let frameRates = [60.0, 30]
    /// Every place with all its rooms open, and with only the first.
    private static let plans = Place.allCases.flatMap { place in
        [place.plan, place.plan.opening(only: [place.rooms[0]])]
    }

    /// On open floor, with the living room's bottom wall not far off.
    private let besideWall = HomePoint(x: 200, y: 300)
    /// Facing away from that wall, which is then close behind.
    private let awayFromWall = -Double.pi / 2

    private static func radians(_ degrees: Double) -> Double { degrees * .pi / 180 }

    /// The headings `turn` goes through on its way to `target`, one a frame,
    /// from where it is until it rests there.
    private func headings(of turn: EasedTurn, to target: Double, frameRate: Double) -> [Double] {
        var turn = turn
        var headings = [turn.heading]
        while headings.count < 1000, turn.heading != target || turn.speed != 0 {
            turn.turn(toward: target, elapsed: 1 / frameRate)
            headings.append(turn.heading)
        }
        return headings
    }

    // MARK: - One turn

    @Test(arguments: Turner.allCases, frameRates)
    func aCornerIsAboutTurnedInItsTime(turner: Turner, frameRate: Double) {
        func share(of degrees: Double, after time: TimeInterval) -> Double {
            let corner = Self.radians(degrees)
            let path = headings(of: turner.start(at: 0), to: corner, frameRate: frameRate)
            return path[min(Int((time * frameRate).rounded()), path.count - 1)] / corner
        }
        #expect((0.945...0.965).contains(share(of: 90, after: turner.cornerTime)))
        #expect((0.945...0.975).contains(share(of: 45, after: turner.cornerTime)))
        // The top speed holds a longer turn back, but by no more than the rest
        // of it takes at that speed.
        let extra = (175 - 90) / turner.topSpeed
        #expect(share(of: 175, after: turner.cornerTime) < 0.9)
        #expect(share(of: 175, after: turner.cornerTime + extra) > 0.95)
    }

    @Test(arguments: Turner.allCases, frameRates)
    func aTurnStartsAndStopsGentlyAndNeverOvershoots(turner: Turner, frameRate: Double) throws {
        for degrees in [45.0, 90, 175, -45, -90, -175] {
            let target = Self.radians(degrees)
            let path = headings(of: turner.start(at: 0), to: target, frameRate: frameRate)
            // It ends exactly there, and soon enough.
            #expect(path.last == target)
            #expect(Double(path.count) / frameRate < 3)
            let steps = zip(path, path.dropFirst()).map { ($1 - $0) * (target > 0 ? 1 : -1) }
            // Always on toward the target and never past it.
            #expect(steps.allSatisfy { $0 >= 0 })
            #expect(path.allSatisfy { abs($0) <= abs(target) })
            let fastest = try #require(steps.max())
            #expect(fastest * frameRate <= Self.radians(turner.topSpeed) + 1e-9)
            #expect(try #require(steps.first) < fastest)
            #expect(try #require(steps.last) < fastest / 100)
        }
    }

    @Test(arguments: Turner.allCases, frameRates)
    func aTurnGoesTheShortestWayAcrossTheBack(turner: Turner, frameRate: Double) {
        for (from, to) in [(170.0, -170.0), (-170, 170), (100, -120), (350, 10)] {
            let start = Self.radians(from), target = Self.radians(to)
            let gap = remainder(target - start, 2 * .pi)
            let path = headings(of: turner.start(at: start), to: target, frameRate: frameRate)
            #expect(path.last == target)
            // All but the last, which is put back on the target's own turn.
            for heading in path.dropLast() {
                let share = (heading - start) / gap
                #expect(share >= 0 && share <= 1, "from \(from)° to \(to)°")
            }
        }
    }

    // MARK: - One turn after another

    @Test(arguments: Turner.allCases, frameRates)
    func aNewTargetInMidTurnCarriesOnFromTheSpeedItHas(turner: Turner, frameRate: Double) {
        let frame = 1 / frameRate
        var turning = turner.start(at: 0)
        for _ in 0..<Int((turner.cornerTime / 3 * frameRate).rounded()) {
            turning.turn(toward: Self.radians(90), elapsed: frame)
        }
        let speed = turning.speed
        #expect(speed > Self.radians(turner.topSpeed) / 4)
        for degrees in [90.0, 180, 60, 0, -90] {
            var next = turning
            next.turn(toward: Self.radians(degrees), elapsed: frame)
            // The most the spring can pull in one frame, from as far off as it
            // ever pulls.
            let pull = min(abs(Self.radians(degrees) - turning.heading), 2 * turning.topSpeed / turning.quickness)
            let change = (turning.quickness * turning.quickness * pull + 2 * turning.quickness * speed) * frame
            #expect(abs(next.speed - speed) <= change)
            // The shorter the frame, the less it changes: nothing is sudden.
            var sliver = turning
            sliver.turn(toward: Self.radians(degrees), elapsed: 1e-6)
            #expect(abs(sliver.speed - speed) < 1e-3)
            #expect(abs(sliver.heading - turning.heading) < 1e-4)
        }
    }

    @Test(arguments: Turner.allCases, frameRates)
    func aSecondTurnTheSameWayRunsStraightOnFromTheFirst(turner: Turner, frameRate: Double) {
        let frame = 1 / frameRate
        let target = Self.radians(135)
        var turning = turner.start(at: 0)
        for _ in 0..<Int((turner.cornerTime / 2 * frameRate).rounded()) {
            turning.turn(toward: Self.radians(90), elapsed: frame)
        }
        let path = headings(of: turning, to: target, frameRate: frameRate)
        #expect(path.last == target)
        for (before, after) in zip(path, path.dropFirst()) {
            #expect(after >= before && after <= target)
            #expect((after - before) * frameRate <= Self.radians(turner.topSpeed) + 1e-9)
        }
    }

    @Test(arguments: Turner.allCases)
    func noTimePassingChangesNothing(turner: Turner) {
        var turning = turner.start(at: 0.3)
        turning.turn(toward: 2, elapsed: 0.1)
        let before = turning
        for elapsed in [0.0, -1] {
            turning.turn(toward: -2, elapsed: elapsed)
            #expect(turning == before)
        }

        var motion = EasedMotion(heading: 0)
        for isAutoCleaning in [true, false] {
            motion.advance(robot: besideWall, heading: awayFromWall, isAutoCleaning: isAutoCleaning, isBehindRobot: true,
                           elapsed: 0.1, in: .standard)
            let still = motion
            motion.advance(robot: besideWall, heading: awayFromWall, isAutoCleaning: isAutoCleaning, isBehindRobot: true,
                           elapsed: 0, in: .standard)
            #expect(motion.bodyHeading == still.bodyHeading)
            #expect(motion.viewHeading == still.viewHeading)
            #expect(motion.followBack == still.followBack)
        }
    }

    // MARK: - By hand

    @Test(arguments: frameRates)
    func byHandTheViewSwingsJustAsItDid(frameRate: Double) {
        let frame = 1 / frameRate
        var motion = EasedMotion(heading: 0)
        var swung = 0.0
        for tick in 0..<200 {
            let heading = tick < 80 ? 2.5 : -1.2
            motion.advance(robot: besideWall, heading: heading, isAutoCleaning: false, isBehindRobot: false,
                           elapsed: frame, in: .standard)
            swung = CameraScene.swung(from: swung, toward: heading, elapsed: frame)
            #expect(motion.viewHeading == swung)
            #expect(motion.followBack == nil)
        }
    }

    @Test(arguments: frameRates, [true, false])
    func takingOverInMidTurnGoesOnFromTheWayTheViewLooks(frameRate: Double, startsOnAuto: Bool) {
        let frame = 1 / frameRate
        var motion = EasedMotion(heading: 0)
        for tick in 0..<Int(frameRate * 4) {
            // Changes hands a quarter of a second into the turn.
            let isAutoCleaning = (Double(tick) * frame < 0.25) == startsOnAuto
            let before = motion.viewHeading
            motion.advance(robot: besideWall, heading: 2, isAutoCleaning: isAutoCleaning, isBehindRobot: true,
                           elapsed: frame, in: .standard)
            let fastest = isAutoCleaning ? Double.pi : CameraScene.swingRate
            #expect(motion.viewHeading >= before)
            #expect(motion.viewHeading - before <= fastest * frame + 1e-9)
        }
        #expect(motion.viewHeading == 2)
    }

    // MARK: - The follow camera's distance

    @Test(arguments: frameRates)
    func theFollowCameraComesInAsATurnBeginsAndMovesBackOutGently(frameRate: Double) throws {
        let frame = 1 / frameRate
        let plan = FloorPlan.standard
        // Behind a robot facing along the wall there is room; behind one
        // facing away from it there is little.
        let along = 0.0, away = awayFromWall
        let far = CameraScene.followBack(robot: besideWall, heading: along, in: plan)
        let near = CameraScene.followBack(robot: besideWall, heading: away, in: plan)
        #expect(far > near + 30)

        var motion = EasedMotion(heading: along)
        func step(toward heading: Double) throws -> Double {
            motion.advance(robot: besideWall, heading: heading, isAutoCleaning: true, isBehindRobot: true,
                           elapsed: frame, in: plan)
            return try #require(motion.followBack)
        }
        var back = try step(toward: along)
        #expect(back == far)

        // In at once, before the view has anything in its way.
        let first = try step(toward: away)
        #expect(first < far)
        #expect(CameraScene.followBack(robot: besideWall, heading: motion.viewHeading, in: plan) > first)
        back = first
        for _ in 0..<Int(frameRate * 3) {
            let next = try step(toward: away)
            #expect(next <= back + 0.001)
            back = next
        }
        #expect(abs(back - near) < 0.1)

        // Out again without a jump, and gently.
        var fastest = 0.0
        for tick in 0..<Int(frameRate * 4) {
            let next = try step(toward: along)
            if tick == 0 { #expect(next - back < 1) }
            #expect(next >= back - 0.001)
            fastest = max(fastest, (next - back) * frameRate)
            back = next
        }
        #expect(abs(back - far) < 0.5)
        #expect(fastest < 150)
    }

    @Test func aCutToTheFollowCameraStartsItWhereItBelongs() {
        let plan = FloorPlan.standard
        var motion = EasedMotion(heading: 0)
        for isBehindRobot in [true, false] {
            motion.advance(robot: besideWall, heading: 0, isAutoCleaning: true, isBehindRobot: isBehindRobot,
                           elapsed: 0.1, in: plan)
        }
        #expect(motion.followBack == nil)
        motion.advance(robot: besideWall, heading: awayFromWall, isAutoCleaning: true, isBehindRobot: true, elapsed: 0.1, in: plan)
        #expect(motion.followBack == CameraScene.leastFollowBack(robot: besideWall, turningFrom: motion.viewHeading,
                                                                 to: awayFromWall, in: plan))
    }

    @Test func theLeastRoomOnTheWayRoundCountsBothEndsAndTheMiddle() {
        let plan = FloorPlan.standard
        func back(_ heading: Double) -> Double { CameraScene.followBack(robot: besideWall, heading: heading, in: plan) }
        // From facing one way along the wall round to the other, by way of
        // facing away from it.
        let least = CameraScene.leastFollowBack(robot: besideWall, turningFrom: -0.1, to: 0.1 - .pi, in: plan)
        #expect(least <= back(awayFromWall) + 0.5)
        #expect(least < back(-0.1) && least < back(0.1 - .pi))
        #expect(CameraScene.leastFollowBack(robot: besideWall, turningFrom: 1, to: 1, in: plan) == back(1))
    }

    // MARK: - A whole auto clean

    @Test(arguments: plans, frameRates)
    func throughAWholeAutoCleanTheCameraStaysOutOfEverything(plan: FloorPlan, frameRate: Double) throws {
        let frame = 1 / frameRate
        let world = HomeWorld(plan: plan)
        world.driveOff()
        world.setAutoCleaning(true)
        var film = AutoCleanFilm()
        var motion = EasedMotion(heading: world.heading)
        let walls = plan.walls + plan.closedDoorways.map(\.span)
        let wallReach = CameraScene.wallThickness / 2 + CameraScene.nearReach
        var followFrames = 0
        var sharpestCorner = 0.0
        for _ in 0..<Int(frameRate * 300) where !world.isDocked {
            let headingBefore = world.heading, before = motion
            world.tick(dt: frame)
            film.advance(to: world.timeAutoCleaning, robot: world.robotPosition, isOnTripHome: world.isOnTripHome,
                         elapsed: frame, reduceMotion: false, in: plan)
            let isAutoCleaning = world.timeAutoCleaning != nil
            motion.advance(robot: world.robotPosition, heading: world.heading, isAutoCleaning: isAutoCleaning,
                           isBehindRobot: film.isBehindRobot, elapsed: frame, in: plan)
            sharpestCorner = max(sharpestCorner, abs(remainder(world.heading - headingBefore, 2 * .pi)))

            let bodyTurn = abs(remainder(motion.bodyHeading - before.bodyHeading, 2 * .pi))
            #expect(bodyTurn <= Self.radians(500) * frame + 1e-9)
            if isAutoCleaning {
                let viewTurn = abs(remainder(motion.viewHeading - before.viewHeading, 2 * .pi))
                #expect(viewTurn <= Self.radians(180) * frame + 1e-9)
            }

            guard film.isBehindRobot else { continue }
            followFrames += 1
            let back = try #require(motion.followBack)
            #expect(back > 0)
            #expect(back <= CameraScene.followBack(robot: world.robotPosition, heading: motion.viewHeading, in: plan))
            let camera = film.pose(robot: world.robotPosition, heading: motion.viewHeading, back: back, in: plan).position.onMap
            let toWall = walls.map { $0.closestPoint(to: camera).distance(to: camera) }.min() ?? .infinity
            #expect(toWall >= wallReach, "in a wall or a closed door at \(camera.x), \(camera.y)")
            let toFurniture = plan.furniture.map { $0.footprint.closestPoint(to: camera).distance(to: camera) }.min() ?? .infinity
            #expect(toFurniture >= CameraScene.nearReach - 1e-9, "in the furniture at \(camera.x), \(camera.y)")
        }
        #expect(world.isDocked)
        #expect(followFrames > 100)
        // The robot itself does turn corners all at once.
        #expect(sharpestCorner > Self.radians(500) * frame)
        // At rest on the dock, facing just as the dock does.
        #expect(motion.bodyHeading == plan.dockHeading)
    }
}
