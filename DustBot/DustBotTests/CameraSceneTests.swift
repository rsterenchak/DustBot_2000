//
//  CameraSceneTests.swift
//  DustBotTests
//

import Foundation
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
        for kind in [FurnitureKind.palletOfBoxes, .crateStack, .barrel] {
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
        #expect(!dock.isEmpty)
        #expect(dock.allSatisfy { $0.floorDistance(to: plan.dockPosition) == 0 })
        #expect(dock.allSatisfy { $0.top < CameraScene.cameraHeight - CameraScene.nearReach })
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
        let spill = try #require(plan.spills.first)
        let clusters = CameraScene.crumbClusters(for: HomeWorld(plan: plan).messes)
        let puddle = try #require(clusters.last).crumbs
        #expect(puddle.allSatisfy { $0.kind == .spill && $0.shape == .cylinder })
        #expect(clusters.dropLast().allSatisfy { $0.crumbs.allSatisfy { $0.kind == .crumb } })
        for solid in puddle {
            #expect(solid.bottom >= -tolerance && solid.top <= 1)
            #expect(solid.size.x == solid.size.z)
            #expect(solid.centre.onMap.distance(to: spill.centre) + solid.size.x / 2 <= spill.radius + tolerance)
        }
        // The puddle itself fills the spill.
        #expect(puddle.contains { $0.centre.onMap == spill.centre && $0.size.x == 2 * spill.radius
            && $0.colour == SceneColour(hex: CameraScene.spillHex) })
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
}
