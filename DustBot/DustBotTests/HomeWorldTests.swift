//
//  HomeWorldTests.swift
//  DustBotTests
//

import Foundation
import Testing
@testable import DustBot

@MainActor
struct HomeWorldTests {

    private let frame = 1.0 / 60

    /// Ticks the world `seconds` long in frame-sized steps.
    private func run(_ world: HomeWorld, for seconds: Double) {
        for _ in 0..<Int((seconds / frame).rounded()) {
            world.tick(dt: frame)
        }
    }

    /// Whether the straight line from `a` to `b` stays clear of walls and
    /// furniture all the way, checked every point along it.
    private func isClearPath(_ world: HomeWorld, from a: HomePoint, to b: HomePoint) -> Bool {
        let samples = max(1, Int(a.distance(to: b).rounded(.up)))
        return (0...samples).allSatisfy { i in
            !world.isBlocked(at: a + (b - a) * (Double(i) / Double(samples)))
        }
    }

    // MARK: - The home

    @Test func startsOnTheDockAgainstTheLivingRoomsLeftWall() {
        let world = HomeWorld()
        let living = world.plan.rooms.first { $0.kind == .livingRoom }!.frame

        #expect(world.isDocked)
        #expect(world.speed == 0)
        #expect(world.robotPosition == world.plan.dockPosition)
        #expect(living.contains(world.robotPosition))
        #expect(world.robotPosition.x < living.minX + 2 * HomeWorld.robotRadius)
        #expect(!world.isBlocked(at: world.plan.dockPosition))
    }

    @Test func hasThreeRoomsFurnitureAndMess() {
        let world = HomeWorld()
        #expect(Set(world.plan.rooms.map(\.kind)) == Set(Place.home.rooms))
        #expect(Set(world.plan.furniture.map(\.kind))
                == [.sofa, .coffeeTable, .plant, .kitchenCounter, .kitchenTable, .bed])
        #expect(world.messes.count == world.plan.messPositions.count)
        #expect(!world.messes.isEmpty)
        #expect(world.cleanedCells.isEmpty)
    }

    @Test func everyMessCanBeReachedFromTheDock() {
        let world = HomeWorld()
        for mess in world.messes {
            let points = world.route(to: mess.position)
            #expect(points != nil)
            #expect(points!.last!.distance(to: mess.position) <= HomeWorld.robotRadius)
        }
    }

    // MARK: - Closed rooms

    /// A home with only the living room open, as on a fresh install.
    private var livingRoomOnly: FloorPlan { FloorPlan.standard.opening(only: [.livingRoom]) }

    private func roomFrame(_ kind: RoomKind, in plan: FloorPlan) -> HomeRect {
        plan.rooms.first { $0.kind == kind }!.frame
    }

    @Test func withOnlyTheLivingRoomOpenEveryMessIsInTheLivingRoom() {
        let world = HomeWorld(plan: livingRoomOnly)
        let living = roomFrame(.livingRoom, in: world.plan)
        let standardInLiving = FloorPlan.standard.messPositions.filter(living.contains)

        #expect(world.plan.openRooms == [.livingRoom])
        #expect(!world.messes.isEmpty)
        #expect(world.messes.map(\.position) == standardInLiving)
        #expect(world.messes.allSatisfy { living.contains($0.position) })
    }

    @Test func aClosedRoomHasAClosedDoorInItsDoorway() {
        let plan = livingRoomOnly
        #expect(Set(plan.closedDoorways.map(\.room)) == [.kitchen, .bedroom])
        #expect(Set(plan.closedRooms.map(\.kind)) == [.kitchen, .bedroom])
        #expect(FloorPlan.standard.closedDoorways.isEmpty)
        #expect(FloorPlan.standard.closedRooms.isEmpty)
    }

    @Test func everyMessLiesInAnOpenRoom() {
        for open in [Set<RoomKind>([.livingRoom]), [.livingRoom, .kitchen], [.livingRoom, .bedroom]] {
            let plan = FloorPlan.standard.opening(only: open)
            for spot in plan.messPositions {
                let room = try! #require(plan.room(containing: spot))
                #expect(open.contains(room.kind), "mess at \(spot.x), \(spot.y) is in a closed room")
            }
            let expected = FloorPlan.standard.messPositions.filter {
                open.contains(FloorPlan.standard.room(containing: $0)!.kind)
            }
            #expect(plan.messPositions == expected)
        }
    }

    @Test(arguments: [false, true])
    func aRobotDrivenAtAClosedKitchenDoorwayNeverCrossesIt(steering: Bool) {
        let world = HomeWorld(plan: livingRoomOnly)
        let kitchen = roomFrame(.kitchen, in: world.plan)
        // Straight at the middle of the kitchen doorway.
        world.place(at: HomePoint(x: 240, y: 83), heading: 0)
        if steering { world.turn(0) }

        for _ in 0..<(60 * 20) {
            world.tick(dt: frame)
            #expect(world.robotPosition.x <= 300 - HomeWorld.robotRadius + 1e-9)
            #expect(!kitchen.contains(world.robotPosition))
        }
        #expect(world.bumpCount > 0)
    }

    @Test func aClosedDoorIsBumpedLikeAWall() {
        let world = HomeWorld(plan: livingRoomOnly)
        world.place(at: HomePoint(x: 270, y: 83), heading: 0)
        for _ in 0..<60 where world.bumpCount == 0 {
            world.tick(dt: frame)
        }
        #expect(world.bumpCount == 1)
        #expect(!world.isDocked)
        // Turned away from the door, as from a wall, and kept going.
        #expect(HomePoint(angle: world.heading).x < 0)
        #expect(world.robotPosition.x <= 300 - HomeWorld.robotRadius + 1e-9)
        #expect(world.isBlocked(at: HomePoint(x: 300, y: 83)))
        #expect(world.isBlocked(at: HomePoint(x: 290, y: 83)))
    }

    @Test func theFloorOfAClosedRoomIsBlocked() {
        let world = HomeWorld(plan: livingRoomOnly)
        #expect(world.isBlocked(at: HomePoint(x: 420, y: 100)))
        #expect(world.isBlocked(at: HomePoint(x: 380, y: 260)))
        #expect(!HomeWorld().isBlocked(at: HomePoint(x: 420, y: 100)))
    }

    @Test(arguments: [HomePoint(x: 450, y: 70), HomePoint(x: 420, y: 100), HomePoint(x: 380, y: 260), HomePoint(x: 520, y: 300)])
    func noRouteLeadsIntoAClosedRoom(target: HomePoint) {
        let world = HomeWorld(plan: livingRoomOnly)
        let living = roomFrame(.livingRoom, in: world.plan)
        world.place(at: HomePoint(x: 150, y: 250), heading: 0)

        let points = try! #require(world.route(to: target))
        #expect(points.allSatisfy { living.contains($0) && !world.isBlocked(at: $0) })

        // Driving the route keeps the robot in the living room the whole way.
        #expect(world.go(to: target))
        for _ in 0..<(60 * 20) {
            world.tick(dt: frame)
            #expect(living.contains(world.robotPosition))
        }
    }

    @Test func theTripHomeNeverEntersAClosedRoom() {
        let world = HomeWorld(plan: livingRoomOnly)
        let living = roomFrame(.livingRoom, in: world.plan)
        world.place(at: HomePoint(x: 270, y: 83), heading: 0)
        #expect(world.sendHome())
        for _ in 0..<(60 * 30) where !world.isDocked {
            world.tick(dt: frame)
            #expect(living.contains(world.robotPosition))
        }
        #expect(world.isDocked)
    }

    @Test func withTheKitchenOpenTheRobotPassesThatDoorway() {
        let world = HomeWorld(plan: FloorPlan.standard.opening(only: [.livingRoom, .kitchen]))
        let kitchen = roomFrame(.kitchen, in: world.plan)
        world.place(at: HomePoint(x: 240, y: 83), heading: 0)

        var entered = false
        for _ in 0..<(60 * 4) where !entered {
            world.tick(dt: frame)
            entered = kitchen.contains(world.robotPosition) && world.robotPosition.x > 300 + HomeWorld.robotRadius
        }
        #expect(entered)
        #expect(world.messes.contains { kitchen.contains($0.position) })
        // The bedroom is still shut.
        #expect(world.isBlocked(at: HomePoint(x: 300, y: 253)))
    }

    @Test func withAllRoomsOpenThePlanIsTheStandardHome() {
        #expect(FloorPlan.standard.opening(only: Set(RoomKind.allCases)) == FloorPlan.standard)
        #expect(FloorPlan.standard.opening(only: [.livingRoom]) != FloorPlan.standard)
    }

    // MARK: - The warehouse

    /// The warehouse as it is once the loading bay is earned.
    private var loadingBayOnly: FloorPlan { FloorPlan.warehouse.opening(only: [.loadingBay]) }

    @Test func theStandardHomeIsUnchanged() {
        let plan = FloorPlan.standard
        #expect(plan.place == .home)
        #expect(plan.size == HomePoint(x: 564, y: 346))
        #expect(plan.rooms == [
            HomeRoom(kind: .livingRoom, frame: HomeRect(x: 0, y: 0, width: 300, height: 346)),
            HomeRoom(kind: .kitchen, frame: HomeRect(x: 300, y: 0, width: 264, height: 158)),
            HomeRoom(kind: .bedroom, frame: HomeRect(x: 300, y: 158, width: 264, height: 188)),
        ])
        #expect(plan.walls.count == 8)
        #expect(plan.doorways.map(\.room) == [.kitchen, .bedroom])
        #expect(plan.doorways.map(\.span) == [
            HomeWall(start: HomePoint(x: 300, y: 58), end: HomePoint(x: 300, y: 108)),
            HomeWall(start: HomePoint(x: 300, y: 228), end: HomePoint(x: 300, y: 278)),
        ])
        #expect(plan.openRooms == [.livingRoom, .kitchen, .bedroom])
        #expect(plan.furniture == [
            Furniture(kind: .sofa, footprint: HomeRect(x: 36, y: 14, width: 170, height: 56)),
            Furniture(kind: .coffeeTable, footprint: HomeRect(x: 66, y: 108, width: 110, height: 60)),
            Furniture(kind: .plant, footprint: HomeRect(x: 240, y: 22, width: 36, height: 36)),
            Furniture(kind: .kitchenCounter, footprint: HomeRect(x: 326, y: 8, width: 228, height: 40)),
            Furniture(kind: .kitchenTable, footprint: HomeRect(x: 476, y: 78, width: 52, height: 52)),
            Furniture(kind: .bed, footprint: HomeRect(x: 436, y: 198, width: 118, height: 130)),
        ])
        #expect(plan.dockPosition == HomePoint(x: 24, y: 301))
        #expect(plan.dockHeading == 0)
        #expect(plan.parcelPosition == HomePoint(x: 20, y: 256))
        #expect(plan.messPositions.count == 14)
        #expect(plan.messPositions.first == HomePoint(x: 196, y: 90))
        #expect(plan.messPositions.last == HomePoint(x: 516, y: 182))
        #expect(plan.spills.isEmpty)
    }

    @Test func theWarehouseIsLaidOutAsThreeZones() {
        let plan = FloorPlan.warehouse
        #expect(plan.place == .warehouse)
        #expect(plan.size == HomePoint(x: 880, y: 520))
        #expect(plan.rooms == [
            HomeRoom(kind: .loadingBay, frame: HomeRect(x: 0, y: 0, width: 300, height: 520)),
            HomeRoom(kind: .aisles, frame: HomeRect(x: 300, y: 0, width: 580, height: 270)),
            HomeRoom(kind: .racking, frame: HomeRect(x: 300, y: 270, width: 580, height: 250)),
        ])
        #expect(plan.doorways.map(\.room) == [.aisles, .racking])
        #expect(plan.doorways.map(\.span) == [
            HomeWall(start: HomePoint(x: 300, y: 100), end: HomePoint(x: 300, y: 170)),
            HomeWall(start: HomePoint(x: 300, y: 360), end: HomePoint(x: 300, y: 430)),
        ])
        #expect(Set(plan.furniture.map(\.kind)) == [.palletOfBoxes, .crateStack, .barrel, .shelfUnit, .forklift])
        #expect(plan.furniture.count == 15)
        #expect(plan.furniture.filter { $0.kind == .shelfUnit }.map(\.footprint) == [
            HomeRect(x: 410, y: 0, width: 44, height: 190),
            HomeRect(x: 560, y: 80, width: 44, height: 190),
            HomeRect(x: 710, y: 0, width: 44, height: 190),
            HomeRect(x: 350, y: 270, width: 280, height: 44),
            HomeRect(x: 836, y: 310, width: 44, height: 190),
        ])
        let racking = roomFrame(.racking, in: plan)
        #expect(plan.furniture.filter { $0.kind != .shelfUnit && racking.contains($0.footprint.center) } == [
            Furniture(kind: .forklift, footprint: HomeRect(x: 556, y: 372, width: 104, height: 56)),
            Furniture(kind: .palletOfBoxes, footprint: HomeRect(x: 380, y: 448, width: 90, height: 60)),
            Furniture(kind: .barrel, footprint: HomeRect(x: 750, y: 456, width: 40, height: 40)),
            Furniture(kind: .barrel, footprint: HomeRect(x: 704, y: 464, width: 40, height: 40)),
        ])
        #expect(plan.dockPosition == HomePoint(x: 24, y: 470))
        #expect(plan.dockHeading == 0)
        #expect(plan.parcelPosition == HomePoint(x: 20, y: 425))
        #expect(plan.messPositions.count == 38)
        #expect(plan.spills == [Spill(centre: HomePoint(x: 110, y: 320), radius: 34),
                                Spill(centre: HomePoint(x: 740, y: 396), radius: 28)])
        #expect(Place.warehouse.plan == plan)
        #expect(Place.home.plan == FloorPlan.standard)
        #expect(RoomKind.allCases.allSatisfy { $0.place.rooms.contains($0) })
    }

    @Test func withOnlyTheLoadingBayOpenTheOtherZonesAreShutAndEveryMessIsInTheBay() {
        let plan = loadingBayOnly
        let bay = roomFrame(.loadingBay, in: plan)
        #expect(Set(plan.closedDoorways.map(\.room)) == [.aisles, .racking])
        #expect(Set(plan.closedRooms.map(\.kind)) == [.aisles, .racking])
        #expect(plan.messPositions == Array(FloorPlan.warehouse.messPositions.prefix(9)))
        #expect(plan.messPositions.allSatisfy(bay.contains))
        let world = HomeWorld(plan: plan)
        #expect(world.isBlocked(at: HomePoint(x: 300, y: 135)))
        #expect(world.isBlocked(at: HomePoint(x: 300, y: 395)))
        #expect(world.isBlocked(at: HomePoint(x: 600, y: 150)))
    }

    @Test func theRobotDrivesFromTheDockToEveryLoadingBayMessAndHomeAgain() {
        let plan = loadingBayOnly
        let bay = roomFrame(.loadingBay, in: plan)
        #expect(!HomeWorld(plan: plan).isBlocked(at: plan.dockPosition))
        for (index, spot) in plan.messPositions.enumerated() {
            let world = HomeWorld(plan: plan)
            world.driveOff()
            #expect(world.go(to: spot), "no route to the mess at \(spot.x), \(spot.y)")
            for _ in 0..<(60 * 30) where world.messes.contains(where: { $0.id == index }) {
                world.tick(dt: frame)
                #expect(bay.contains(world.robotPosition))
            }
            #expect(!world.messes.contains { $0.id == index }, "the mess at \(spot.x), \(spot.y) was never caught")

            #expect(world.sendHome(), "no way home from the mess at \(spot.x), \(spot.y)")
            for _ in 0..<(60 * 30) where !world.isDocked {
                world.tick(dt: frame)
                #expect(bay.contains(world.robotPosition))
            }
            #expect(world.isDocked, "the robot never got home from the mess at \(spot.x), \(spot.y)")
        }
    }

    /// An upright rectangle as a `HomeRect`, including a wall's line as one
    /// with no width.
    private func rect(_ wall: HomeWall) -> HomeRect {
        HomeRect(x: min(wall.start.x, wall.end.x), y: min(wall.start.y, wall.end.y),
                 width: abs(wall.end.x - wall.start.x), height: abs(wall.end.y - wall.start.y))
    }

    /// The gap between two upright rectangles, 0 when they touch or overlap.
    private func gap(_ a: HomeRect, _ b: HomeRect) -> Double {
        let dx = max(0, a.minX - b.maxX, b.minX - a.maxX)
        let dy = max(0, a.minY - b.maxY, b.minY - a.maxY)
        return (dx * dx + dy * dy).squareRoot()
    }

    @Test(arguments: Place.allCases)
    func noFurnitureOverlapsAWallADoorwayTheDockOrTheParcelSpot(place: Place) {
        let plan = place.plan
        // The dock as the Map view draws it, behind where the robot parks.
        let dock = HomeRect(x: plan.dockPosition.x - 16, y: plan.dockPosition.y - 23, width: 22, height: 46)
        let side = CameraScene.parcelSide
        let parcel = HomeRect(x: plan.parcelPosition.x - side / 2, y: plan.parcelPosition.y - side / 2,
                              width: side, height: side)
        for piece in plan.furniture {
            let f = piece.footprint
            let touched = (plan.walls + plan.doorways.map(\.span)).map(rect).filter { gap(f, $0) == 0 }
            if [.shelfUnit, .workbench, .toolChest, .bikes, .paintTins].contains(piece.kind) {
                // These stand with one side right against a wall, and reach no
                // further.
                #expect(touched.count == 1, "\(piece.kind) at \(f.x), \(f.y) touches \(touched.count) walls")
                for wall in touched {
                    #expect((wall.height == 0 && (wall.minY == f.minY || wall.minY == f.maxY))
                            || (wall.width == 0 && (wall.minX == f.minX || wall.minX == f.maxX)),
                            "\(piece.kind) at \(f.x), \(f.y) runs through a wall")
                }
            } else {
                #expect(touched.isEmpty, "\(piece.kind) at \(f.x), \(f.y) touches a wall or doorway")
            }
            #expect(gap(f, dock) > 0, "\(piece.kind) at \(f.x), \(f.y) touches the dock")
            #expect(gap(f, parcel) > 0, "\(piece.kind) at \(f.x), \(f.y) touches the parcel spot")
            // The robot sitting on its dock clears it too.
            #expect(f.closestPoint(to: plan.dockPosition).distance(to: plan.dockPosition) >= HomeWorld.robotRadius)
        }
    }

    @Test func everyGapTheRobotPassesInTheLoadingBayIsAtLeast36Wide() {
        let plan = loadingBayOnly
        let pieces = plan.furniture.map(\.footprint)
        let barriers = (plan.walls + plan.closedDoorways.map(\.span)).map(rect)
        // A gap narrower than the robot is no way through at all; any wider
        // must leave it room to spare.
        let robot = 2 * HomeWorld.robotRadius
        for (i, piece) in pieces.enumerated() {
            for other in pieces[(i + 1)...] + barriers {
                let width = gap(piece, other)
                #expect(width < robot || width >= 36,
                        "a gap of \(width) by the piece at \(piece.x), \(piece.y) is a squeeze")
            }
        }
    }

    // MARK: - Fixed speed

    @Test(arguments: [0.2, 0.5, 1.0, 3.0])
    func drivesAtTheSameSpeedHoweverFarTheStickIsPushed(push: Double) {
        let world = HomeWorld()
        let start = HomePoint(x: 100, y: 250)
        world.place(at: start, heading: .pi)

        world.steer(HomePoint(x: push, y: 0))
        run(world, for: 1)

        #expect(world.speed == HomeWorld.driveSpeed)
        #expect(abs(world.robotPosition.distance(to: start) - HomeWorld.driveSpeed) < 0.01)
        #expect(abs(world.robotPosition.y - start.y) < 0.01)
        #expect(world.robotPosition.x > start.x)
    }

    @Test func aStickInsideTheDeadZoneKeepsTheRobotGoingTheWayItWas() {
        let world = HomeWorld()
        world.place(at: HomePoint(x: 100, y: 250), heading: 0)
        world.steer(HomePoint(x: 0, y: -1))
        world.steer(HomePoint(x: 0.01, y: 0.02))

        #expect(abs(world.heading - (-Double.pi / 2)) < 1e-9)
        run(world, for: 0.5)
        #expect(world.speed == HomeWorld.driveSpeed)
        #expect(world.robotPosition.y < 250)
    }

    @Test func aLongFrameMovesTheSameDistanceAsManyShortOnes() {
        let world = HomeWorld()
        let start = HomePoint(x: 100, y: 250)
        world.place(at: start, heading: 0)
        world.tick(dt: 0.5)
        #expect(abs(world.robotPosition.x - (start.x + HomeWorld.driveSpeed * 0.5)) < 0.01)
    }

    // MARK: - Turning with the Camera view's stick

    @Test func aPositiveTurnRaisesTheHeadingAtTheTurnRate() {
        let world = HomeWorld()
        world.place(at: HomePoint(x: 100, y: 250), heading: 0)
        world.turn(1)
        run(world, for: 0.5)

        #expect(world.bumpCount == 0)
        #expect(abs(world.heading - HomeWorld.turnRate * 0.5) < 1e-6)
        // About 110° a second.
        #expect(abs(HomeWorld.turnRate * 180 / .pi - 110) < 1e-9)
    }

    @Test func aPositiveTurnIsTheRobotsRightAsTheCameraSeesIt() {
        let world = HomeWorld()
        world.place(at: HomePoint(x: 100, y: 250), heading: 0)
        let right = CameraScene.cameraPose(robot: world.robotPosition, heading: world.heading).right
        world.turn(1)
        run(world, for: 0.2)

        let ahead = HomePoint(angle: world.heading)
        #expect(ahead.x * right.x + ahead.y * right.z > 0)
    }

    @Test func aNegativeTurnLowersTheHeading() {
        let world = HomeWorld()
        world.place(at: HomePoint(x: 100, y: 250), heading: 0)
        world.turn(-1)
        run(world, for: 0.5)

        #expect(world.bumpCount == 0)
        #expect(abs(world.heading + HomeWorld.turnRate * 0.5) < 1e-6)
    }

    @Test func aGentlerTurnTurnsMoreSlowly() {
        let world = HomeWorld()
        world.place(at: HomePoint(x: 100, y: 250), heading: 0)
        world.turn(0.5)
        run(world, for: 0.5)

        #expect(abs(world.heading - HomeWorld.turnRate * 0.25) < 1e-6)
    }

    @Test func aTurnIsHeldUntilChangedAndZeroDrivesStraightOn() {
        let world = HomeWorld()
        world.place(at: HomePoint(x: 100, y: 250), heading: 0)
        world.turn(1)
        run(world, for: 0.25)
        world.turn(0)
        let heading = world.heading
        let start = world.robotPosition
        run(world, for: 0.5)

        #expect(world.heading == heading)
        let travelled = world.robotPosition - start
        #expect(abs(travelled.angle - heading) < 1e-6)
    }

    @Test func turningNeverChangesTheSpeed() {
        let world = HomeWorld()
        let start = HomePoint(x: 100, y: 250)
        world.place(at: start, heading: 0)
        world.turn(1)
        world.tick(dt: frame)

        #expect(world.speed == HomeWorld.driveSpeed)
        #expect(abs(world.robotPosition.distance(to: start) - HomeWorld.driveSpeed * frame) < 0.01)
    }

    @Test func aTurnIsHeldToAFullTurn() {
        let world = HomeWorld()
        world.place(at: HomePoint(x: 100, y: 250), heading: 0)
        world.turn(3)
        #expect(world.turnAmount == 1)
        world.turn(-3)
        #expect(world.turnAmount == -1)
    }

    @Test func turningDoesNothingWhileDocked() {
        let world = HomeWorld()
        world.turn(1)
        run(world, for: 0.5)

        #expect(world.isDocked)
        #expect(world.turnAmount == 0)
        #expect(world.heading == world.plan.dockHeading)
        #expect(world.robotPosition == world.plan.dockPosition)
    }

    @Test func takingTheStickDuringARouteDrivesFreely() {
        let world = HomeWorld()
        world.place(at: HomePoint(x: 100, y: 250), heading: 0)
        #expect(world.go(to: HomePoint(x: 420, y: 100)))
        world.turn(0)
        #expect(world.driving == .free)
        #expect(world.plannedRoute.isEmpty)
    }

    @Test func takingTheStickDuringATripHomeDrivesFreely() {
        let world = HomeWorld()
        world.place(at: HomePoint(x: 200, y: 250), heading: 0)
        #expect(world.sendHome())
        world.turn(-0.4)
        #expect(world.driving == .free)
        run(world, for: 1)
        #expect(!world.isDocked)
    }

    @Test func sendingHomeAfterTurningDocksAndForgetsTheTurn() {
        let world = HomeWorld()
        world.place(at: HomePoint(x: 200, y: 250), heading: 0)
        world.turn(1)
        run(world, for: 0.3)
        #expect(world.sendHome())
        #expect(world.turnAmount == 0)
        run(world, for: 20)

        #expect(world.isDocked)
        #expect(world.robotPosition == world.plan.dockPosition)
    }

    @Test func aRouteToATappedSpotForgetsTheTurn() {
        let world = HomeWorld()
        world.place(at: HomePoint(x: 100, y: 250), heading: 0)
        world.turn(1)
        #expect(world.go(to: HomePoint(x: 200, y: 250)))
        #expect(world.turnAmount == 0)
        run(world, for: 4)
        // Arrived and driving freely again, straight rather than in circles.
        #expect(world.driving == .free)
        let heading = world.heading
        let bumps = world.bumpCount
        run(world, for: 0.1)
        if world.bumpCount == bumps { #expect(world.heading == heading) }
    }

    // MARK: - Bump and turn

    @Test func bumpingAWallTurnsTheRobotAwayAndItKeepsGoing() {
        let world = HomeWorld()
        // Heading straight at the living room's left wall.
        world.place(at: HomePoint(x: 60, y: 220), heading: .pi)
        world.steer(HomePoint(x: -1, y: 0))

        var positions: [HomePoint] = []
        for _ in 0..<600 {
            world.tick(dt: frame)
            positions.append(world.robotPosition)
            #expect(world.speed == HomeWorld.driveSpeed)
            #expect(!world.isBlocked(at: world.robotPosition))
        }

        #expect(world.bumpCount > 0)
        // It never stood still: every frame moved it.
        for (a, b) in zip(positions, positions.dropFirst()) {
            #expect(a.distance(to: b) > 0.5)
        }
        // After the bump it is heading away from the wall.
        #expect(world.robotPosition.x > positions.map(\.x).min()!)
    }

    @Test func bumpingFurnitureTurnsTheRobotAwayAndItKeepsGoing() {
        let world = HomeWorld()
        let table = world.plan.furniture.first { $0.kind == .coffeeTable }!.footprint
        // Below the coffee table, driving straight up into it.
        world.place(at: HomePoint(x: table.center.x, y: table.maxY + 40), heading: -.pi / 2)

        run(world, for: 2)

        #expect(world.bumpCount > 0)
        #expect(world.speed == HomeWorld.driveSpeed)
        #expect(!world.isBlocked(at: world.robotPosition))
        #expect(world.robotPosition.y > table.maxY)
    }

    @Test func aLongFreeDriveNeverStopsAndNeverEntersAWallOrFurniture() {
        let world = HomeWorld()
        world.driveOff()
        var last = world.robotPosition
        for _ in 0..<(60 * 60) {
            world.tick(dt: frame)
            #expect(!world.isBlocked(at: world.robotPosition))
            #expect(world.robotPosition != last)
            last = world.robotPosition
        }
        #expect(world.bumpCount > 0)
    }

    // MARK: - Running along walls while steered

    /// The heading's direction as a unit vector, whatever its winding.
    private func direction(_ world: HomeWorld) -> HomePoint { HomePoint(angle: world.heading) }

    @Test func holdingTheStickMarksThePlayerAsSteeringEvenStraightUp() {
        let world = HomeWorld()
        world.place(at: HomePoint(x: 100, y: 250), heading: 0)
        #expect(!world.isSteering)
        world.turn(0)
        #expect(world.isSteering)
        world.letGo()
        #expect(!world.isSteering)
        #expect(world.turnAmount == 0)
    }

    @Test func lettingGoClearsTheTurn() {
        let world = HomeWorld()
        world.place(at: HomePoint(x: 100, y: 250), heading: 0)
        world.turn(0.7)
        world.letGo()
        let heading = world.heading
        run(world, for: 0.5)
        #expect(world.heading == heading)
    }

    @Test func theMapStickATappedSpotAndTheHomeButtonEndSteering() {
        let world = HomeWorld()
        world.place(at: HomePoint(x: 100, y: 250), heading: 0)

        world.turn(0.3)
        world.steer(HomePoint(x: 0, y: 1))
        #expect(!world.isSteering)

        world.turn(0.3)
        #expect(world.go(to: HomePoint(x: 200, y: 250)))
        #expect(!world.isSteering)

        world.turn(0.3)
        #expect(world.sendHome())
        #expect(!world.isSteering)
    }

    @Test func holdingTheStickIntoAWallCountsOneFreshBumpNotOnePerStep() {
        let world = HomeWorld()
        // Up and to the left, toward the living room's left wall, with the
        // stick held hard left so the robot keeps pressing into it.
        world.place(at: HomePoint(x: 30, y: 280), heading: -3 * .pi / 4)
        world.turn(-1)
        run(world, for: 1.5)

        #expect(world.bumpCount > 10)
        #expect(world.freshBumpCount == 1)
    }

    @Test func everyBumpWithTheStickAloneIsFresh() {
        let world = HomeWorld()
        world.driveOff()
        run(world, for: 60)
        #expect(world.bumpCount > 0)
        #expect(world.freshBumpCount == world.bumpCount)
    }

    @Test func steeredDiagonallyIntoAWallItRunsAlongItTheWayItWasGoing() {
        let world = HomeWorld()
        // Up and to the left, toward the living room's left wall.
        world.place(at: HomePoint(x: 80, y: 280), heading: -3 * .pi / 4)
        world.turn(0)
        run(world, for: 2.5)

        #expect(world.bumpCount > 0)
        // Parallel to the wall, still going up rather than back down.
        #expect(abs(direction(world).x) < 1e-9)
        #expect(direction(world).y < -0.999)
        // Against the wall, never in it.
        #expect(world.robotPosition.x >= HomeWorld.robotRadius)
        #expect(world.robotPosition.x < HomeWorld.robotRadius + 2)
        #expect(!world.isBlocked(at: world.robotPosition))

        // And it keeps advancing along it, the same distance from it.
        let start = world.robotPosition
        run(world, for: 1)
        #expect(abs(world.robotPosition.x - start.x) < 1e-9)
        #expect(start.y - world.robotPosition.y > HomeWorld.driveSpeed - 0.01)
    }

    @Test func runningAlongAWallMovesTheSameDistanceEveryTick() {
        let world = HomeWorld()
        world.place(at: HomePoint(x: 80, y: 280), heading: -3 * .pi / 4)
        world.turn(0)
        var last = world.robotPosition
        for _ in 0..<Int(3.5 / frame) {
            world.tick(dt: frame)
            #expect(abs(world.robotPosition.distance(to: last) - HomeWorld.driveSpeed * frame) < 1e-6)
            #expect(world.speed == HomeWorld.driveSpeed)
            last = world.robotPosition
        }
        #expect(world.bumpCount > 0)
    }

    @Test func headOnWithTheStickStraightItTurnsRight() {
        let world = HomeWorld()
        // One step from the living room's left wall, facing straight at it.
        world.place(at: HomePoint(x: HomeWorld.robotRadius + 0.5, y: 220), heading: .pi)
        world.turn(0)
        world.tick(dt: frame)

        #expect(world.bumpCount == 1)
        // Facing the left wall, the robot's right is up the map.
        #expect(direction(world).y < -0.999)
        #expect(world.robotPosition.y < 220)
    }

    @Test(arguments: [0.3, 1.0])
    func headOnWithTheStickLeaningRightItTurnsRight(lean: Double) {
        let world = HomeWorld()
        world.place(at: HomePoint(x: HomeWorld.robotRadius + 0.5, y: 220), heading: .pi)
        world.turn(lean)
        world.tick(dt: frame)

        #expect(world.bumpCount == 1)
        #expect(direction(world).y < -0.999)
        #expect(world.robotPosition.y < 220)
    }

    @Test(arguments: [0.3, 1.0])
    func headOnWithTheStickLeaningLeftItTurnsLeft(lean: Double) {
        let world = HomeWorld()
        world.place(at: HomePoint(x: HomeWorld.robotRadius + 0.5, y: 220), heading: .pi)
        world.turn(-lean)
        world.tick(dt: frame)

        #expect(world.bumpCount == 1)
        #expect(direction(world).y > 0.999)
        #expect(world.robotPosition.y > 220)
    }

    @Test func steeringIntoTheWallKeepsItRunningAlongTheWall() {
        let world = HomeWorld()
        world.place(at: HomePoint(x: 80, y: 280), heading: -3 * .pi / 4)
        world.turn(0)
        run(world, for: 2)
        // Going up the left wall, the wall is on the robot's left.
        world.turn(-0.5)
        let start = world.robotPosition
        run(world, for: 1)

        #expect(world.robotPosition.x < HomeWorld.robotRadius + 2)
        #expect(start.y - world.robotPosition.y > HomeWorld.driveSpeed * 0.9)
        #expect(!world.isBlocked(at: world.robotPosition))
    }

    @Test func steeringAwayLeavesTheWallAtOnce() {
        let world = HomeWorld()
        world.place(at: HomePoint(x: 80, y: 280), heading: -3 * .pi / 4)
        world.turn(0)
        run(world, for: 2)
        let x = world.robotPosition.x
        let bumps = world.bumpCount
        world.turn(1)
        world.tick(dt: frame)

        #expect(world.robotPosition.x > x)
        #expect(world.bumpCount == bumps)
    }

    @Test(arguments: [-0.5, 0.0, 0.5])
    func aCornerDoesNotTrapTheRobotWhileSteered(lean: Double) {
        let world = HomeWorld()
        // Straight at the living room's bottom-left corner.
        world.place(at: HomePoint(x: 60, y: 286), heading: 3 * .pi / 4)
        world.turn(lean)
        var last = world.robotPosition
        for _ in 0..<Int(5 / frame) {
            world.tick(dt: frame)
            #expect(!world.isBlocked(at: world.robotPosition))
            #expect(world.robotPosition.distance(to: last) > 0.5)
            last = world.robotPosition
        }
        #expect(world.bumpCount > 0)
    }

    @Test func intoACornerItTurnsAlongTheSecondWall() {
        let world = HomeWorld()
        // Down and to the left, meeting the left wall just above the corner.
        world.place(at: HomePoint(x: 60, y: 286), heading: 3 * .pi / 4 + 0.1)
        world.turn(0)
        run(world, for: 1.5)
        let start = world.robotPosition
        run(world, for: 0.5)

        // Along the bottom wall, away from the left one.
        #expect(direction(world).x > 0.999)
        #expect(world.robotPosition.x - start.x > HomeWorld.driveSpeed * 0.5 - 0.01)
        #expect(world.robotPosition.y > world.plan.size.y - HomeWorld.robotRadius - 2)
    }

    @Test func afterLettingGoTheNextBumpBouncesAsBefore() {
        let held = HomeWorld()
        held.place(at: HomePoint(x: 60, y: 220), heading: .pi)
        held.turn(0)
        held.letGo()

        let untouched = HomeWorld()
        untouched.place(at: HomePoint(x: 60, y: 220), heading: .pi)

        for _ in 0..<Int(3 / frame) {
            held.tick(dt: frame)
            untouched.tick(dt: frame)
        }
        #expect(held.bumpCount > 0)
        #expect(held.bumpCount == untouched.bumpCount)
        #expect(held.robotPosition == untouched.robotPosition)
        #expect(held.heading == untouched.heading)
    }

    // MARK: - Cleaning

    @Test func drivingOverMessRemovesItAndCleansTheFloor() {
        // A second mess far off keeps the robot from heading home once the
        // first is picked up.
        let spot = HomePoint(x: 200, y: 250)
        let world = home(withMessAt: [spot, HomePoint(x: 526, y: 174)])
        world.place(at: HomePoint(x: 100, y: 250), heading: 0)

        run(world, for: 0.5)
        #expect(world.messes.contains { $0.position == spot })

        run(world, for: 1.5)
        #expect(!world.messes.contains { $0.position == spot })
        #expect(world.isCleaned(world.cell(containing: spot)))
        #expect(world.isCleaned(world.cell(containing: world.robotPosition)))
    }

    @Test func cleanedFloorFollowsTheRobotsPath() {
        let world = HomeWorld()
        let start = HomePoint(x: 60, y: 250)
        world.place(at: start, heading: 0)
        run(world, for: 2)

        // Every cell along the straight line it drove is clean; a cell well
        // away from it is not.
        for x in stride(from: start.x, through: world.robotPosition.x, by: HomeWorld.cellSize) {
            #expect(world.isCleaned(world.cell(containing: HomePoint(x: x, y: start.y))))
        }
        #expect(!world.isCleaned(world.cell(containing: HomePoint(x: 60, y: 200))))
    }

    // MARK: - Routes

    @Test func aRouteAroundTheCoffeeTableNeverTouchesFurniture() {
        let world = HomeWorld()
        let table = world.plan.furniture.first { $0.kind == .coffeeTable }!.footprint
        let start = HomePoint(x: table.minX - 30, y: table.center.y)
        let target = HomePoint(x: table.maxX + 30, y: table.center.y)
        world.place(at: start, heading: 0)

        let points = try! #require(world.route(to: target))

        // The straight line is blocked, so the route must bend around.
        #expect(!isClearPath(world, from: start, to: target))
        #expect(points.count > 1)
        #expect(points.last == target)
        var from = start
        for point in points {
            #expect(isClearPath(world, from: from, to: point))
            from = point
        }
    }

    @Test func aRouteToTheKitchenGoesThroughTheDoorway() {
        let world = HomeWorld()
        let kitchen = world.plan.rooms.first { $0.kind == .kitchen }!.frame
        let target = HomePoint(x: 450, y: 70)
        #expect(kitchen.contains(target))

        let points = try! #require(world.route(to: target))
        var from = world.robotPosition
        for point in points {
            #expect(isClearPath(world, from: from, to: point))
            from = point
        }
    }

    @Test func tappingASpotDrivesTheRobotThereAndItCarriesOn() {
        let world = HomeWorld()
        let target = HomePoint(x: 450, y: 70)
        #expect(world.go(to: target))
        #expect(!world.isDocked)

        for _ in 0..<(60 * 30) where world.driving != .free {
            world.tick(dt: frame)
            #expect(!world.isBlocked(at: world.robotPosition))
        }
        // The route is finished, and the robot is no further from the spot
        // than one frame of driving past it.
        #expect(world.driving == .free)
        #expect(world.robotPosition.distance(to: target) <= HomeWorld.driveSpeed * frame + 0.01)

        let there = world.robotPosition
        world.tick(dt: frame)
        #expect(world.speed == HomeWorld.driveSpeed)
        #expect(world.robotPosition != there)
    }

    @Test func aTapOnFurnitureRoutesToTheNearestOpenFloor() {
        let world = HomeWorld()
        let bed = world.plan.furniture.first { $0.kind == .bed }!.footprint

        let points = try! #require(world.route(to: bed.center))

        #expect(!world.isBlocked(at: points.last!))
        #expect(!bed.contains(points.last!))
    }

    @Test func theHomeButtonDrivesTheRobotBackToItsDockWhereItStops() {
        let world = HomeWorld()
        world.place(at: HomePoint(x: 380, y: 300), heading: 0)

        #expect(world.sendHome())
        for _ in 0..<(60 * 30) where !world.isDocked {
            world.tick(dt: frame)
            #expect(!world.isBlocked(at: world.robotPosition))
        }

        #expect(world.isDocked)
        #expect(world.robotPosition == world.plan.dockPosition)
        #expect(world.speed == 0)
    }

    // MARK: - The last leg of a route

    /// Spots just past the corner of a piece of furniture, with every room
    /// open, each touched with the robot in front of its dock.
    @Test(arguments: [
        (Place.warehouse, HomePoint(x: 26, y: 182)),
        (.warehouse, HomePoint(x: 284, y: 386)),
        (.garage, HomePoint(x: 80, y: 122)),
        (.garage, HomePoint(x: 308, y: 416)),
    ])
    func aTouchJustPastAFurnitureCornerIsReachedWithoutShakingThere(place: Place, spot: HomePoint) {
        let world = HomeWorld(plan: place.plan)
        world.place(at: world.plan.dockApproach, heading: 0)
        #expect(MapTouch.send(world, to: spot) == spot)

        for _ in 0..<(60 * 30) where world.driving != .free { world.tick(dt: frame) }

        #expect(world.driving == .free, "still on its way after 30 seconds")
        #expect(world.robotPosition.distance(to: spot) <= HomeWorld.driveSpeed * frame + 0.01)
    }

    @Test(arguments: Place.allCases)
    func theLastLegOfARouteCrossesNoFurniture(place: Place) {
        let world = HomeWorld(plan: place.plan)
        let start = world.plan.dockApproach
        var checked = 0
        for x in stride(from: 40.0, to: world.plan.size.x, by: 40) {
            for y in stride(from: 24.0, to: world.plan.size.y, by: 24) {
                let spot = HomePoint(x: x, y: y)
                world.place(at: start, heading: 0)
                guard !world.isBlocked(at: spot), world.go(to: spot) else { continue }
                let stops = [start] + world.plannedRoute
                #expect(isClearPath(world, from: stops[stops.count - 2], to: stops[stops.count - 1]),
                        "the last leg to \(x), \(y) clips something")
                checked += 1
            }
        }
        #expect(checked > 50)
    }

    @Test(arguments: Place.allCases)
    func aSpotInPlainSightIsDrivenToInOneStraightLine(place: Place) {
        let world = HomeWorld(plan: place.plan)
        world.place(at: world.plan.dockApproach, heading: 0)
        let spot = world.plan.dockApproach + HomePoint(x: 3, y: 2)
        #expect(world.route(to: spot) == [spot])
    }

    // MARK: - The floor behind the kitchen table

    @Test func noGapAroundTheKitchenTableIsASqueezeForTheRobot() throws {
        let plan = FloorPlan.standard
        let table = try #require(plan.furniture.first { $0.kind == .kitchenTable }).footprint
        let others = plan.furniture.filter { $0.kind != .kitchenTable }.map(\.footprint) + plan.walls.map(rect)
        // A gap narrower than the robot is no way through at all; any wider
        // must leave it room to spare.
        let robot = 2 * HomeWorld.robotRadius
        for other in others {
            let width = gap(table, other)
            #expect(width < robot || width >= 36, "a gap of \(width) to the piece at \(other.x), \(other.y) is a squeeze")
        }
    }

    @Test func aRobotHeldTowardTheGapAboveTheKitchenTableStaysOutAndFindsItsWayHome() {
        // The whole home open, with no mess.
        let world = home(withMessAt: [])
        world.place(at: HomePoint(x: 400, y: 80), heading: -10 * .pi / 180)
        world.turn(0)
        for _ in 0..<(60 * 4) {
            world.tick(dt: frame)
            #expect(world.robotPosition.x <= 476, "the robot is in behind the table")
        }

        world.letGo()
        for _ in 0..<(60 * 30) where !world.isDocked { world.tick(dt: frame) }
        #expect(world.isDocked)
    }

    // MARK: - Touches no route leads to

    /// Once with the whole home open and once with the bedroom still shut.
    @Test(arguments: [Set<RoomKind>([.livingRoom, .kitchen, .bedroom]), [.livingRoom, .kitchen]])
    func aTouchAtTheRightEndOfTheKitchenLeadsToTheNearestKitchenFloorARouteReaches(open: Set<RoomKind>) throws {
        let plan = FloorPlan.standard.opening(only: open)
        let kitchen = roomFrame(.kitchen, in: plan)
        // The end of the counter, the floor below it and the floor beside
        // the table, each with the middle of the square it leads to.
        let touches = [
            (spot: HomePoint(x: 540, y: 30), end: HomePoint(x: 460, y: 68)),
            (spot: HomePoint(x: 550, y: 68), end: HomePoint(x: 460, y: 68)),
            (spot: HomePoint(x: 550, y: 110), end: HomePoint(x: 460, y: 140)),
        ]
        for touch in touches {
            let world = HomeWorld(plan: plan)
            world.place(at: plan.dockApproach, heading: 0)

            let ring = try #require(MapTouch.send(world, to: touch.spot), "nothing for \(touch.spot.x), \(touch.spot.y)")
            #expect(ring == touch.end)
            #expect(kitchen.contains(ring))
            #expect(!world.isBlocked(at: ring))

            for _ in 0..<(60 * 30) where MapTouch.destination(in: world) != nil {
                world.tick(dt: frame)
                #expect(!world.isBlocked(at: world.robotPosition))
            }
            #expect(MapTouch.destination(in: world) == nil)
            #expect(world.robotPosition.distance(to: ring) <= HomeWorld.driveSpeed * frame + 0.01)
        }
    }

    @Test func aTouchOnOpenKitchenFloorStillLeadsExactlyThere() {
        let world = HomeWorld()
        world.place(at: world.plan.dockApproach, heading: 0)
        let spot = HomePoint(x: 420, y: 100)
        #expect(MapTouch.send(world, to: spot) == spot)
    }

    @Test func aRobotWalledOffFromItsDockIgnoresATouchBeyondTheWall() {
        // A wall right across the home, between the robot and its dock.
        let standard = FloorPlan.standard
        let cutOff = FloorPlan(
            size: standard.size, rooms: standard.rooms,
            walls: standard.walls + [HomeWall(start: HomePoint(x: 200, y: 0), end: HomePoint(x: 200, y: standard.size.y))],
            doorways: standard.doorways, openRooms: standard.openRooms, furniture: standard.furniture,
            dockPosition: standard.dockPosition, dockHeading: standard.dockHeading,
            parcelPosition: standard.parcelPosition, messPositions: standard.messPositions
        )
        let world = HomeWorld(plan: cutOff)
        world.place(at: HomePoint(x: 420, y: 100), heading: 0)
        #expect(!world.go(to: HomePoint(x: 100, y: 250)))
        #expect(world.driving == .free)
    }

    /// In a home whose kitchen table stands a little further from the counter,
    /// so the robot fits behind it: once on the square above the table's right
    /// side, and once in the gap beside the table, where the nearest square a
    /// route passes lies through the wall in the bedroom.
    @Test(arguments: [HomePoint(x: 540, y: 68), HomePoint(x: 546, y: 135)])
    func aRobotInTheTightCornerOfTheKitchenDrivesOnAfterATouchNoRouteLeadsTo(start: HomePoint) {
        let standard = FloorPlan.standard
        let world = HomeWorld(plan: FloorPlan(
            size: standard.size, rooms: standard.rooms, walls: standard.walls,
            doorways: standard.doorways, openRooms: standard.openRooms,
            furniture: standard.furniture.map { piece in
                guard piece.kind == .kitchenTable else { return piece }
                return Furniture(kind: .kitchenTable, footprint: HomeRect(x: 476, y: 82, width: 52, height: 52))
            },
            dockPosition: standard.dockPosition, dockHeading: standard.dockHeading,
            parcelPosition: standard.parcelPosition, messPositions: standard.messPositions
        ))
        #expect(!world.isBlocked(at: start))
        world.place(at: start, heading: 0)
        // From the corner's own square no route leads out; from the gap none
        // leads to that square.
        let touch = start.y < 100 ? HomePoint(x: 420, y: 100) : HomePoint(x: 540, y: 30)
        #expect(!world.go(to: touch))
        #expect(world.driving == .free)
    }

    // MARK: - Touches near a wall

    @Test(arguments: Place.allCases)
    func aTouchNearAWallLeadsToFloorOnItsOwnSideOfTheWall(place: Place) throws {
        // Each touch with the middle of the square it leads to.
        let touches: [(room: RoomKind, spot: HomePoint, end: HomePoint)] = switch place {
        case .home: [
            // The gap beside the kitchen table, at its lower end and part-way.
            (.kitchen, HomePoint(x: 540, y: 150), HomePoint(x: 460, y: 140)),
            (.kitchen, HomePoint(x: 546, y: 130), HomePoint(x: 460, y: 140)),
        ]
        case .warehouse: [
            // The back of the racking's top shelf, and a pallet's corner.
            (.racking, HomePoint(x: 490, y: 280), HomePoint(x: 492, y: 332)),
            (.loadingBay, HomePoint(x: 270, y: 30), HomePoint(x: 268, y: 100)),
        ]
        case .garage: [
            // The back half of the bikes.
            (.storage, HomePoint(x: 445, y: 280), HomePoint(x: 444, y: 340)),
        ]
        }
        for touch in touches {
            let world = HomeWorld(plan: place.plan)
            world.place(at: place.plan.dockApproach, heading: 0)

            let ring = try #require(MapTouch.send(world, to: touch.spot), "nothing for \(touch.spot.x), \(touch.spot.y)")
            #expect(ring == touch.end)
            #expect(roomFrame(touch.room, in: place.plan).contains(ring))

            for _ in 0..<(60 * 30) where MapTouch.destination(in: world) != nil {
                world.tick(dt: frame)
                #expect(!world.isBlocked(at: world.robotPosition))
            }
            #expect(MapTouch.destination(in: world) == nil)
            #expect(world.robotPosition.distance(to: ring) <= HomeWorld.driveSpeed * frame + 0.01)
        }
    }

    @Test func aTouchInAClosedKitchenStillLeadsToTheLivingRoom() throws {
        let world = HomeWorld(plan: livingRoomOnly)
        world.place(at: world.plan.dockApproach, heading: 0)
        let ring = try #require(MapTouch.send(world, to: HomePoint(x: 420, y: 100)))
        #expect(roomFrame(.livingRoom, in: world.plan).contains(ring))
        #expect(!world.isBlocked(at: ring))
    }

    @Test func aTouchInTheKitchenDoorwayStillLeadsExactlyThere() {
        let world = HomeWorld()
        world.place(at: world.plan.dockApproach, heading: 0)
        let spot = HomePoint(x: 302, y: 83)
        #expect(MapTouch.send(world, to: spot) == spot)
    }

    // MARK: - Touches on closed-off floor

    @Test(arguments: Place.allCases)
    func aTouchOnFloorClosedOffByFurnitureLeadsToFloorTheRobotCanDriveTo(place: Place) throws {
        // Spots the robot would fit on but cannot get to, each with the middle
        // of the square it leads to.
        let touches: [(room: RoomKind, spot: HomePoint, end: HomePoint)] = switch place {
        case .home: [
            // By the top right corner of the kitchen table, and between the
            // sofa and the plant.
            (.kitchen, HomePoint(x: 544, y: 76), HomePoint(x: 460, y: 68)),
            (.livingRoom, HomePoint(x: 222, y: 40), HomePoint(x: 228, y: 76)),
        ]
        // The corner behind the pallet, and the one behind the tyres.
        case .warehouse: [(.loadingBay, HomePoint(x: 18, y: 18), HomePoint(x: 20, y: 124))]
        case .garage: [(.carBay, HomePoint(x: 18, y: 18), HomePoint(x: 100, y: 20))]
        }
        for touch in touches {
            let world = HomeWorld(plan: place.plan)
            world.place(at: place.plan.dockApproach, heading: 0)
            #expect(!world.isBlocked(at: touch.spot))

            let ring = try #require(MapTouch.send(world, to: touch.spot), "nothing for \(touch.spot.x), \(touch.spot.y)")
            #expect(ring == touch.end)
            #expect(roomFrame(touch.room, in: place.plan).contains(ring))

            for _ in 0..<(60 * 30) where MapTouch.destination(in: world) != nil {
                world.tick(dt: frame)
                #expect(!world.isBlocked(at: world.robotPosition))
            }
            #expect(MapTouch.destination(in: world) == nil)
            #expect(world.robotPosition.distance(to: ring) <= HomeWorld.driveSpeed * frame + 0.01)
        }
    }

    @Test func aTouchRightInFrontOfTheCounterStillLeadsExactlyThere() {
        // Half a point more than the robot needs, less than a route keeps clear.
        let world = HomeWorld()
        world.place(at: world.plan.dockApproach, heading: 0)
        let spot = HomePoint(x: 400, y: 64.5)
        #expect(MapTouch.send(world, to: spot) == spot)
    }

    @Test func aTouchOnClosedOffFloorKeepsItsRouteWhenTheRobotReachesNoOtherFloor() {
        // The robot itself stands behind the kitchen table, which lies between
        // it and the nearest square a route passes.
        let world = HomeWorld()
        world.place(at: HomePoint(x: 546, y: 86), heading: 0)
        let spot = HomePoint(x: 546, y: 71)
        #expect(MapTouch.send(world, to: spot) == spot)
    }

    // MARK: - The end of a clean

    /// The standard home with mess only at `messes`.
    private func home(withMessAt messes: [HomePoint]) -> HomeWorld {
        let standard = FloorPlan.standard
        return HomeWorld(plan: FloorPlan(
            size: standard.size,
            rooms: standard.rooms,
            walls: standard.walls,
            doorways: standard.doorways,
            openRooms: standard.openRooms,
            furniture: standard.furniture,
            dockPosition: standard.dockPosition,
            dockHeading: standard.dockHeading,
            parcelPosition: standard.parcelPosition,
            messPositions: messes
        ))
    }

    /// Whether the robot is on its trip home: on the way to the dock, turning
    /// in front of it or backing onto it.
    private func isHeadingHome(_ world: HomeWorld) -> Bool {
        switch world.driving {
        case .home, .turningToDock, .backingIn: true
        case .free, .route, .docked: false
        }
    }

    @Test func cleaningTheLastMessSendsTheRobotHomeWithNoFurtherInput() {
        let world = home(withMessAt: [HomePoint(x: 150, y: 250)])
        world.place(at: HomePoint(x: 100, y: 250), heading: 0)

        run(world, for: 1)

        #expect(world.isAllClean)
        #expect(isHeadingHome(world))
        for _ in 0..<(60 * 30) where !world.isDocked {
            world.tick(dt: frame)
        }
        #expect(world.isDocked)
        #expect(world.robotPosition == world.plan.dockPosition)
    }

    @Test func theStickTakesOverTheTripHomeAndLettingGoSendsItHomeAfterThreeSeconds() {
        let world = home(withMessAt: [HomePoint(x: 150, y: 250)])
        world.place(at: HomePoint(x: 100, y: 250), heading: 0)
        run(world, for: 1)
        #expect(isHeadingHome(world))

        world.turn(0.3)
        #expect(world.driving == .free)
        run(world, for: 5)
        #expect(world.driving == .free)

        world.letGo()
        run(world, for: 2.9)
        #expect(world.driving == .free)
        run(world, for: 0.2)
        #expect(isHeadingHome(world))
    }

    @Test func aRobotStillCleaningIsNotSentHomeWhenTheStickIsLeftAlone() {
        let world = home(withMessAt: [HomePoint(x: 526, y: 174)])
        world.place(at: HomePoint(x: 150, y: 250), heading: 0)

        run(world, for: 5)

        #expect(!world.isAllClean)
        #expect(!isHeadingHome(world))
    }

    @Test func leftoverMessIsHintedOnlyAfterTwentySecondsWithoutAPickUp() {
        let pickUpSpot = HomePoint(x: 250, y: 300)
        let world = home(withMessAt: [HomePoint(x: 526, y: 174), pickUpSpot])
        // Circles the middle of the living room, well clear of both messes.
        world.place(at: HomePoint(x: 150, y: 250), heading: 0)
        world.turn(1)

        run(world, for: 19)
        #expect(world.messes.count == 2)
        #expect(!world.isHintShowing)

        run(world, for: 2)
        #expect(world.messes.count == 2)
        #expect(world.isHintShowing)

        world.place(at: pickUpSpot, heading: 0)
        world.tick(dt: frame)
        #expect(world.messes.count == 1)
        #expect(!world.isHintShowing)
        #expect(world.timeSinceLastPickUp < 1)
    }

    @Test func theHintNeverShowsOnceNoMessRemains() {
        let world = home(withMessAt: [HomePoint(x: 250, y: 300)])
        world.place(at: HomePoint(x: 200, y: 300), heading: 0)
        run(world, for: 1)
        #expect(world.isAllClean)

        // Hold the stick so the robot stays out driving.
        world.turn(1)
        for _ in 0..<(60 * 25) {
            world.tick(dt: frame)
            #expect(!world.isHintShowing)
        }
        #expect(!world.isDocked)
    }

    // MARK: - Showing the way home

    @Test func theWayHomeIsShownOnlyWithNoMessLeftAndTheRobotOffTheDockAndNotHeadingHome() {
        let world = home(withMessAt: [HomePoint(x: 150, y: 250)])
        world.driveOff()
        world.place(at: HomePoint(x: 100, y: 250), heading: 0)
        #expect(!world.isAllClean)
        #expect(!world.isShowingWayHome)

        run(world, for: 1)
        #expect(world.isAllClean)
        // Catching the last mess sends the robot home by itself.
        #expect(isHeadingHome(world))
        #expect(!world.isShowingWayHome)

        world.turn(0.3)
        #expect(world.isShowingWayHome)

        #expect(world.sendHome())
        #expect(!world.isShowingWayHome)

        world.turn(-0.3)
        #expect(world.isShowingWayHome)

        world.letGo()
        #expect(world.sendHome())
        for _ in 0..<(60 * 30) where !world.isDocked {
            world.tick(dt: frame)
        }
        #expect(world.isDocked)
        #expect(!world.isShowingWayHome)
    }

    @Test func theWayHomeIsShownOnARouteToATappedSpot() {
        let world = home(withMessAt: [HomePoint(x: 150, y: 250)])
        world.place(at: HomePoint(x: 150, y: 250), heading: 0)
        world.tick(dt: frame)
        #expect(world.isAllClean)

        #expect(world.go(to: HomePoint(x: 250, y: 300)))
        #expect(world.isShowingWayHome)
    }

    // MARK: - The trail home

    /// `plan` with mess only at `spot`.
    private func plan(_ plan: FloorPlan, withMessAt spot: HomePoint) -> FloorPlan {
        FloorPlan(
            size: plan.size, rooms: plan.rooms, walls: plan.walls, doorways: plan.doorways,
            openRooms: plan.openRooms, furniture: plan.furniture,
            dockPosition: plan.dockPosition, dockHeading: plan.dockHeading,
            parcelPosition: plan.parcelPosition, messPositions: [spot]
        )
    }

    /// A robot and its last mess just ahead of it: in the home's bedroom, and
    /// in the warehouse with only the loading bay open, far from the dock.
    private static let trailScenes: [(name: String, robot: HomePoint)] = [
        ("home", HomePoint(x: 340, y: 280)),
        ("loading bay", HomePoint(x: 150, y: 340)),
    ]

    private func trailWorld(_ name: String) -> (world: HomeWorld, robot: HomePoint) {
        let robot = Self.trailScenes.first { $0.name == name }!.robot
        let base = name == "home" ? FloorPlan.standard : FloorPlan.warehouse.opening(only: [.loadingBay])
        let world = HomeWorld(plan: plan(base, withMessAt: robot + HomePoint(x: 30, y: 0)))
        world.place(at: robot, heading: 0)
        return (world, robot)
    }

    /// Catches the last mess, then takes the stick so the way home is shown.
    private func cleanAndTakeTheStick(_ world: HomeWorld) {
        world.tick(dt: frame)
        #expect(world.isAllClean)
        world.turn(0)
        #expect(world.isShowingWayHome)
    }

    @Test(arguments: ["home", "loading bay"])
    func noTrailShowsWhileMessIsLeft(scene: String) {
        let world = HomeWorld(plan: scene == "home" ? .standard : FloorPlan.warehouse.opening(only: [.loadingBay]))
        world.place(at: trailWorld(scene).robot, heading: 0)
        #expect(world.trailHome.isEmpty)
        world.turn(0.2)
        run(world, for: 1)
        #expect(!world.isAllClean)
        #expect(world.trailHome.isEmpty)
    }

    @Test(arguments: ["home", "loading bay"])
    func theTrailRunsFromJustAheadOfTheRobotToTheDockOverOpenFloor(scene: String) throws {
        let (world, _) = trailWorld(scene)
        cleanAndTakeTheStick(world)
        let trail = world.trailHome
        #expect(trail.count > 2)
        let first = try #require(trail.first)
        #expect(first.distance(to: world.robotPosition) <= HomeWorld.trailSpacing + 1e-9)
        #expect(first.distance(to: world.robotPosition) > HomeWorld.trailSpacing / 2)
        #expect(trail.last == world.plan.dockPosition)
        for dot in trail {
            #expect(!world.isBlocked(at: dot), "a dot at \(dot.x), \(dot.y) is on blocked floor")
        }
        for (a, b) in zip(trail, trail.dropFirst()) {
            #expect(a.distance(to: b) <= HomeWorld.trailSpacing + 1e-9)
        }
    }

    @Test(arguments: ["home", "loading bay"])
    func theHomeButtonTakesTheWayTheTrailShowedAndRemovesIt(scene: String) {
        let (world, _) = trailWorld(scene)
        cleanAndTakeTheStick(world)
        let trail = world.trailHome
        #expect(world.sendHome())
        #expect(HomeWorld.trail(from: world.robotPosition, along: world.plannedRoute) == trail)
        #expect(world.trailHome.isEmpty)

        for _ in 0..<(60 * 60) where !world.isDocked {
            world.tick(dt: frame)
        }
        #expect(world.isDocked)
        #expect(world.trailHome.isEmpty)
    }

    @Test(arguments: ["home", "loading bay"])
    func theTrailIsWorkedOutAgainOnlyOnceTheRobotHasMovedMoreThan16Points(scene: String) throws {
        let (world, _) = trailWorld(scene)
        cleanAndTakeTheStick(world)
        let trail = world.trailHome
        let origin = world.robotPosition

        // 12 points on, the trail stays as it was.
        run(world, for: 12 / HomeWorld.driveSpeed)
        #expect(world.robotPosition.distance(to: origin) < HomeWorld.trailRefreshDistance)
        #expect(world.trailHome == trail)

        // The tick that takes it past 16 points starts the trail from the
        // robot's new spot.
        while world.robotPosition.distance(to: origin) <= HomeWorld.trailRefreshDistance {
            world.tick(dt: frame)
        }
        #expect(world.trailHome != trail)
        let first = try #require(world.trailHome.first)
        #expect(first.distance(to: world.robotPosition) <= HomeWorld.trailSpacing + 1e-9)
        #expect(world.trailHome.last == world.plan.dockPosition)
    }

    @Test func theTrailHasADotEvery24PointsAlongTheWayAndEndsOnItsEnd() {
        let trail = HomeWorld.trail(from: .zero, along: [HomePoint(x: 30, y: 0), HomePoint(x: 30, y: 40)])
        let expected = [HomePoint(x: 24, y: 0), HomePoint(x: 30, y: 18), HomePoint(x: 30, y: 40)]
        #expect(trail.count == expected.count)
        for (dot, want) in zip(trail, expected) {
            #expect(dot.distance(to: want) < 1e-9)
        }
        // A way shorter than one spacing is just its end.
        #expect(HomeWorld.trail(from: .zero, along: [HomePoint(x: 10, y: 0)]) == [HomePoint(x: 10, y: 0)])
        #expect(HomeWorld.trail(from: .zero, along: []).isEmpty)
    }

    // MARK: - The robot's mouth

    /// The standard home with one mess at `spot` and another far off in the
    /// bedroom, so catching the first does not end the clean.
    private func home(withMessAt spot: HomePoint) -> HomeWorld {
        home(withMessAt: [spot, HomePoint(x: 526, y: 174)])
    }

    private func isCaught(_ spot: HomePoint, by world: HomeWorld) -> Bool {
        !world.messes.contains { $0.position == spot }
    }

    @Test func aMessJustAheadIsCaught() {
        let spot = HomePoint(x: 200, y: 250)
        let world = home(withMessAt: spot)
        world.place(at: HomePoint(x: 150, y: 250), heading: 0)

        world.tick(dt: frame)

        #expect(isCaught(spot, by: world))
        #expect(world.messes.count == 1)
        #expect(world.pickUps.map(\.mess.position) == [spot])
    }

    @Test func aMessFortyFiveDegreesOffTheHeadingIsNotCaught() {
        let robot = HomePoint(x: 150, y: 250)
        let spot = robot + HomePoint(angle: .pi / 4) * 50
        let world = home(withMessAt: spot)
        world.place(at: robot, heading: 0)

        world.tick(dt: frame)

        #expect(!isCaught(spot, by: world))
        #expect(world.pickUps.isEmpty)
    }

    @Test func aMessSeventyAheadIsNotCaught() {
        let spot = HomePoint(x: 220, y: 250)
        let world = home(withMessAt: spot)
        world.place(at: HomePoint(x: 150, y: 250), heading: 0)

        world.tick(dt: frame)

        #expect(!isCaught(spot, by: world))
    }

    @Test func aMessBehindIsCaughtOnlyUnderTheRobot() {
        let spot = HomePoint(x: 130, y: 250)
        let world = home(withMessAt: spot)
        world.place(at: HomePoint(x: 150, y: 250), heading: 0)
        world.tick(dt: frame)
        #expect(!isCaught(spot, by: world))

        world.place(at: HomePoint(x: spot.x + HomeWorld.robotRadius - 2, y: 250), heading: 0)
        world.tick(dt: frame)
        #expect(isCaught(spot, by: world))
    }

    @Test func aMessBesideTheRobotIsCaughtOnlyUnderIt() {
        let spot = HomePoint(x: 150, y: 280)
        let world = home(withMessAt: spot)
        world.place(at: HomePoint(x: 150, y: 250), heading: 0)
        world.tick(dt: frame)
        #expect(!isCaught(spot, by: world))
    }

    @Test func aMessBeyondAWallIsNotCaught() {
        // The wall between the living room and the kitchen and bedroom runs
        // down x 300 here, with no doorway.
        let spot = HomePoint(x: 320, y: 170)
        let world = home(withMessAt: spot)
        world.place(at: HomePoint(x: 270, y: 170), heading: 0)

        world.tick(dt: frame)

        #expect(!isCaught(spot, by: world))
    }

    @Test func aMessBeyondAClosedDoorIsNotCaught() {
        let standard = FloorPlan.standard
        let spot = HomePoint(x: 320, y: 83)
        let world = HomeWorld(plan: FloorPlan(
            size: standard.size, rooms: standard.rooms, walls: standard.walls, doorways: standard.doorways,
            openRooms: [.livingRoom, .bedroom], furniture: standard.furniture,
            dockPosition: standard.dockPosition, dockHeading: standard.dockHeading,
            parcelPosition: standard.parcelPosition,
            messPositions: [spot, HomePoint(x: 366, y: 278)]
        ))
        world.place(at: HomePoint(x: 270, y: 83), heading: 0)

        world.tick(dt: frame)

        #expect(!isCaught(spot, by: world))
    }

    @Test func aMessBehindFurnitureIsNotCaught() {
        // The plant stands between y 22 and 58; the mess lies past it.
        let spot = HomePoint(x: 258, y: 18)
        let world = home(withMessAt: spot)
        world.place(at: HomePoint(x: 258, y: 75), heading: -.pi / 2)

        world.tick(dt: frame)

        #expect(!isCaught(spot, by: world))
    }

    @Test func aPickUpSlidesIntoTheRobotsFrontAndShrinksAway() throws {
        let spot = HomePoint(x: 200, y: 250)
        let world = home(withMessAt: spot)
        world.place(at: HomePoint(x: 150, y: 250), heading: 0)

        world.tick(dt: 0.001)
        let start = try #require(world.pickUpFlights.first)
        #expect(start.position == spot)
        #expect(start.scale == 1)

        // Halfway through its time it has gone less than halfway, and it
        // heads for the robot's front wherever the robot now is.
        world.tick(dt: HomeWorld.pickUpDuration / 2)
        let middle = try #require(world.pickUpFlights.first)
        let mouth = world.robotPosition + HomePoint(angle: world.heading) * HomeWorld.robotRadius
        #expect(world.mouth.distance(to: mouth) < 1e-9)
        #expect(middle.position.distance(to: spot) < spot.distance(to: mouth) / 2)
        #expect(middle.position.distance(to: spot + (mouth - spot) * 0.25) < 1e-9)
        #expect(middle.scale > 0 && middle.scale < 1)

        let caught = try #require(world.pickUps.first)
        let end = HomeWorld.flight(of: PickUp(mess: caught.mess, age: HomeWorld.pickUpDuration), into: mouth)
        #expect(end.position.distance(to: mouth) < 1e-9)
        #expect(end.scale == 0)

        world.tick(dt: HomeWorld.pickUpDuration / 2 + 0.01)
        #expect(world.pickUps.isEmpty)
        #expect(world.pickUpFlights.isEmpty)
    }

    @Test func aPickUpInFlightIsNotMess() {
        let spot = HomePoint(x: 200, y: 250)
        let world = home(withMessAt: [spot])
        world.place(at: HomePoint(x: 150, y: 250), heading: 0)

        world.tick(dt: frame)

        #expect(!world.pickUps.isEmpty)
        #expect(world.isAllClean)
        #expect(!world.isHintShowing)
        #expect(isHeadingHome(world))
    }
}

@MainActor
struct ParcelSpotTests {

    private let frame = 1.0 / 60

    private func run(_ world: HomeWorld, for seconds: Double) {
        for _ in 0..<Int((seconds / frame).rounded()) {
            world.tick(dt: frame)
        }
    }

    /// The standard home with mess only at `messes`.
    private func home(withMessAt messes: [HomePoint]) -> HomeWorld {
        let standard = FloorPlan.standard
        return HomeWorld(plan: FloorPlan(
            size: standard.size, rooms: standard.rooms, walls: standard.walls, doorways: standard.doorways,
            openRooms: standard.openRooms, furniture: standard.furniture,
            dockPosition: standard.dockPosition, dockHeading: standard.dockHeading,
            parcelPosition: standard.parcelPosition, messPositions: messes
        ))
    }

    // MARK: - Where it waits

    @Test func theParcelSpotIsInTheLivingRoomBesideTheDock() {
        let plan = FloorPlan.standard
        let spot = plan.parcelPosition
        #expect(plan.room(containing: spot)?.kind == .livingRoom)
        let fromDock = spot.distance(to: plan.dockPosition)
        #expect(fromDock >= 30)
        #expect(fromDock <= 60)
        // Against the same wall as the dock.
        #expect(abs(spot.x - plan.dockPosition.x) < CameraScene.parcelSide)
    }

    @Test func theParcelSpotIsInsideNoFurniture() {
        let plan = FloorPlan.standard
        let half = CameraScene.parcelSide / 2
        let box = HomeRect(x: plan.parcelPosition.x - half, y: plan.parcelPosition.y - half,
                           width: 2 * half, height: 2 * half)
        for piece in plan.furniture {
            let f = piece.footprint
            let overlaps = box.minX < f.maxX && f.minX < box.maxX && box.minY < f.maxY && f.minY < box.maxY
            #expect(!overlaps, "the parcel overlaps the \(piece.kind)")
        }
    }

    @Test(arguments: [Set<RoomKind>(), [.livingRoom], [.livingRoom, .kitchen], [.livingRoom, .bedroom],
                      Set(RoomKind.allCases)])
    func closingRoomsKeepsTheParcelSpot(open: Set<RoomKind>) {
        #expect(FloorPlan.standard.opening(only: open).parcelPosition == FloorPlan.standard.parcelPosition)
    }

    // MARK: - When it shows

    @Test func noParcelWaitsWhileMessRemains() {
        let world = HomeWorld()
        world.driveOff()
        run(world, for: 1)
        #expect(!world.isAllClean)
        #expect(world.parcelSpot == nil)
        #expect(world.parcelScale == 0)
        #expect(world.timeSinceAllClean == nil)
    }

    @Test func catchingTheLastMessPutsTheParcelBesideTheDockAndPopsItIn() {
        let world = home(withMessAt: [HomePoint(x: 150, y: 250)])
        world.place(at: HomePoint(x: 100, y: 250), heading: 0)
        for _ in 0..<120 where !world.isAllClean {
            world.tick(dt: frame)
        }
        #expect(world.isAllClean)
        #expect(world.parcelSpot == world.plan.parcelPosition)
        #expect(world.timeSinceAllClean == 0)
        #expect(abs(world.parcelScale) < 1e-9)

        world.tick(dt: 0.1)
        #expect(world.parcelScale > 0)
        world.tick(dt: 0.2)
        #expect(abs(world.parcelScale - 1) < 1e-9)
        world.tick(dt: 5)
        #expect(abs(world.parcelScale - 1) < 1e-9)
    }

    @Test func pressingHomeEarlyLeavesNoParcelAndNothingToCelebrate() {
        let world = home(withMessAt: [HomePoint(x: 526, y: 174)])
        world.place(at: HomePoint(x: 150, y: 250), heading: 0)
        #expect(world.sendHome())
        for _ in 0..<(60 * 30) where !world.isDocked {
            world.tick(dt: frame)
            #expect(world.parcelSpot == nil)
        }
        #expect(world.isDocked)
        #expect(world.parcelSpot == nil)
        #expect(world.timeSinceAllClean == nil)
    }

    @Test func aHomeWithNoMessHasItsParcelWaitingAndNoCelebration() {
        let world = home(withMessAt: [])
        #expect(world.parcelSpot == world.plan.parcelPosition)
        #expect(world.parcelScale == 1)
        #expect(!SparkleSweep.isShowing(at: world.timeSinceAllClean ?? 0))
    }

    // MARK: - It is solid

    @Test func theWaitingParcelBlocksTheRobot() {
        let world = home(withMessAt: [])
        let parcel = world.plan.parcelFootprint
        #expect(parcel.center == world.plan.parcelPosition)
        #expect(world.isParcelSolid)
        #expect(world.isBlocked(at: world.plan.parcelPosition))
        #expect(world.isBlocked(at: HomePoint(x: parcel.maxX + HomeWorld.robotRadius - 1, y: parcel.center.y)))
        #expect(!world.isBlocked(at: HomePoint(x: parcel.maxX + HomeWorld.robotRadius + 1, y: parcel.center.y)))
    }

    @Test func noParcelIsInTheWayWhileMessRemains() {
        let world = HomeWorld()
        #expect(!world.isParcelSolid)
        #expect(!world.isBlocked(at: world.plan.parcelPosition))
    }

    @Test func aRobotDrivenAtTheParcelBumpsItAndKeepsGoing() {
        let world = home(withMessAt: [])
        let parcel = world.plan.parcelFootprint
        world.place(at: HomePoint(x: parcel.maxX + 40, y: parcel.center.y), heading: .pi)
        run(world, for: 1)
        #expect(world.bumpCount > 0)
        #expect(!world.isBlocked(at: world.robotPosition))
    }

    @Test func aParcelAppearingUnderTheRobotTurnsSolidOnlyOnceTheRobotIsOffIt() {
        let spot = FloorPlan.standard.parcelPosition
        let world = home(withMessAt: [spot])
        world.place(at: spot, heading: 0)
        world.tick(dt: frame)
        #expect(world.parcelSpot == spot)
        #expect(!world.isParcelSolid)
        #expect(!world.isBlocked(at: world.robotPosition))

        for _ in 0..<(60 * 5) where !world.isParcelSolid {
            #expect(!world.isBlocked(at: world.robotPosition))
            world.tick(dt: frame)
        }
        #expect(world.isParcelSolid)
        #expect(world.isBlocked(at: spot))

        for _ in 0..<(60 * 30) where !world.isDocked {
            world.tick(dt: frame)
            #expect(world.isParcelSolid)
        }
        #expect(world.isDocked)
        #expect(world.bumpCount == 0)
    }

    @Test func theTripHomeWithTheParcelWaitingDocksExactlyOnTheDock() {
        let world = home(withMessAt: [HomePoint(x: 150, y: 250)])
        world.place(at: HomePoint(x: 100, y: 250), heading: 0)
        run(world, for: 1)
        #expect(world.parcelSpot != nil)
        for _ in 0..<(60 * 30) where !world.isDocked {
            world.tick(dt: frame)
            #expect(!world.isBlocked(at: world.robotPosition))
        }
        #expect(world.isDocked)
        #expect(world.robotPosition == world.plan.dockPosition)
        #expect(world.heading == world.plan.dockHeading)
    }
}

/// The warehouse's aisles once they are earned: the zigzag of lanes between the
/// shelf units and the crumbs in them.
@MainActor
struct AislesTests {

    private let frame = 1.0 / 60
    private let plan = FloorPlan.warehouse.opening(only: [.loadingBay, .aisles])

    private var aisles: HomeRect { plan.rooms.first { $0.kind == .aisles }!.frame }
    private var shelves: [HomeRect] {
        plan.furniture.filter { $0.kind == .shelfUnit && aisles.contains($0.footprint.center) }.map(\.footprint)
    }
    private var crumbs: [HomePoint] { plan.messPositions.filter(aisles.contains) }

    fileprivate struct SeededGenerator: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    /// Every spot on a grid `step` apart the robot can drive to from the dock
    /// of `plan`, one step along the grid at a time.
    fileprivate static func drivableSpots(in plan: FloorPlan, step: Double) -> Set<HomePoint> {
        let world = HomeWorld(plan: plan)
        var reached: Set<HomePoint> = [plan.dockPosition]
        var waiting = [plan.dockPosition]
        while let spot = waiting.popLast() {
            for way in [HomePoint(x: step, y: 0), HomePoint(x: -step, y: 0),
                        HomePoint(x: 0, y: step), HomePoint(x: 0, y: -step)] {
                let next = spot + way
                guard !reached.contains(next), !world.isBlocked(at: next) else { continue }
                reached.insert(next)
                waiting.append(next)
            }
        }
        return reached
    }

    @Test func theDoorIsOpenAndTheRackingStaysShut() {
        #expect(plan.closedDoorways.map(\.room) == [.racking])
        let world = HomeWorld(plan: plan)
        #expect(!world.isBlocked(at: HomePoint(x: 300, y: 135)))
        #expect(world.isBlocked(at: HomePoint(x: 300, y: 395)))
        #expect(plan.spills == FloorPlan.warehouse.opening(only: [.loadingBay]).spills)
    }

    @Test func thereAreFifteenCrumbsWithSomeInEveryLane() {
        #expect(crumbs.count == 15)
        // The lanes, left to right, between the shelf units.
        let edges = [aisles.minX] + shelves.flatMap { [$0.minX, $0.maxX] } + [aisles.maxX]
        let lanes = stride(from: 0, to: edges.count, by: 2).map { edges[$0]...edges[$0 + 1] }
        #expect(lanes.count == 4)
        #expect(lanes.map { lane in crumbs.filter { lane.contains($0.x) }.count } == [6, 4, 3, 2])
    }

    @Test func aRouteLeadsFromTheDockToEveryCrumbAndTheFarLane() throws {
        let world = HomeWorld(plan: plan)
        let farLaneEnd = HomePoint(x: 820, y: 30)
        for spot in crumbs + [farLaneEnd] {
            #expect(world.canReach(spot), "\(spot.x), \(spot.y) is out of reach")
            let route = try #require(world.route(to: spot))
            #expect(route.last == spot)
        }
    }

    @Test func theRobotDrivesToTheFarLaneAndHomeAgainClearOfTheShelves() {
        let world = HomeWorld(plan: plan)
        world.driveOff()
        let farLaneEnd = HomePoint(x: 820, y: 30)
        func isClear() -> Bool {
            shelves.allSatisfy {
                $0.closestPoint(to: world.robotPosition).distance(to: world.robotPosition) >= HomeWorld.robotRadius - 1e-9
            }
        }
        #expect(world.go(to: farLaneEnd))
        var stayedClear = true
        var hasArrived = false
        for _ in 0..<(60 * 60) where !hasArrived {
            world.tick(dt: frame)
            stayedClear = stayedClear && isClear()
            hasArrived = world.robotPosition.distance(to: farLaneEnd) < 4
        }
        #expect(hasArrived)
        #expect(world.sendHome())
        for _ in 0..<(60 * 60) where !world.isDocked {
            world.tick(dt: frame)
            stayedClear = stayedClear && isClear()
        }
        #expect(world.isDocked)
        #expect(stayedClear)
    }

    @Test func bumpingAShelfUnitTurnsTheRobotAway() {
        let world = HomeWorld(plan: plan)
        world.place(at: HomePoint(x: 380, y: 120), heading: 0)
        for _ in 0..<60 where world.bumpCount == 0 { world.tick(dt: frame) }
        #expect(world.bumpCount == 1)
        #expect(cos(world.heading) < 0)
        let before = world.robotPosition
        world.tick(dt: frame)
        #expect(world.robotPosition.x < before.x)
    }

    @Test func everyScatterKeepsFifteenCrumbsInTheAislesWhereTheRobotCanGetThem() {
        let step = 4.0
        let drivable = Self.drivableSpots(in: plan, step: step)
        let world = HomeWorld(plan: plan)
        func isDrivable(_ spot: HomePoint) -> Bool {
            // The corners of the grid square round the spot.
            let origin = plan.dockPosition
            let left = origin.x + ((spot.x - origin.x) / step).rounded(.down) * step
            let top = origin.y + ((spot.y - origin.y) / step).rounded(.down) * step
            return !world.isBlocked(at: spot) && [(0.0, 0.0), (step, 0), (0, step), (step, step)].contains {
                drivable.contains(HomePoint(x: left + $0.0, y: top + $0.1))
            }
        }
        for seed in UInt64(0)..<50 {
            var generator = SeededGenerator(state: seed)
            let spots = plan.scatteringCrumbs(using: &generator).messPositions
            let inAisles = spots.filter(aisles.contains)
            #expect(spots.count == plan.messPositions.count)
            #expect(inAisles.count == 15, "seed \(seed)")
            for spot in inAisles {
                #expect(isDrivable(spot), "seed \(seed): \(spot.x), \(spot.y) is out of reach")
                #expect(shelves.allSatisfy { $0.closestPoint(to: spot).distance(to: spot) >= HomeWorld.robotRadius },
                        "seed \(seed): \(spot.x), \(spot.y) is against a shelf unit")
            }
        }
    }

    @Test func anAutoCleanCatchesEveryMessAndDocks() {
        for seed in [nil, 1, 2] as [UInt64?] {
            var fresh = plan
            if let seed {
                var generator = SeededGenerator(state: seed)
                fresh = plan.scatteringCrumbs(using: &generator)
            }
            let world = HomeWorld(plan: fresh)
            world.driveOff()
            world.setAutoCleaning(true)
            for _ in 0..<(60 * 300) where !world.isDocked { world.tick(dt: frame) }
            #expect(world.isDocked)
            #expect(world.isAllClean, "\(world.messes.count) left")
        }
    }

    @Test func whileShutTheyHoldNoMess() {
        let shut = FloorPlan.warehouse.opening(only: [.loadingBay])
        #expect(!shut.messPositions.contains(where: aisles.contains))
        #expect(shut.messPositions.count == 9)
        #expect(HomeWorld(plan: shut).isBlocked(at: crumbs[0]))
    }

    @Test func aShelfUnitsPartsLieInsideItAndItsBoxesKeepApart() {
        for shelf in shelves {
            let uprights = ShelfUnitShape.uprights(in: shelf)
            #expect(uprights.count == 6)
            for isUpper in [true, false] {
                let boxes = ShelfUnitShape.boxes(in: shelf, isUpper: isUpper)
                #expect(boxes.count == 4)
                let parts = boxes + uprights
                for part in parts + [ShelfUnitShape.board(in: shelf)] {
                    #expect(part.width > 0 && part.height > 0)
                    #expect(part.minX >= shelf.minX && part.maxX <= shelf.maxX)
                    #expect(part.minY >= shelf.minY && part.maxY <= shelf.maxY)
                }
                for (index, part) in parts.enumerated() {
                    for other in parts[(index + 1)...] {
                        #expect(part.maxX <= other.minX || other.maxX <= part.minX
                                || part.maxY <= other.minY || other.maxY <= part.minY)
                    }
                }
            }
        }
    }
}

/// The warehouse's racking once it is earned: the racks along its walls, the
/// parked forklift, the second spill and the crumbs round them.
@MainActor
struct RackingTests {

    private let frame = 1.0 / 60
    private let plan = FloorPlan.warehouse.opening(only: [.loadingBay, .aisles, .racking])

    private var racking: HomeRect { plan.rooms.first { $0.kind == .racking }!.frame }
    private var pieces: [Furniture] { plan.furniture.filter { racking.contains($0.footprint.center) } }
    private var forklift: HomeRect { pieces.first { $0.kind == .forklift }!.footprint }
    private var crumbs: [HomePoint] { plan.messPositions.filter(racking.contains) }
    private var spill: Spill { plan.spills.first { racking.contains($0.centre) }! }

    /// Open floor on each side of the forklift: above, right, below and left.
    private var roundTheForklift: [HomePoint] {
        let f = forklift
        return [HomePoint(x: f.center.x, y: f.minY - 28), HomePoint(x: f.maxX + 24, y: f.center.y),
                HomePoint(x: f.center.x, y: f.maxY + 40), HomePoint(x: f.minX - 40, y: f.center.y)]
    }

    private func distance(from piece: HomeRect, to point: HomePoint) -> Double {
        piece.closestPoint(to: point).distance(to: point)
    }

    private func isInside(_ part: HomeRect, _ footprint: HomeRect) -> Bool {
        part.width > 0 && part.height > 0 && part.minX >= footprint.minX && part.maxX <= footprint.maxX
            && part.minY >= footprint.minY && part.maxY <= footprint.maxY
    }

    @Test func withEverythingEarnedNoDoorIsShut() {
        #expect(plan == FloorPlan.warehouse)
        #expect(plan.closedDoorways.isEmpty)
        #expect(!HomeWorld(plan: plan).isBlocked(at: HomePoint(x: 300, y: 395)))
    }

    @Test func aRouteLeadsFromTheDockToEveryCrumbAndEachSideOfTheForklift() throws {
        #expect(crumbs.count == 14)
        let world = HomeWorld(plan: plan)
        for spot in crumbs + roundTheForklift + [spill.centre] {
            #expect(world.canReach(spot), "\(spot.x), \(spot.y) is out of reach")
            let route = try #require(world.route(to: spot))
            #expect(route.last == spot)
        }
        for spot in crumbs {
            #expect(spot.distance(to: spill.centre) > spill.radius)
        }
    }

    @Test func theRobotDrivesAllTheWayRoundTheForkliftAndHome() {
        let world = HomeWorld(plan: plan)
        world.driveOff()
        var stayedClear = true
        func tick() {
            world.tick(dt: frame)
            stayedClear = stayedClear && pieces.allSatisfy {
                distance(from: $0.footprint, to: world.robotPosition) >= HomeWorld.robotRadius - 1e-9
            }
        }
        for spot in roundTheForklift + [roundTheForklift[0]] {
            #expect(world.go(to: spot))
            var hasArrived = false
            for _ in 0..<(60 * 60) where !hasArrived {
                tick()
                hasArrived = world.robotPosition.distance(to: spot) < 4
            }
            #expect(hasArrived, "never got to \(spot.x), \(spot.y)")
        }
        #expect(world.sendHome())
        for _ in 0..<(60 * 60) where !world.isDocked { tick() }
        #expect(world.isDocked)
        #expect(stayedClear)
    }

    @Test func everyScatterKeepsFourteenCrumbsInTheRackingWhereTheRobotCanGetThem() {
        // With the racking's crumbs alone, as the other rooms' take far longer
        // to scatter than these.
        let plan = FloorPlan(
            size: plan.size, rooms: plan.rooms, walls: plan.walls, doorways: plan.doorways,
            openRooms: plan.openRooms, furniture: plan.furniture,
            dockPosition: plan.dockPosition, dockHeading: plan.dockHeading,
            parcelPosition: plan.parcelPosition, messPositions: crumbs, spills: plan.spills
        )
        let step = 4.0
        let drivable = AislesTests.drivableSpots(in: plan, step: step)
        let world = HomeWorld(plan: plan)
        func isDrivable(_ spot: HomePoint) -> Bool {
            // The corners of the grid square round the spot.
            let origin = plan.dockPosition
            let left = origin.x + ((spot.x - origin.x) / step).rounded(.down) * step
            let top = origin.y + ((spot.y - origin.y) / step).rounded(.down) * step
            return !world.isBlocked(at: spot) && [(0.0, 0.0), (step, 0), (0, step), (step, step)].contains {
                drivable.contains(HomePoint(x: left + $0.0, y: top + $0.1))
            }
        }
        for seed in UInt64(0)..<50 {
            var generator = AislesTests.SeededGenerator(state: seed)
            let spots = plan.scatteringCrumbs(using: &generator).messPositions
            #expect(spots.count == 14)
            #expect(spots.allSatisfy(racking.contains), "seed \(seed): a crumb left the racking")
            for spot in spots {
                #expect(isDrivable(spot), "seed \(seed): \(spot.x), \(spot.y) is out of reach")
                #expect(pieces.allSatisfy { distance(from: $0.footprint, to: spot) >= HomeWorld.robotRadius },
                        "seed \(seed): \(spot.x), \(spot.y) is against the furniture")
                #expect(spot.distance(to: spill.centre) > spill.radius, "seed \(seed): a crumb lies in the spill")
            }
        }
    }

    @Test func anAutoCleanCatchesEveryMessAndDocks() {
        for seed in [nil, 1, 2] as [UInt64?] {
            var fresh = plan
            if let seed {
                var generator = AislesTests.SeededGenerator(state: seed)
                fresh = plan.scatteringCrumbs(using: &generator)
            }
            let world = HomeWorld(plan: fresh)
            world.driveOff()
            world.setAutoCleaning(true)
            for _ in 0..<(60 * 300) where !world.isDocked { world.tick(dt: frame) }
            #expect(world.isDocked)
            #expect(world.isAllClean, "\(world.messes.count) left")
        }
    }

    @Test func whileShutItHoldsNoMessAndNoSpill() {
        let shut = FloorPlan.warehouse.opening(only: [.loadingBay, .aisles])
        #expect(!shut.messPositions.contains(where: racking.contains))
        #expect(shut.messPositions == Array(FloorPlan.warehouse.messPositions.prefix(24)))
        #expect(shut.spills == [Spill(centre: HomePoint(x: 110, y: 320), radius: 34)])
        #expect(HomeWorld(plan: shut).isBlocked(at: crumbs[0]))
        #expect(HomeWorld(plan: shut).isBlocked(at: HomePoint(x: 300, y: 395)))
    }

    // MARK: - The spill

    @Test func theSpillLaysPrintsAsTheLoadingBaysDoes() {
        let world = HomeWorld(plan: plan)
        // Up across its left edge, clear of its middle.
        world.place(at: HomePoint(x: spill.centre.x - 20, y: spill.centre.y + 40), heading: -.pi / 2)
        for _ in 0..<60 { world.tick(dt: frame) }
        #expect(world.spillEntryCount == 1)
        for _ in 0..<600 where world.areWheelsSticky { world.tick(dt: frame) }
        #expect(world.printsLaidCount == 6)
        #expect(world.messes.contains { $0.kind == .spill(radius: 28) })

        // Over the middle it shrinks away, and is caught.
        let caught = world.caughtCount
        world.place(at: HomePoint(x: spill.centre.x, y: spill.centre.y - 40), heading: .pi / 2)
        for _ in 0..<60 { world.tick(dt: frame) }
        #expect(!world.messes.contains { $0.kind == .spill(radius: 28) })
        #expect(world.caughtCount > caught)
        #expect(world.spillEntryCount == 2)
        // The loading bay's is still there.
        #expect(world.messes.contains { $0.kind == .spill(radius: 34) })
    }

    @Test func theRobotGetsPastTheSpillAboveItAndToItsRight() {
        let c = spill.centre, r = spill.radius
        for piece in pieces { #expect(distance(from: piece.footprint, to: c) > r) }
        let lanes = [(from: HomePoint(x: c.x - 60, y: c.y - r - 24), heading: 0.0, length: 110.0),
                     (from: HomePoint(x: c.x + r + 24, y: c.y - 60), heading: Double.pi / 2, length: 70)]
        for lane in lanes {
            let world = HomeWorld(plan: plan)
            world.place(at: lane.from, heading: lane.heading)
            for _ in 0..<Int(lane.length) { world.tick(dt: frame) }
            #expect(world.robotPosition.distance(to: lane.from) > lane.length - 1)
            #expect(world.bumpCount == 0)
            #expect(world.spillEntryCount == 0)
        }
    }

    // MARK: - The parts of a rack and of the forklift

    @Test func aUnitWiderThanDeepIsLaidOutAlongItsLength() {
        let units = pieces.filter { $0.kind == .shelfUnit }.map(\.footprint)
        #expect(units.map(ShelfUnitShape.runsAcross) == [true, false])
        for unit in units {
            let uprights = ShelfUnitShape.uprights(in: unit)
            #expect(uprights.count == 6)
            #expect(isInside(ShelfUnitShape.board(in: unit), unit))
            for isUpper in [true, false] {
                let boxes = ShelfUnitShape.boxes(in: unit, isUpper: isUpper)
                #expect(boxes.count == 4)
                #expect((boxes + uprights).allSatisfy { isInside($0, unit) })
            }
        }
        // Three pairs of uprights along the wall, and the boxes in one row.
        let rack = units[0]
        #expect(Set(ShelfUnitShape.uprights(in: rack).map(\.x)) == [350, 488, 626])
        #expect(Set(ShelfUnitShape.uprights(in: rack).map(\.y)) == [270, 310])
        for isUpper in [true, false] {
            let boxes = ShelfUnitShape.boxes(in: rack, isUpper: isUpper)
            #expect(Set(boxes.map(\.y)) == [276] && Set(boxes.map(\.height)) == [32])
            #expect(zip(boxes, boxes.dropFirst()).allSatisfy { $0.maxX < $1.minX })
        }
    }

    /// Turned on its side, a unit is the same unit.
    @Test func aUnitThatRunsAcrossIsOneThatRunsDownTurned() {
        let down = HomeRect(x: 410, y: 0, width: 44, height: 190)
        let across = HomeRect(x: 0, y: 410, width: 190, height: 44)
        func turned(_ rects: [HomeRect]) -> [HomeRect] {
            rects.map { HomeRect(x: $0.y, y: $0.x, width: $0.height, height: $0.width) }
        }
        #expect(ShelfUnitShape.uprights(in: across) == turned(ShelfUnitShape.uprights(in: down)))
        for isUpper in [true, false] {
            #expect(ShelfUnitShape.boxes(in: across, isUpper: isUpper)
                    == turned(ShelfUnitShape.boxes(in: down, isUpper: isUpper)))
        }
        // The aisles' own units: uprights at both ends and the middle, and a
        // column of boxes down the map.
        #expect(ShelfUnitShape.uprights(in: down).map(\.y) == [0, 0, 93, 93, 186, 186])
        #expect(ShelfUnitShape.boxes(in: down, isUpper: true).allSatisfy { $0.x == 416 && $0.width == 32 })
    }

    @Test func theForkliftsPartsLieInsideItWithTheForksInFront() {
        let f = forklift
        let forks = ForkliftShape.forks(in: f), rails = ForkliftShape.mastRails(in: f)
        let body = ForkliftShape.body(in: f), seat = ForkliftShape.seat(in: f)
        let weight = ForkliftShape.counterweight(in: f), wheels = ForkliftShape.wheels(in: f)
        #expect(forks.count == 2 && rails.count == 2 && wheels.count == 4)
        for part in forks + rails + wheels + [ForkliftShape.mastBar(in: f), body, weight, seat.cushion, seat.back] {
            #expect(isInside(part, f))
        }
        #expect(isInside(weight, body) && isInside(seat.cushion, body) && isInside(seat.back, body))
        #expect(forks.allSatisfy { $0.minX == f.minX && $0.maxX <= rails[0].minX })
        #expect(rails.allSatisfy { $0.maxX <= body.minX })
        #expect(seat.cushion.maxX <= seat.back.minX && seat.back.maxX <= weight.minX)
        #expect(forks[0].maxY < forks[1].minY)
    }
}

/// The garage once its car bay is earned: the parked car with a lane all the
/// way round it, the tyres, the oil spill and the crumbs.
@MainActor
struct CarBayTests {

    private let frame = 1.0 / 60
    private let plan = FloorPlan.garage.opening(only: [.carBay])

    private var bay: HomeRect { plan.rooms.first { $0.kind == .carBay }!.frame }
    private var car: HomeRect { plan.furniture.first { $0.kind == .car }!.footprint }
    private var oil: Spill { plan.spills[0] }

    /// Open floor on each side of the car: left, ahead, right and behind.
    private var roundTheCar: [HomePoint] {
        [HomePoint(x: car.minX - 45, y: car.center.y), HomePoint(x: car.center.x, y: car.minY - 45),
         HomePoint(x: car.maxX + 45, y: car.center.y), HomePoint(x: car.center.x, y: car.maxY + 20)]
    }

    private func distance(from piece: HomeRect, to point: HomePoint) -> Double {
        piece.closestPoint(to: point).distance(to: point)
    }

    /// Ticks until the robot has backed onto its dock.
    private func runUntilDocked(_ world: HomeWorld) {
        for _ in 0..<(60 * 300) where !world.isDocked { world.tick(dt: frame) }
    }

    // MARK: - The plan

    @Test func theGarageIsLaidOutAsThreeRooms() {
        let garage = FloorPlan.garage
        #expect(garage.place == .garage)
        #expect(Place.garage.plan == garage)
        #expect(garage.size == HomePoint(x: 880, y: 520))
        #expect(garage.rooms == [
            HomeRoom(kind: .carBay, frame: HomeRect(x: 0, y: 0, width: 300, height: 520)),
            HomeRoom(kind: .workshop, frame: HomeRect(x: 300, y: 0, width: 580, height: 270)),
            HomeRoom(kind: .storage, frame: HomeRect(x: 300, y: 270, width: 580, height: 250)),
        ])
        #expect(garage.walls == FloorPlan.warehouse.walls)
        #expect(garage.doorways == [
            HomeDoorway(room: .workshop, span: HomeWall(start: HomePoint(x: 300, y: 100), end: HomePoint(x: 300, y: 170))),
            HomeDoorway(room: .storage, span: HomeWall(start: HomePoint(x: 300, y: 360), end: HomePoint(x: 300, y: 430))),
        ])
        // The car bay's own come first, then the workshop's and the storage's.
        #expect(garage.furniture.prefix(3) == [
            Furniture(kind: .car, footprint: HomeRect(x: 95, y: 130, width: 110, height: 220)),
            Furniture(kind: .tyreStack, footprint: HomeRect(x: 30, y: 30, width: 56, height: 56)),
            Furniture(kind: .tyreStack, footprint: HomeRect(x: 220, y: 24, width: 56, height: 56)),
        ])
        #expect(garage.dockPosition == HomePoint(x: 24, y: 470))
        #expect(garage.dockHeading == 0)
        #expect(garage.parcelPosition == HomePoint(x: 20, y: 425))
        #expect(garage.messPositions.prefix(10) == [
            HomePoint(x: 110, y: 50), HomePoint(x: 122, y: 60), HomePoint(x: 108, y: 66),
            HomePoint(x: 40, y: 220), HomePoint(x: 50, y: 232),
            HomePoint(x: 250, y: 240), HomePoint(x: 262, y: 250), HomePoint(x: 248, y: 256),
            HomePoint(x: 240, y: 470), HomePoint(x: 252, y: 480),
        ])
        #expect(garage.spills.first == Spill(centre: HomePoint(x: 150, y: 420), radius: 30))
    }

    @Test func theOtherTwoRoomsAreShutWithNoMessInThem() {
        #expect(plan.closedDoorways.map(\.room) == [.workshop, .storage])
        #expect(plan.openRooms == [.carBay])
        // The car bay keeps all of its own.
        #expect(plan.messPositions == Array(FloorPlan.garage.messPositions.prefix(10)))
        #expect(plan.messPositions.allSatisfy(bay.contains))
        #expect(plan.spills == [Spill(centre: HomePoint(x: 150, y: 420), radius: 30)])
        #expect(plan.furniture.filter { bay.contains($0.footprint.center) }.map(\.kind) == [.car, .tyreStack, .tyreStack])
        let world = HomeWorld(plan: plan)
        for spot in [HomePoint(x: 300, y: 135), HomePoint(x: 300, y: 395), HomePoint(x: 600, y: 150),
                     HomePoint(x: 600, y: 400)] {
            #expect(world.isBlocked(at: spot))
        }
    }

    @Test func everyGapTheRobotPassesIsAtLeast36Wide() {
        func rect(_ wall: HomeWall) -> HomeRect {
            HomeRect(x: min(wall.start.x, wall.end.x), y: min(wall.start.y, wall.end.y),
                     width: abs(wall.end.x - wall.start.x), height: abs(wall.end.y - wall.start.y))
        }
        func gap(_ a: HomeRect, _ b: HomeRect) -> Double {
            HomePoint(x: max(0, a.minX - b.maxX, b.minX - a.maxX), y: max(0, a.minY - b.maxY, b.minY - a.maxY)).length
        }
        let pieces = plan.furniture.map(\.footprint)
        let barriers = (plan.walls + plan.closedDoorways.map(\.span)).map(rect)
        for (index, piece) in pieces.enumerated() {
            for other in pieces[(index + 1)...] + barriers + [plan.parcelFootprint] {
                // Narrower than the robot is no way through at all.
                let width = gap(piece, other)
                #expect(width < 2 * HomeWorld.robotRadius || width >= 36,
                        "a gap of \(width) by the piece at \(piece.x), \(piece.y) is a squeeze")
            }
        }
        // The car's own lanes.
        #expect(car.minX - bay.minX == 95 && bay.maxX - car.maxX == 95)
    }

    @Test func theOilLiesOnOpenFloorWithRoomToPass() {
        let c = oil.centre, r = oil.radius
        for piece in plan.furniture { #expect(distance(from: piece.footprint, to: c) > r) }
        #expect(distance(from: plan.parcelFootprint, to: c) > r)
        #expect(plan.dockApproach.distance(to: c) > r + HomeWorld.robotRadius)
        // The robot drives past it on the left, on the right and below.
        let clear = r + HomeWorld.robotRadius + 4
        let lanes = [(from: HomePoint(x: c.x - clear, y: c.y - 40), heading: Double.pi / 2),
                     (from: HomePoint(x: c.x + clear, y: c.y - 40), heading: Double.pi / 2),
                     (from: HomePoint(x: c.x - 40, y: c.y + clear), heading: 0)]
        for lane in lanes {
            let world = HomeWorld(plan: plan)
            world.place(at: lane.from, heading: lane.heading)
            for _ in 0..<80 { world.tick(dt: frame) }
            #expect(world.bumpCount == 0)
            #expect(world.spillEntryCount == 0)
        }
    }

    // MARK: - Driving in it

    @Test func aRouteLeadsFromTheDockToEveryCrumbAndTheOilAndBack() throws {
        for spot in plan.messPositions + [oil.centre] {
            let world = HomeWorld(plan: plan)
            #expect(world.canReach(spot), "\(spot.x), \(spot.y) is out of reach")
            let route = try #require(world.route(to: spot))
            #expect(route.last == spot)
            world.place(at: spot, heading: 0)
            #expect(world.sendHome(), "no way home from \(spot.x), \(spot.y)")
            for _ in 0..<(60 * 60) where !world.isDocked { world.tick(dt: frame) }
            #expect(world.isDocked)
        }
    }

    @Test func theRobotDrivesAllTheWayRoundTheCarAndHome() {
        let world = HomeWorld(plan: plan)
        world.driveOff()
        var stayedClear = true
        func tick() {
            world.tick(dt: frame)
            stayedClear = stayedClear && plan.furniture.allSatisfy {
                distance(from: $0.footprint, to: world.robotPosition) >= HomeWorld.robotRadius - 1e-9
            }
        }
        for spot in roundTheCar + [roundTheCar[0]] {
            #expect(world.go(to: spot))
            var hasArrived = false
            for _ in 0..<(60 * 60) where !hasArrived {
                tick()
                hasArrived = world.robotPosition.distance(to: spot) < 4
            }
            #expect(hasArrived, "never got to \(spot.x), \(spot.y)")
        }
        #expect(world.sendHome())
        for _ in 0..<(60 * 60) where !world.isDocked { tick() }
        #expect(world.isDocked)
        #expect(stayedClear)
    }

    /// Into the car's side and up into the first stack of tyres.
    @Test func bumpingTheCarOrTheTyresTurnsTheRobotAway() {
        for (start, heading) in [(HomePoint(x: 60, y: 240), 0.0), (HomePoint(x: 58, y: 120), -Double.pi / 2)] {
            let world = HomeWorld(plan: plan)
            world.place(at: start, heading: heading)
            for _ in 0..<60 where world.bumpCount == 0 { world.tick(dt: frame) }
            #expect(world.bumpCount == 1)
            #expect(HomePoint(angle: world.heading).dot(HomePoint(angle: heading)) < 0)
        }
    }

    // MARK: - Cleaning it

    @Test func theOilLaysPrintsLikeAnySpillAndAMopWipesItUp() {
        for mops in [false, true] {
            let world = HomeWorld(plan: plan, mops: mops)
            // Across its lower edge, clear of its middle.
            world.place(at: oil.centre + HomePoint(x: -40, y: 22), heading: 0)
            for _ in 0..<120 { world.tick(dt: frame) }
            #expect(world.spillEntryCount == 1)
            #expect((world.printsLaidCount > 0) == !mops)
            #expect(world.messes.contains { $0.kind == .spill(radius: 30) } == !mops)
        }
    }

    /// Whether `spot` is where the parked robot stands, under the charging pad.
    private func isUnderThePad(_ spot: HomePoint) -> Bool {
        spot.distance(to: plan.dockPosition) <= HomeWorld.robotRadius
    }

    private func printSpots(in world: HomeWorld) -> [HomePoint] {
        world.messes.compactMap { if case .wheelPrint = $0.kind { $0.position } else { nil } }
    }

    /// Drives a robot with no mop across the oil's lower edge, the way
    /// `heading` points, and presses home `wait` frames after it has left the
    /// oil. Returns the world with the robot parked, and every spot on the way
    /// where its sticky wheels were due to lay a print.
    private func tripHomeFromTheOil(heading: Double, wait: Int) -> (world: HomeWorld, due: [HomePoint]) {
        let world = HomeWorld(plan: plan, mops: false)
        world.place(at: oil.centre + HomePoint(angle: heading) * -40 + HomePoint(x: 0, y: 22), heading: heading)
        var due: [HomePoint] = []
        // How far the robot has driven since it was last in the oil.
        var travelled: Double?
        func tick() {
            let before = world.robotPosition
            world.tick(dt: frame)
            if world.messes.contains(where: { $0.kind == .spill(radius: oil.radius) }),
               world.robotPosition.distance(to: oil.centre) <= oil.radius {
                travelled = 0
            } else if let start = travelled {
                let moved = world.robotPosition.distance(to: before)
                let next = ((start / HomeWorld.printSpacing).rounded(.down) + 1) * HomeWorld.printSpacing
                if next <= start + moved, next <= HomeWorld.stickyDistance {
                    due.append(before + (world.robotPosition - before) * ((next - start) / moved))
                }
                travelled = start + moved
            }
        }
        for _ in 0..<600 where travelled == nil || travelled == 0 { tick() }
        for _ in 0..<wait { tick() }
        world.pressHome()
        for _ in 0..<(60 * 60) where !world.isDocked { tick() }
        return (world, due)
    }

    @Test func aTripHomeStraightFromTheOilLeavesNoPrintUnderThePad() {
        for heading in [0, Double.pi] {
            var dueUnderThePad = 0
            // Up to a second and a half after leaving the oil.
            for wait in stride(from: 0, through: 90, by: 3) {
                let (world, due) = tripHomeFromTheOil(heading: heading, wait: wait)
                #expect(world.isParked)
                #expect(!printSpots(in: world).contains(where: isUnderThePad), "a print under the pad after \(wait) frames")
                // Every print due anywhere else was laid, and only those count.
                #expect(world.printsLaidCount == due.filter { !isUnderThePad($0) }.count, "after \(wait) frames")
                dueUnderThePad += due.filter(isUnderThePad).count
            }
            #expect(dueUnderThePad > 0, "no trip had a print due under the pad")
        }
    }

    @Test func aCleanCanBeFinishedAfterATripHomeWithAPrintDueUnderThePad() {
        let (world, due) = tripHomeFromTheOil(heading: .pi, wait: 0)
        #expect(due.contains(where: isUnderThePad))
        #expect(world.isParked)
        world.driveOff()
        // To everything the player can see, one after the other.
        for _ in 0..<60 {
            guard let mess = world.messes.first(where: { !isUnderThePad($0.position) }) else { break }
            #expect(world.go(to: mess.position))
            for _ in 0..<(60 * 60) where world.messes.contains(mess) { world.tick(dt: frame) }
        }
        #expect(world.isAllClean, "\(world.messes.count) left")
        runUntilDocked(world)
        #expect(world.isDocked && !world.isParked)
    }

    @Test func everyScatterKeepsTenCrumbsInTheCarBayWhereTheRobotCanGetThem() {
        let world = HomeWorld(plan: plan)
        for seed in UInt64(0)..<50 {
            var generator = AislesTests.SeededGenerator(state: seed)
            let spots = plan.scatteringCrumbs(using: &generator).messPositions
            #expect(spots.count == 10)
            #expect(spots.allSatisfy(bay.contains), "seed \(seed): a crumb left the car bay")
            #expect(Set(spots).isDisjoint(with: plan.messPositions), "seed \(seed): a crumb found no fresh spot")
            for spot in spots {
                #expect(world.canReach(spot), "seed \(seed): \(spot.x), \(spot.y) is out of reach")
                #expect(plan.furniture.allSatisfy { distance(from: $0.footprint, to: spot) >= HomeWorld.robotRadius },
                        "seed \(seed): \(spot.x), \(spot.y) is against the car or the tyres")
                #expect(spot.distance(to: oil.centre) > oil.radius, "seed \(seed): a crumb lies in the oil")
            }
        }
    }

    @Test func anAutoCleanCatchesEveryMessAndDocks() {
        for seed in [nil, 1, 2, 3] as [UInt64?] {
            var fresh = plan
            if let seed {
                var generator = AislesTests.SeededGenerator(state: seed)
                fresh = plan.scatteringCrumbs(using: &generator)
            }
            let world = HomeWorld(plan: fresh)
            world.driveOff()
            world.setAutoCleaning(true)
            runUntilDocked(world)
            #expect(world.isDocked)
            #expect(world.isAllClean, "\(world.messes.count) left")
            #expect(world.binLevel == 1)
        }
    }

    /// Sent to each mess in turn from the map, as the player would.
    @Test func everyMessCanBeCleanedByHand() {
        let world = HomeWorld(plan: plan)
        world.driveOff()
        while let mess = world.messes.first {
            guard world.go(to: mess.position) else { break }
            for _ in 0..<(60 * 60) where world.messes.contains(mess) { world.tick(dt: frame) }
            guard !world.messes.contains(mess) else { break }
        }
        #expect(world.isAllClean, "\(world.messes.count) left")
        runUntilDocked(world)
        #expect(world.isDocked)
    }

    // MARK: - The parts of the car

    @Test func theCarsPartsLieInsideItWithTheBonnetInFront() {
        let f = car
        let body = CarShape.body(in: f), windows = CarShape.windows(in: f), roof = CarShape.roof(in: f)
        let wheels = CarShape.wheels(in: f)
        func isInside(_ part: HomeRect, _ whole: HomeRect) -> Bool {
            part.width > 0 && part.height > 0 && part.minX >= whole.minX && part.maxX <= whole.maxX
                && part.minY >= whole.minY && part.maxY <= whole.maxY
        }
        #expect(wheels.count == 4)
        #expect((wheels + [body]).allSatisfy { isInside($0, f) })
        #expect(isInside(windows, body) && isInside(roof, windows))
        // Its nose is up the map: more of the body in front of the windows
        // than behind them.
        #expect(windows.minY - body.minY > body.maxY - windows.maxY)
        // The wheels stand out from the body's sides.
        #expect(wheels.filter { $0.minX < body.minX }.count == 2 && wheels.filter { $0.maxX > body.maxX }.count == 2)
        // Each corner fits twice along both sides.
        for (part, corner) in [(body, CarShape.bodyCorner), (windows, CarShape.windowCorner), (roof, CarShape.roofCorner)] {
            #expect(2 * corner < min(part.width, part.height))
        }
    }
}

/// The garage once its workshop is earned as well: the workbench and its
/// stool, the tool chest, the saw table to drive around and the crumbs.
@MainActor
struct WorkshopTests {

    private let frame = 1.0 / 60
    private let plan = FloorPlan.garage.opening(only: [.carBay, .workshop])

    private var workshop: HomeRect { plan.rooms.first { $0.kind == .workshop }!.frame }
    private var pieces: [Furniture] { plan.furniture.filter { workshop.contains($0.footprint.center) } }
    private var crumbs: [HomePoint] { plan.messPositions.filter(workshop.contains) }

    private func footprint(of kind: FurnitureKind) -> HomeRect { pieces.first { $0.kind == kind }!.footprint }

    /// Open floor on each side of the saw table: left, above, right and below.
    private var roundTheSawTable: [HomePoint] {
        let f = footprint(of: .sawTable)
        return [HomePoint(x: f.minX - 40, y: f.center.y), HomePoint(x: f.center.x, y: f.minY - 32),
                HomePoint(x: f.maxX + 40, y: f.center.y), HomePoint(x: f.center.x, y: f.maxY + 25)]
    }

    private func distance(from piece: HomeRect, to point: HomePoint) -> Double {
        piece.closestPoint(to: point).distance(to: point)
    }

    private func isInside(_ part: HomeRect, _ footprint: HomeRect) -> Bool {
        part.width > 0 && part.height > 0 && part.minX >= footprint.minX && part.maxX <= footprint.maxX
            && part.minY >= footprint.minY && part.maxY <= footprint.maxY
    }

    /// The gap between two upright rectangles, 0 when they touch or overlap.
    private func gap(_ a: HomeRect, _ b: HomeRect) -> Double {
        HomePoint(x: max(0, a.minX - b.maxX, b.minX - a.maxX), y: max(0, a.minY - b.maxY, b.minY - a.maxY)).length
    }

    // MARK: - The plan

    @Test func itsFurnitureAndCrumbsAreWhereTheyBelong() {
        #expect(pieces == [
            Furniture(kind: .workbench, footprint: HomeRect(x: 420, y: 0, width: 300, height: 50)),
            Furniture(kind: .stool, footprint: HomeRect(x: 520, y: 50, width: 36, height: 36)),
            Furniture(kind: .toolChest, footprint: HomeRect(x: 826, y: 90, width: 54, height: 90)),
            Furniture(kind: .sawTable, footprint: HomeRect(x: 560, y: 150, width: 120, height: 70)),
        ])
        #expect(crumbs == [
            HomePoint(x: 340, y: 130), HomePoint(x: 352, y: 142),
            HomePoint(x: 450, y: 80), HomePoint(x: 462, y: 92), HomePoint(x: 448, y: 98),
            HomePoint(x: 520, y: 190), HomePoint(x: 530, y: 202),
            HomePoint(x: 600, y: 244), HomePoint(x: 614, y: 250),
            HomePoint(x: 760, y: 120), HomePoint(x: 772, y: 132), HomePoint(x: 758, y: 140),
            HomePoint(x: 840, y: 230), HomePoint(x: 850, y: 242),
        ])
        #expect(!plan.spills.contains { workshop.contains($0.centre) })
        // The storage's mess comes after it and is left out while it is shut.
        #expect(plan.messPositions == Array(FloorPlan.garage.messPositions.prefix(24)))
        #expect(plan.spills.count == 1)
    }

    @Test func itsDoorIsOpenAndTheStorageStaysShut() {
        #expect(plan.closedDoorways.map(\.room) == [.storage])
        let world = HomeWorld(plan: plan)
        #expect(!world.isBlocked(at: HomePoint(x: 300, y: 135)))
        #expect(world.isBlocked(at: HomePoint(x: 300, y: 395)))
        #expect(world.isBlocked(at: HomePoint(x: 600, y: 400)))
    }

    @Test func whileShutItHoldsNoMess() {
        let shut = FloorPlan.garage.opening(only: [.carBay])
        #expect(!shut.messPositions.contains(where: workshop.contains))
        let world = HomeWorld(plan: shut)
        #expect(world.isBlocked(at: HomePoint(x: 300, y: 135)))
        #expect(crumbs.allSatisfy { !world.canReach($0) })
    }

    @Test func everyGapTheRobotPassesIsAtLeast36Wide() {
        func rect(_ wall: HomeWall) -> HomeRect {
            HomeRect(x: min(wall.start.x, wall.end.x), y: min(wall.start.y, wall.end.y),
                     width: abs(wall.end.x - wall.start.x), height: abs(wall.end.y - wall.start.y))
        }
        let footprints = pieces.map(\.footprint)
        let barriers = (plan.walls + plan.closedDoorways.map(\.span)).map(rect)
        for (index, piece) in footprints.enumerated() {
            for other in footprints[(index + 1)...] + barriers {
                // Narrower than the robot is no way through at all.
                let width = gap(piece, other)
                #expect(width < 2 * HomeWorld.robotRadius || width >= 36,
                        "a gap of \(width) by the piece at \(piece.x), \(piece.y) is a squeeze")
            }
        }
        // The stool is tucked against the workbench, and the saw table has
        // floor on every side.
        let table = footprint(of: .sawTable)
        #expect(gap(footprint(of: .stool), footprint(of: .workbench)) == 0)
        #expect(table.minY - footprint(of: .stool).maxY == 64)
        #expect(workshop.maxY - table.maxY == 50)
    }

    // MARK: - Driving in it

    @Test func aRouteLeadsFromTheDockToEveryCrumbAndEachSideOfTheSawTable() throws {
        let world = HomeWorld(plan: plan)
        for spot in crumbs + roundTheSawTable {
            #expect(world.canReach(spot), "\(spot.x), \(spot.y) is out of reach")
            let route = try #require(world.route(to: spot))
            #expect(route.last == spot)
        }
    }

    @Test func theRobotDrivesAllTheWayRoundTheSawTableAndHome() {
        let world = HomeWorld(plan: plan)
        world.driveOff()
        var stayedClear = true
        func tick() {
            world.tick(dt: frame)
            stayedClear = stayedClear && plan.furniture.allSatisfy {
                distance(from: $0.footprint, to: world.robotPosition) >= HomeWorld.robotRadius - 1e-9
            }
        }
        for spot in roundTheSawTable + [roundTheSawTable[0]] {
            #expect(world.go(to: spot))
            var hasArrived = false
            for _ in 0..<(60 * 60) where !hasArrived {
                tick()
                hasArrived = world.robotPosition.distance(to: spot) < 4
            }
            #expect(hasArrived, "never got to \(spot.x), \(spot.y)")
        }
        #expect(world.sendHome())
        for _ in 0..<(60 * 60) where !world.isDocked { tick() }
        #expect(world.isDocked)
        #expect(stayedClear)
    }

    /// Up into the workbench and the stool, and across into the tool chest and
    /// the saw table.
    @Test func bumpingAnyPieceTurnsTheRobotAway() {
        let starts = [(HomePoint(x: 640, y: 90), -Double.pi / 2), (HomePoint(x: 538, y: 120), -Double.pi / 2),
                      (HomePoint(x: 790, y: 135), 0.0), (HomePoint(x: 520, y: 185), 0.0)]
        for (start, heading) in starts {
            let world = HomeWorld(plan: plan)
            world.place(at: start, heading: heading)
            for _ in 0..<60 where world.bumpCount == 0 { world.tick(dt: frame) }
            #expect(world.bumpCount == 1)
            #expect(HomePoint(angle: world.heading).dot(HomePoint(angle: heading)) < 0)
        }
    }

    // MARK: - Cleaning it

    @Test func everyScatterKeepsFourteenCrumbsInTheWorkshopWhereTheRobotCanGetThem() {
        // With the workshop's crumbs alone, as the car bay's have their own
        // test.
        let plan = FloorPlan(
            size: plan.size, rooms: plan.rooms, walls: plan.walls, doorways: plan.doorways,
            openRooms: plan.openRooms, furniture: plan.furniture,
            dockPosition: plan.dockPosition, dockHeading: plan.dockHeading,
            parcelPosition: plan.parcelPosition, messPositions: crumbs, spills: plan.spills
        )
        let world = HomeWorld(plan: plan)
        for seed in UInt64(0)..<50 {
            var generator = AislesTests.SeededGenerator(state: seed)
            let spots = plan.scatteringCrumbs(using: &generator).messPositions
            #expect(spots.count == 14)
            #expect(spots.allSatisfy(workshop.contains), "seed \(seed): a crumb left the workshop")
            #expect(Set(spots).isDisjoint(with: crumbs), "seed \(seed): a crumb found no fresh spot")
            for spot in spots {
                #expect(world.canReach(spot), "seed \(seed): \(spot.x), \(spot.y) is out of reach")
                #expect(pieces.allSatisfy { distance(from: $0.footprint, to: spot) >= HomeWorld.robotRadius },
                        "seed \(seed): \(spot.x), \(spot.y) is against the furniture")
            }
        }
    }

    @Test func anAutoCleanCatchesEveryMessAndDocks() {
        for seed in [nil, 1, 2] as [UInt64?] {
            var fresh = plan
            if let seed {
                var generator = AislesTests.SeededGenerator(state: seed)
                fresh = plan.scatteringCrumbs(using: &generator)
            }
            let world = HomeWorld(plan: fresh)
            world.driveOff()
            world.setAutoCleaning(true)
            for _ in 0..<(60 * 300) where !world.isDocked { world.tick(dt: frame) }
            #expect(world.isDocked)
            #expect(world.isAllClean, "\(world.messes.count) left")
        }
    }

    /// Sent to each mess in turn from the map, as the player would.
    @Test func everyMessCanBeCleanedByHand() {
        let world = HomeWorld(plan: plan)
        world.driveOff()
        while let mess = world.messes.first {
            guard world.go(to: mess.position) else { break }
            for _ in 0..<(60 * 60) where world.messes.contains(mess) { world.tick(dt: frame) }
            guard !world.messes.contains(mess) else { break }
        }
        #expect(world.isAllClean, "\(world.messes.count) left")
    }

    // MARK: - The parts of its furniture

    @Test func theWorkbenchsPartsLieInsideItWithTheViceAtTheFrontOfOneEnd() {
        let f = footprint(of: .workbench)
        let vice = WorkbenchShape.vice(in: f), legs = WorkbenchShape.legs(in: f)
        #expect(legs.count == 6 && vice.jaws.count == 2)
        #expect((legs + vice.jaws + [vice.slide]).allSatisfy { isInside($0, f) })
        #expect(vice.jaws.allSatisfy { $0.maxX < f.minX + f.width / 4 && $0.minY > f.center.y })
        // The slide fills the gap from one jaw to the other.
        #expect(vice.jaws[0].maxY == vice.slide.minY && vice.slide.maxY == vice.jaws[1].minY)
    }

    @Test func theToolChestsPartsLieInsideItWithTheHandlesInFront() {
        let f = footprint(of: .toolChest)
        let cabinet = ToolChestShape.cabinet(in: f), lid = ToolChestShape.lid(in: f)
        let drawer = ToolChestShape.drawer(in: f), handle = ToolChestShape.handle(in: f)
        let wheels = ToolChestShape.wheels(in: f)
        #expect(wheels.count == 4)
        #expect(([cabinet, drawer, handle]).allSatisfy { isInside($0, f) })
        #expect((wheels + [lid]).allSatisfy { isInside($0, cabinet) })
        // Its back is to the right wall and its front to the room.
        #expect(cabinet.maxX == workshop.maxX)
        #expect(handle.maxX == drawer.minX && drawer.maxX == cabinet.minX)
    }

    @Test func theSawTablesBladeStandsInTheSlotInItsMiddle() {
        let f = footprint(of: .sawTable)
        let blade = SawTableShape.blade(in: f), slot = SawTableShape.slot(in: f)
        #expect(SawTableShape.legs(in: f).count == 4)
        #expect(SawTableShape.legs(in: f).allSatisfy { isInside($0, f) })
        #expect(isInside(blade, slot) && isInside(slot, f) && isInside(SawTableShape.housing(in: f), f))
        #expect(isInside(blade, SawTableShape.housing(in: f)))
        #expect(blade.center == f.center)
        #expect(blade.height == SawTableShape.bladeDiameter && blade.width < 5)
    }
}

/// The garage once its storage is earned as well, with every room open: the
/// shelf unit, the bikes, the mower to drive around, the paint tins, the spill
/// of paint and the crumbs.
@MainActor
struct StorageTests {

    private let frame = 1.0 / 60
    private let plan = FloorPlan.garage.opening(only: [.carBay, .workshop, .storage])

    private var storage: HomeRect { plan.rooms.first { $0.kind == .storage }!.frame }
    private var pieces: [Furniture] { plan.furniture.filter { storage.contains($0.footprint.center) } }
    private var crumbs: [HomePoint] { plan.messPositions.filter(storage.contains) }
    private var paint: Spill { plan.spills.first { storage.contains($0.centre) }! }

    private func footprint(of kind: FurnitureKind) -> HomeRect { pieces.first { $0.kind == kind }!.footprint }

    /// Open floor on each side of the mower: left, above, right and below.
    private var roundTheMower: [HomePoint] {
        let f = footprint(of: .mower)
        return [HomePoint(x: f.minX - 36, y: f.center.y), HomePoint(x: f.center.x, y: f.minY - 35),
                HomePoint(x: f.maxX + 30, y: f.center.y), HomePoint(x: f.center.x, y: f.maxY + 23)]
    }

    private func distance(from piece: HomeRect, to point: HomePoint) -> Double {
        piece.closestPoint(to: point).distance(to: point)
    }

    private func isInside(_ part: HomeRect, _ footprint: HomeRect) -> Bool {
        part.width > 0 && part.height > 0 && part.minX >= footprint.minX && part.maxX <= footprint.maxX
            && part.minY >= footprint.minY && part.maxY <= footprint.maxY
    }

    /// The gap between two upright rectangles, 0 when they touch or overlap.
    private func gap(_ a: HomeRect, _ b: HomeRect) -> Double {
        HomePoint(x: max(0, a.minX - b.maxX, b.minX - a.maxX), y: max(0, a.minY - b.maxY, b.minY - a.maxY)).length
    }

    // MARK: - The plan

    @Test func itsFurnitureCrumbsAndPaintAreWhereTheyBelong() {
        #expect(pieces == [
            Furniture(kind: .shelfUnit, footprint: HomeRect(x: 420, y: 476, width: 280, height: 44)),
            Furniture(kind: .bikes, footprint: HomeRect(x: 380, y: 270, width: 130, height: 50)),
            Furniture(kind: .mower, footprint: HomeRect(x: 600, y: 340, width: 70, height: 90)),
            Furniture(kind: .paintTins, footprint: HomeRect(x: 830, y: 290, width: 50, height: 50)),
        ])
        #expect(crumbs == [
            HomePoint(x: 340, y: 395), HomePoint(x: 352, y: 407),
            HomePoint(x: 400, y: 345), HomePoint(x: 412, y: 357), HomePoint(x: 398, y: 363),
            HomePoint(x: 470, y: 440), HomePoint(x: 482, y: 448),
            HomePoint(x: 550, y: 380), HomePoint(x: 560, y: 392),
            HomePoint(x: 640, y: 300), HomePoint(x: 652, y: 310),
            HomePoint(x: 800, y: 360), HomePoint(x: 812, y: 372), HomePoint(x: 798, y: 378),
        ])
        #expect(paint == Spill(centre: HomePoint(x: 770, y: 430), radius: 28))
        #expect(crumbs.allSatisfy { $0.distance(to: paint.centre) > paint.radius })
        // Its shelf unit is laid out along its length, as the racking's top
        // one is.
        let shelf = footprint(of: .shelfUnit)
        #expect(ShelfUnitShape.runsAcross(shelf))
        #expect(Set(ShelfUnitShape.boxes(in: shelf, isUpper: true).map(\.y)).count == 1)
    }

    @Test func withItEarnedNoDoorOfTheGarageIsShut() {
        #expect(plan == FloorPlan.garage)
        #expect(plan.closedDoorways.isEmpty)
        #expect(!HomeWorld(plan: plan).isBlocked(at: HomePoint(x: 300, y: 395)))
    }

    @Test func whileShutItHoldsNoMessAndNoPaint() {
        let shut = FloorPlan.garage.opening(only: [.carBay, .workshop])
        #expect(shut.messPositions == Array(FloorPlan.garage.messPositions.prefix(24)))
        #expect(!shut.messPositions.contains(where: storage.contains))
        #expect(shut.spills == [Spill(centre: HomePoint(x: 150, y: 420), radius: 30)])
        let world = HomeWorld(plan: shut)
        #expect(world.isBlocked(at: HomePoint(x: 300, y: 395)))
        #expect((crumbs + [paint.centre]).allSatisfy { !world.canReach($0) })
    }

    @Test func everyGapTheRobotPassesIsAtLeast36Wide() {
        func rect(_ wall: HomeWall) -> HomeRect {
            HomeRect(x: min(wall.start.x, wall.end.x), y: min(wall.start.y, wall.end.y),
                     width: abs(wall.end.x - wall.start.x), height: abs(wall.end.y - wall.start.y))
        }
        let footprints = pieces.map(\.footprint)
        for (index, piece) in footprints.enumerated() {
            for other in footprints[(index + 1)...] + plan.walls.map(rect) {
                // Narrower than the robot is no way through at all.
                let width = gap(piece, other)
                #expect(width < 2 * HomeWorld.robotRadius || width >= 36,
                        "a gap of \(width) by the piece at \(piece.x), \(piece.y) is a squeeze")
            }
        }
        // The mower has floor on every side.
        let mower = footprint(of: .mower)
        #expect(mower.minY - storage.minY == 70)
        #expect(footprint(of: .shelfUnit).minY - mower.maxY == 46)
    }

    // MARK: - Driving in it

    @Test func aRouteLeadsFromTheDockToEveryCrumbThePaintAndEachSideOfTheMower() throws {
        let world = HomeWorld(plan: plan)
        for spot in crumbs + [paint.centre] + roundTheMower {
            #expect(world.canReach(spot), "\(spot.x), \(spot.y) is out of reach")
            let route = try #require(world.route(to: spot))
            #expect(route.last == spot)
        }
    }

    @Test func theRobotDrivesAllTheWayRoundTheMowerAndHome() {
        let world = HomeWorld(plan: plan)
        world.driveOff()
        var stayedClear = true
        func tick() {
            world.tick(dt: frame)
            stayedClear = stayedClear && plan.furniture.allSatisfy {
                distance(from: $0.footprint, to: world.robotPosition) >= HomeWorld.robotRadius - 1e-9
            }
        }
        for spot in roundTheMower + [roundTheMower[0]] {
            #expect(world.go(to: spot))
            var hasArrived = false
            for _ in 0..<(60 * 60) where !hasArrived {
                tick()
                hasArrived = world.robotPosition.distance(to: spot) < 4
            }
            #expect(hasArrived, "never got to \(spot.x), \(spot.y)")
        }
        #expect(world.sendHome())
        for _ in 0..<(60 * 60) where !world.isDocked { tick() }
        #expect(world.isDocked)
        #expect(stayedClear)
    }

    /// Up into the bikes, across into the mower and the paint tins, and down
    /// into the shelf unit.
    @Test func bumpingAnyPieceTurnsTheRobotAway() {
        let starts = [(HomePoint(x: 440, y: 350), -Double.pi / 2), (HomePoint(x: 560, y: 385), 0.0),
                      (HomePoint(x: 795, y: 315), 0.0), (HomePoint(x: 540, y: 440), Double.pi / 2)]
        for (start, heading) in starts {
            let world = HomeWorld(plan: plan)
            world.place(at: start, heading: heading)
            for _ in 0..<60 where world.bumpCount == 0 { world.tick(dt: frame) }
            #expect(world.bumpCount == 1)
            #expect(HomePoint(angle: world.heading).dot(HomePoint(angle: heading)) < 0)
        }
    }

    // MARK: - The paint

    /// Over the same part of each, the paint and the car bay's oil do the same.
    @Test func thePaintLaysPrintsAsTheOilDoesAndAMopWipesItUp() throws {
        let oil = try #require(FloorPlan.garage.spills.first)
        for mops in [false, true] {
            let worlds = [oil, paint].map { spill -> HomeWorld in
                let world = HomeWorld(plan: plan, mops: mops)
                // Across its lower edge, clear of its middle.
                world.place(at: spill.centre + HomePoint(x: -40, y: spill.radius - 8), heading: 0)
                for _ in 0..<90 { world.tick(dt: frame) }
                return world
            }
            for (world, spill) in zip(worlds, [oil, paint]) {
                #expect(world.bumpCount == 0)
                #expect(world.spillEntryCount == 1)
                #expect((world.printsLaidCount > 0) == !mops)
                #expect(world.areWheelsSticky == !mops)
                #expect(world.messes.contains { $0.kind == .spill(radius: spill.radius) } == !mops)
            }
            #expect(worlds[0].printsLaidCount == worlds[1].printsLaidCount)
        }
    }

    @Test func overItsMiddleThePaintShrinksAway() {
        let world = HomeWorld(plan: plan)
        world.place(at: paint.centre + HomePoint(x: 0, y: -40), heading: .pi / 2)
        for _ in 0..<60 { world.tick(dt: frame) }
        #expect(!world.messes.contains { $0.kind == .spill(radius: 28) })
        // The oil is still there.
        #expect(world.messes.contains { $0.kind == .spill(radius: 30) })
    }

    @Test func theRobotGetsPastThePaintOnEverySide() {
        let c = paint.centre
        for piece in pieces { #expect(distance(from: piece.footprint, to: c) > paint.radius) }
        let clear = paint.radius + HomeWorld.robotRadius + 4
        let lanes = [(from: HomePoint(x: c.x - clear, y: c.y - 40), heading: Double.pi / 2),
                     (from: HomePoint(x: c.x + clear, y: c.y - 40), heading: Double.pi / 2),
                     (from: HomePoint(x: c.x - 40, y: c.y - clear), heading: 0),
                     (from: HomePoint(x: c.x - 40, y: c.y + clear), heading: 0)]
        for lane in lanes {
            let world = HomeWorld(plan: plan)
            world.place(at: lane.from, heading: lane.heading)
            for _ in 0..<80 { world.tick(dt: frame) }
            #expect(world.robotPosition.distance(to: lane.from) > 79)
            #expect(world.bumpCount == 0)
            #expect(world.spillEntryCount == 0)
        }
    }

    // MARK: - Cleaning it

    @Test func everyScatterKeepsFourteenCrumbsInTheStorageWhereTheRobotCanGetThem() {
        // With the storage's crumbs alone, as the other rooms' have their own
        // tests.
        let plan = FloorPlan(
            size: plan.size, rooms: plan.rooms, walls: plan.walls, doorways: plan.doorways,
            openRooms: plan.openRooms, furniture: plan.furniture,
            dockPosition: plan.dockPosition, dockHeading: plan.dockHeading,
            parcelPosition: plan.parcelPosition, messPositions: crumbs, spills: plan.spills
        )
        let world = HomeWorld(plan: plan)
        for seed in UInt64(0)..<50 {
            var generator = AislesTests.SeededGenerator(state: seed)
            let spots = plan.scatteringCrumbs(using: &generator).messPositions
            #expect(spots.count == 14)
            #expect(spots.allSatisfy(storage.contains), "seed \(seed): a crumb left the storage")
            #expect(Set(spots).isDisjoint(with: crumbs), "seed \(seed): a crumb found no fresh spot")
            for spot in spots {
                #expect(world.canReach(spot), "seed \(seed): \(spot.x), \(spot.y) is out of reach")
                #expect(pieces.allSatisfy { distance(from: $0.footprint, to: spot) >= HomeWorld.robotRadius },
                        "seed \(seed): \(spot.x), \(spot.y) is against the furniture")
                #expect(spot.distance(to: paint.centre) > paint.radius, "seed \(seed): a crumb lies in the paint")
            }
        }
    }

    @Test func anAutoCleanCatchesEveryMessAndDocks() {
        for (seed, mops) in [(nil, true), (1, false), (2, false)] as [(UInt64?, Bool)] {
            var fresh = plan
            if let seed {
                var generator = AislesTests.SeededGenerator(state: seed)
                fresh = plan.scatteringCrumbs(using: &generator)
            }
            let world = HomeWorld(plan: fresh, mops: mops)
            world.driveOff()
            world.setAutoCleaning(true)
            for _ in 0..<(60 * 300) where !world.isDocked { world.tick(dt: frame) }
            #expect(world.isDocked)
            #expect(world.isAllClean, "\(world.messes.count) left")
        }
    }

    /// Sent to each mess in turn from the map, as the player would.
    @Test func everyMessCanBeCleanedByHand() {
        let world = HomeWorld(plan: plan)
        world.driveOff()
        while let mess = world.messes.first {
            guard world.go(to: mess.position) else { break }
            for _ in 0..<(60 * 60) where world.messes.contains(mess) { world.tick(dt: frame) }
            guard !world.messes.contains(mess) else { break }
        }
        #expect(world.isAllClean, "\(world.messes.count) left")
    }

    // MARK: - The parts of its furniture

    @Test func theBikesStandSideBySideWithTheSmallerInFront() {
        let f = footprint(of: .bikes)
        let larger = BikesShape.larger(in: f), smaller = BikesShape.smaller(in: f)
        for bike in [larger, smaller] {
            let parts = bike.wheels + [bike.fork, bike.seatPost, bike.crossbar, bike.stay, bike.saddle, bike.handlebars]
            #expect(bike.wheels.count == 2)
            #expect(parts.allSatisfy { isInside($0, f) })
            // The front wheel turns under the handlebars, clear of the other.
            #expect(bike.wheels[0].maxX < bike.wheels[1].minX)
            #expect(abs(bike.handlebars.center.x - bike.wheels[0].center.x) < 1e-9)
            #expect(bike.handlebars.height > bike.saddle.height)
            #expect(abs(bike.crossbar.minX - bike.fork.maxX) < 1e-9 && abs(bike.crossbar.maxX - bike.seatPost.minX) < 1e-9)
        }
        #expect(smaller.wheels[0].width < larger.wheels[0].width)
        // No part of one stands in the other's wheels, frame or saddle.
        #expect(larger.saddle.maxY < smaller.handlebars.minY && larger.handlebars.maxY < smaller.saddle.minY)
        #expect(gap(larger.handlebars, smaller.handlebars) > 0)
    }

    @Test func theMowersPartsLieInsideItWithTheHandleBehind() {
        let f = footprint(of: .mower)
        let body = MowerShape.body(in: f), wheels = MowerShape.wheels(in: f)
        let sides = MowerShape.handleSides(in: f), grip = MowerShape.grip(in: f)
        #expect(wheels.count == 4 && sides.count == 2)
        #expect((wheels + sides.flatMap { $0 } + [body, grip]).allSatisfy { isInside($0, f) })
        #expect(isInside(MowerShape.engine(in: f), body))
        #expect(wheels.filter { $0.minX < body.minX }.count == 2 && wheels.filter { $0.maxX > body.maxX }.count == 2)
        // Each side runs from the body to the grip, at the footprint's back.
        for side in sides {
            #expect(side.count == MowerShape.handleSteps)
            #expect(side[0].minY < body.maxY && side[0].maxY > body.minY)
            #expect(zip(side, side.dropFirst()).allSatisfy { abs($0.maxY - $1.minY) < 1e-9 })
            #expect(gap(side[side.count - 1], grip) == 0)
        }
        #expect(grip.maxY == f.maxY)
    }

    @Test func thePaintTinsAreTwoOnTheFloorAndOneAcrossBoth() {
        let f = footprint(of: .paintTins)
        let tins = PaintTinsShape.tins(in: f)
        let width = PaintTinsShape.diameter
        #expect(tins.count == 3)
        #expect(tins.allSatisfy { isInside($0, f) && $0.width == width && $0.height == width })
        #expect(tins[0].center.distance(to: tins[1].center) > width)
        // The top one's middle is between the two, resting on each.
        #expect(tins[2].center.distance(to: (tins[0].center + tins[1].center) * 0.5) < 1e-9)
        #expect(tins.prefix(2).allSatisfy { $0.center.distance(to: tins[2].center) < width })
    }
}

/// How every trip home ends: in front of the dock, a turn to face the room,
/// then straight back onto the dock, around the parcel if it waits.
@MainActor
struct DockingTests {

    private let frame = 1.0 / 60

    /// Every combination of open rooms in the home, the warehouse and the
    /// garage with only their first room open, and the garage with its
    /// workshop open too and then its storage.
    private static let openings: [Set<RoomKind>] = [
        [.livingRoom], [.livingRoom, .kitchen], [.livingRoom, .bedroom], [.livingRoom, .kitchen, .bedroom],
        [.loadingBay], [.carBay], [.carBay, .workshop], [.carBay, .workshop, .storage],
    ]

    private func plan(_ open: Set<RoomKind>) -> FloorPlan {
        (open.first?.place ?? .home).plan.opening(only: open)
    }

    /// `plan` with mess only at `messes`.
    private func plan(_ plan: FloorPlan, withMessAt messes: [HomePoint]) -> FloorPlan {
        FloorPlan(
            size: plan.size, rooms: plan.rooms, walls: plan.walls, doorways: plan.doorways,
            openRooms: plan.openRooms, furniture: plan.furniture,
            dockPosition: plan.dockPosition, dockHeading: plan.dockHeading,
            parcelPosition: plan.parcelPosition, messPositions: messes
        )
    }

    /// Straight past the parcel from the dock, against the same wall.
    private func farSideOfTheParcel(in plan: FloorPlan) -> HomePoint {
        HomePoint(x: plan.parcelPosition.x, y: plan.parcelPosition.y - 50)
    }

    private func starts(in plan: FloorPlan) -> [HomePoint] {
        var starts = [
            farSideOfTheParcel(in: plan),
            // Just off the parcel's far corner.
            plan.parcelPosition + HomePoint(x: 29, y: -31),
            // Out in the room, in front of the dock, and beside it.
            plan.dockPosition + HomePoint(x: 110, y: -50),
            plan.dockPosition + HomePoint(x: 150, y: 0),
            plan.dockPosition + HomePoint(x: 10, y: 25),
        ]
        if plan.openRooms.contains(.kitchen) { starts.append(HomePoint(x: 412, y: 100)) }
        if plan.openRooms.contains(.bedroom) { starts.append(HomePoint(x: 366, y: 280)) }
        return starts
    }

    /// Ticks until `isReached`, for a minute at most.
    private func run(_ world: HomeWorld, until isReached: () -> Bool) {
        for _ in 0..<(60 * 60) where !isReached() {
            world.tick(dt: frame)
        }
        #expect(isReached())
    }

    private func distanceToParcel(_ world: HomeWorld) -> Double {
        world.plan.parcelFootprint.closestPoint(to: world.robotPosition).distance(to: world.robotPosition)
    }

    // MARK: - The approach spot

    @Test(arguments: openings)
    func theApproachSpotIsOpenFloorWithAClearStraightLineToTheDock(open: Set<RoomKind>) {
        let plan = plan(open)
        let approach = plan.dockApproach
        #expect(abs(approach.distance(to: plan.dockPosition) - 60) < 1e-9)
        #expect(abs((approach - plan.dockPosition).angle - plan.dockHeading) < 1e-9)

        // With no mess at all, the parcel is waiting too.
        let world = HomeWorld(plan: self.plan(plan, withMessAt: []))
        #expect(world.isParcelSolid)
        for i in 0...60 {
            let spot = approach + (plan.dockPosition - approach) * (Double(i) / 60)
            #expect(!world.isBlocked(at: spot), "the way in is blocked at \(spot.x), \(spot.y)")
        }
    }

    // MARK: - The trip home

    @Test(arguments: openings, [true, false])
    func fromAnywhereItTurnsInFrontOfTheDockAndBacksOntoIt(open: Set<RoomKind>, allClean: Bool) {
        let full = plan(open)
        let plan = allClean ? plan(full, withMessAt: []) : full
        for start in starts(in: plan) {
            let from = "from \(start.x), \(start.y)"
            let world = HomeWorld(plan: plan)
            world.place(at: start, heading: 1)
            #expect(!world.isBlocked(at: start), "\(from) is no open floor")
            #expect(world.sendHome())

            var turned = 0.0
            var fastestTurn = 0.0
            var turnMoved = false
            var backedIn = false
            var strayed = false
            var wasSolid = world.isParcelSolid
            for _ in 0..<(60 * 60) where !world.isDocked {
                let before = (driving: world.driving, position: world.robotPosition, heading: world.heading)
                world.tick(dt: frame)
                switch before.driving {
                case .turningToDock:
                    let turn = abs(remainder(world.heading - before.heading, 2 * Double.pi))
                    turned += turn
                    fastestTurn = max(fastestTurn, turn / frame)
                    if world.robotPosition != plan.dockApproach { turnMoved = true }
                case .backingIn:
                    backedIn = true
                    let nearer = before.position.distance(to: plan.dockPosition)
                        - world.robotPosition.distance(to: plan.dockPosition)
                    if world.heading != plan.dockHeading || nearer <= 0 || nearer > HomeWorld.driveSpeed * frame + 1e-9
                        || abs(world.robotPosition.y - plan.dockPosition.y) > 1e-9 { strayed = true }
                default:
                    break
                }
                if wasSolid || world.isParcelSolid {
                    #expect(distanceToParcel(world) >= HomeWorld.robotRadius, "\(from) it drove into the parcel")
                }
                wasSolid = world.isParcelSolid
                #expect(!world.isBlocked(at: world.robotPosition))
            }

            #expect(world.isDocked, "\(from) it never docked")
            #expect(world.robotPosition == plan.dockPosition)
            #expect(world.heading == plan.dockHeading)
            #expect(fastestTurn <= Double.pi + 1e-6, "\(from) it turned too fast")
            #expect(turned <= Double.pi + 1e-6, "\(from) it turned the long way round")
            #expect(!turnMoved, "\(from) it moved while turning")
            #expect(backedIn, "\(from) it never backed in")
            #expect(!strayed, "\(from) it did not back straight in")
        }
    }

    @Test(arguments: openings)
    func theRouteHomeFromTheFarSideOfTheParcelGoesAroundIt(open: Set<RoomKind>) throws {
        let world = HomeWorld(plan: plan(plan(open), withMessAt: []))
        let start = farSideOfTheParcel(in: world.plan)
        world.place(at: start, heading: 0)
        let points = try #require(world.route(to: world.plan.dockPosition))
        #expect(points.count > 1)
        var from = start
        for point in points {
            for i in 0...50 {
                #expect(!world.isBlocked(at: from + (point - from) * (Double(i) / 50)))
            }
            from = point
        }
    }

    @Test func theTurnTakesItsTimeAndTheRobotStandsStillForIt() {
        let world = HomeWorld()
        // Driving down onto the approach spot, so a quarter turn is left.
        world.place(at: world.plan.dockApproach + HomePoint(x: 0, y: -40), heading: .pi / 2)
        #expect(world.sendHome())
        run(world) { world.driving == .turningToDock }
        #expect(!world.isDocked)
        #expect(world.speed == 0)

        var elapsed = 0.0
        while world.driving == .turningToDock, elapsed < 5 {
            world.tick(dt: frame)
            elapsed += frame
        }
        #expect(abs(elapsed - 0.5) <= 2 * frame)
        #expect(world.driving == .backingIn)
        #expect(!world.isDocked)
        #expect(world.speed == HomeWorld.driveSpeed)
    }

    // MARK: - Taking over

    @Test(arguments: [HomeWorld.Driving.turningToDock, .backingIn])
    func theStickTakesOverTheDockingAndPressingHomeAgainDocks(stage: HomeWorld.Driving) {
        let world = HomeWorld(plan: plan(.standard, withMessAt: []))
        world.place(at: farSideOfTheParcel(in: world.plan), heading: 0)
        #expect(world.sendHome())
        run(world) { world.driving == stage }
        #expect(!world.isShowingWayHome)
        #expect(world.plannedRoute == [world.plan.dockPosition])
        for _ in 0..<5 { world.tick(dt: frame) }
        #expect(world.driving == stage)

        world.turn(0)
        #expect(world.driving == .free)
        #expect(world.isShowingWayHome)
        for _ in 0..<60 { world.tick(dt: frame) }
        #expect(world.driving == .free)
        #expect(!world.isDocked)

        #expect(world.sendHome())
        run(world) { world.isDocked }
        #expect(world.robotPosition == world.plan.dockPosition)
    }

    @Test(arguments: [HomeWorld.Driving.turningToDock, .backingIn])
    func aTappedSpotTakesOverTheDocking(stage: HomeWorld.Driving) {
        let world = HomeWorld()
        world.place(at: HomePoint(x: 150, y: 250), heading: 0)
        #expect(world.sendHome())
        run(world) { world.driving == stage }
        let spot = HomePoint(x: 200, y: 280)
        #expect(world.go(to: spot))
        run(world) { world.driving == .free }
        #expect(world.robotPosition.distance(to: spot) < 3)
    }

    @Test func pressingHomeWhileBackingInCarriesOn() {
        let world = HomeWorld()
        world.place(at: HomePoint(x: 150, y: 250), heading: 0)
        #expect(world.sendHome())
        run(world) { world.driving == .backingIn }
        #expect(world.sendHome())
        #expect(world.driving == .backingIn)
        run(world) { world.isDocked }
    }

    @Test func catchingTheLastMessWhileBackingInStillDocks() {
        // Behind the dock spot, out of the mouth's reach from the approach.
        let dock = FloorPlan.standard.dockPosition
        let world = HomeWorld(plan: plan(.standard, withMessAt: [dock + HomePoint(x: -12, y: 0)]))
        world.place(at: HomePoint(x: 150, y: 250), heading: 0)
        #expect(world.sendHome())
        run(world) { world.driving == .backingIn }
        #expect(!world.isAllClean)
        run(world) { world.driving != .backingIn }
        #expect(world.isDocked)
        #expect(world.isAllClean)
        #expect(world.isParcelSolid)
    }

    // MARK: - The home button

    @Test func theHomeButtonShowsWheneverTheRobotIsOffItsDock() {
        // Two messes well apart, so one is caught while the other remains.
        let spots = [HomePoint(x: 150, y: 250), HomePoint(x: 250, y: 250)]
        let world = HomeWorld(plan: plan(.standard, withMessAt: spots))
        #expect(!world.isHomeButtonShowing)
        #expect(world.caughtCount == 0)
        world.place(at: HomePoint(x: 60, y: 250), heading: 0)
        #expect(world.isHomeButtonShowing)

        run(world) { world.messes.count == 1 }
        #expect(world.caughtCount == 1)
        #expect(world.isHomeButtonShowing)
        // With mess left the way home is not pointed out.
        #expect(!world.isShowingWayHome)
        #expect(world.trailHome.isEmpty)
        #expect(world.sendHome())
        #expect(world.isHomeButtonShowing)
        #expect(world.go(to: spots[1]))

        run(world) { world.isAllClean }
        #expect(world.caughtCount == 2)
        #expect(world.isHomeButtonShowing)
        // There for the whole trip home, then gone on the dock.
        for _ in 0..<(60 * 60) where !world.isDocked {
            #expect(world.isHomeButtonShowing)
            world.tick(dt: frame)
        }
        #expect(world.isDocked)
        #expect(!world.isHomeButtonShowing)
    }

    @Test func theHomeButtonStaysAwayOnTheDockWithMessLeft() {
        let world = HomeWorld()
        world.place(at: HomePoint(x: 60, y: 250), heading: 0)
        #expect(world.sendHome())
        run(world) { world.isDocked }
        #expect(!world.isAllClean)
        #expect(!world.isHomeButtonShowing)
    }

    @Test func pressingHomeWhileCleaningStartsATrip() {
        let driving = HomeWorld()
        driving.place(at: HomePoint(x: 150, y: 250), heading: 0)
        #expect(driving.pressHome())
        guard case .home = driving.driving else {
            Issue.record("the press did not send the robot home")
            return
        }

        let onARoute = HomeWorld()
        onARoute.place(at: HomePoint(x: 150, y: 250), heading: 0)
        #expect(onARoute.go(to: HomePoint(x: 420, y: 100)))
        #expect(onARoute.pressHome())
        #expect(onARoute.plannedRoute.last == onARoute.plan.dockPosition)
    }

    @Test func pressingHomeAgainOnTheWayOrOnTheDockStartsNothing() {
        let world = HomeWorld()
        #expect(!world.pressHome())
        #expect(world.isDocked)

        world.place(at: HomePoint(x: 150, y: 250), heading: 0)
        #expect(world.pressHome())
        // Every stage of the trip, then the dock itself.
        var stages = 0
        for _ in 0..<(60 * 60) where !world.isDocked {
            let before = world.driving
            #expect(!world.pressHome())
            #expect(world.driving == before)
            world.tick(dt: frame)
            if case .home = before, world.driving == .turningToDock { stages += 1 }
            if before == .turningToDock, world.driving == .backingIn { stages += 1 }
        }
        #expect(stages == 2)
        #expect(world.isDocked)
        #expect(!world.pressHome())
        #expect(world.isDocked)
    }

    @Test func pressingHomeStartsNothingOnTheAutomaticTripHome() {
        let world = HomeWorld(plan: plan(.standard, withMessAt: [HomePoint(x: 150, y: 250)]))
        world.place(at: HomePoint(x: 100, y: 250), heading: 0)
        run(world) { world.isAllClean }
        #expect(!world.pressHome())
    }

    @Test func pressingHomeWithNoRouteToTheDockStartsNothing() {
        // A wall right across the home, between the robot and its dock.
        let standard = FloorPlan.standard
        let cutOff = FloorPlan(
            size: standard.size, rooms: standard.rooms,
            walls: standard.walls + [HomeWall(start: HomePoint(x: 200, y: 0), end: HomePoint(x: 200, y: standard.size.y))],
            doorways: standard.doorways, openRooms: standard.openRooms, furniture: standard.furniture,
            dockPosition: standard.dockPosition, dockHeading: standard.dockHeading,
            parcelPosition: standard.parcelPosition, messPositions: standard.messPositions
        )
        let world = HomeWorld(plan: cutOff)
        world.place(at: HomePoint(x: 420, y: 100), heading: 0)
        #expect(!world.pressHome())
        #expect(world.driving == .free)
    }

    // MARK: - Parked with mess left

    /// A clean of all of `place`, sent home by its button once a few messes
    /// are caught, with most still left.
    private func headingHome(in place: Place) -> HomeWorld {
        let world = HomeWorld(plan: place.plan)
        world.driveOff()
        world.setAutoCleaning(true)
        run(world) { world.caughtCount >= 3 }
        #expect(world.pressHome())
        #expect(!world.isAutoCleaning)
        #expect(!world.isAllClean)
        return world
    }

    /// The same, back on its dock and with the last catch settled in the bin.
    private func parked(in place: Place) -> HomeWorld {
        let world = headingHome(in: place)
        run(world) { world.isDocked }
        #expect(world.isParked)
        for _ in 0..<60 { world.tick(dt: frame) }
        return world
    }

    @Test(arguments: Place.allCases)
    func sentHomeWithMessLeftTheRobotParksAndNothingIsLost(place: Place) {
        let world = headingHome(in: place)
        let messAtThePress = world.messes.map(\.id)
        let caughtAtThePress = world.caughtCount
        let cleanedAtThePress = world.cleanedCells
        let levelAtThePress = world.binLevel
        run(world) { world.isDocked }

        #expect(world.isParked)
        #expect(!world.isOffDuty)
        #expect(world.robotPosition == world.plan.dockPosition)
        #expect(world.speed == 0)
        // Only what it met on the way was caught.
        let caughtOnTheWay = world.caughtCount - caughtAtThePress
        #expect(Set(messAtThePress).subtracting(world.messes.map(\.id)).count <= caughtOnTheWay)
        #expect(world.cleanedCells.isSuperset(of: cleanedAtThePress))
        #expect(world.binLevel >= levelAtThePress)

        // Long past when a finished clean's bin is empty and its tick drawn.
        for _ in 0..<60 { world.tick(dt: frame) }
        let mess = world.messes
        let cleaned = world.cleanedCells
        let level = world.binLevel
        for _ in 0..<(60 * 5) { world.tick(dt: frame) }
        #expect(world.isParked)
        #expect(world.timeSinceDocked == nil)
        #expect(world.messes == mess)
        #expect(world.cleanedCells == cleaned)
        #expect(world.binLevel == level)
        #expect(level > 0)
        #expect(world.binFill == level)
        #expect(world.timeSinceAllClean == nil)
        #expect(world.parcelSpot == nil)
        #expect(!world.isHomeButtonShowing)
        #expect(world.isAutoButtonShowing)
    }

    @Test(arguments: Place.allCases, ["stick", "auto clean", "touch"])
    func aParkedRobotIsDrivenOffAndGoesOnWhereItWas(place: Place, way: String) {
        let world = parked(in: place)
        let mess = world.messes
        let cleaned = world.cleanedCells
        let level = world.binLevel
        switch way {
        case "stick": world.turn(0)
        case "auto clean": world.setAutoCleaning(true)
        default: #expect(MapTouch.send(world, to: world.plan.dockApproach) != nil)
        }

        #expect(!world.isDocked)
        #expect(!world.isParked)
        #expect(world.isHomeButtonShowing)
        #expect(world.isAutoCleaning == (way == "auto clean"))
        #expect(world.messes == mess)
        #expect(world.cleanedCells == cleaned)
        #expect(world.binLevel == level)
        #expect(world.binFill == level)

        for _ in 0..<30 { world.tick(dt: frame) }
        #expect(!world.isDocked)
        #expect(world.robotPosition.distance(to: world.plan.dockPosition) > HomeWorld.robotRadius)
        #expect(world.binFill >= level)
    }

    @Test(arguments: Place.allCases)
    func afterParkingAutoCleanFinishesTheCleanAndDocksAsUsual(place: Place) {
        let world = parked(in: place)
        world.setAutoCleaning(true)
        for _ in 0..<(60 * 300) where !world.isDocked { world.tick(dt: frame) }
        #expect(world.isDocked)
        #expect(world.isAllClean)
        #expect(!world.isParked)
        #expect(world.isOffDuty)
        #expect(!world.isAutoCleaning)
        #expect(world.timeSinceDocked == 0)
        #expect(world.binLevel == 1)
        for _ in 0..<(60 * 2) { world.tick(dt: frame) }
        #expect(world.binFill == 0)
    }

    @Test(arguments: Place.allCases, ["on its way", "turning", "backing in"])
    func autoCleanPressedOnTheWayHomeGoesBackToCleaningAtOnce(place: Place, stage: String) {
        let world = headingHome(in: place)
        run(world) {
            switch world.driving {
            case .home: stage == "on its way"
            case .turningToDock: stage == "turning"
            case .backingIn: stage == "backing in"
            case .free, .route, .docked: false
            }
        }
        #expect(!world.isAllClean)

        world.setAutoCleaning(true)
        #expect(!world.isOnTripHome)
        world.tick(dt: frame)
        #expect(world.isAutoCleaning)
        #expect(!world.isDocked)
        guard case .route = world.driving else {
            Issue.record("the robot is not on its way to a mess")
            return
        }
    }

    @Test(arguments: Place.allCases)
    func aRobotThatHasNotLeftItsDockIsNotParked(place: Place) {
        let world = HomeWorld(plan: place.plan)
        world.tick(dt: 1)
        #expect(world.isDocked)
        #expect(!world.isAllClean)
        #expect(!world.isParked)
        #expect(world.isOffDuty)
        #expect(!world.isAutoButtonShowing)
        #expect(!world.isHomeButtonShowing)
        world.driveOff()
        #expect(!world.isParked)
        #expect(!world.isOffDuty)
    }

    @Test func pickingUpTheLastMessOnTheWayHomeEndsTheCleanInsteadOfParking() {
        // Behind the dock spot, so it is caught only as the robot backs in.
        let dock = FloorPlan.standard.dockPosition
        let world = HomeWorld(plan: plan(.standard, withMessAt: [dock + HomePoint(x: -12, y: 0)]))
        world.place(at: HomePoint(x: 150, y: 250), heading: 0)
        #expect(world.pressHome())
        run(world) { world.isDocked }
        #expect(world.isAllClean)
        #expect(!world.isParked)
        #expect(world.timeSinceDocked == 0)
    }

    // MARK: - The trail

    @Test(arguments: openings)
    func theTrailsLastStretchRunsFromTheApproachSpotToTheDock(open: Set<RoomKind>) {
        let world = HomeWorld(plan: plan(plan(open), withMessAt: []))
        let dock = world.plan.dockPosition
        let approach = world.plan.dockApproach
        // From beside the parcel, so the trail has to come round it.
        world.place(at: farSideOfTheParcel(in: world.plan), heading: 0)
        let trail = world.trailHome
        #expect(trail.last == dock)

        // At least the approach's 60 points, at a dot every 24, end the trail
        // on the straight line onto the dock.
        let lastStretch = trail.suffix(3)
        #expect(lastStretch.count == 3)
        for dot in lastStretch {
            #expect(abs(dot.y - approach.y) < 1e-9)
            #expect(dot.x >= dock.x && dot.x <= approach.x)
        }
        #expect(trail.allSatisfy { !world.isBlocked(at: $0) })

        #expect(world.sendHome())
        #expect(world.plannedRoute.suffix(2) == [approach, dock])
    }
}

/// The robot's dust bin: how full it is, and how its fill rises.
@MainActor
struct DustBinTests {

    private let frame = 1.0 / 60

    /// The standard home with mess only at `messes`.
    private func home(withMessAt messes: [HomePoint]) -> HomeWorld {
        let standard = FloorPlan.standard
        return HomeWorld(plan: FloorPlan(
            size: standard.size, rooms: standard.rooms, walls: standard.walls, doorways: standard.doorways,
            openRooms: standard.openRooms, furniture: standard.furniture,
            dockPosition: standard.dockPosition, dockHeading: standard.dockHeading,
            parcelPosition: standard.parcelPosition, messPositions: messes
        ))
    }

    /// Ticks until every pick-up has arrived and the fill has settled.
    private func settle(_ world: HomeWorld) {
        for _ in 0..<60 { world.tick(dt: frame) }
    }

    @Test(arguments: Place.allCases)
    func aNewCleanStartsWithAnEmptyBin(place: Place) {
        let world = HomeWorld(plan: place.plan)
        #expect(world.binLevel == 0)
        #expect(world.binFill == 0)
        world.driveOff()
        #expect(world.binLevel == 0)
        #expect(world.binFill == 0)
    }

    @Test func aCatchRaisesTheLevelOnlyOnceItsFlightHasEnded() {
        let world = home(withMessAt: [HomePoint(x: 200, y: 250), HomePoint(x: 526, y: 174)])
        world.place(at: HomePoint(x: 150, y: 250), heading: 0)
        world.tick(dt: frame)
        #expect(world.caughtCount == 1)
        #expect(world.binLevel == 0)
        #expect(world.binFill == 0)

        world.tick(dt: HomeWorld.pickUpDuration - 0.01)
        #expect(!world.pickUps.isEmpty)
        #expect(world.binLevel == 0)

        world.tick(dt: 0.02)
        #expect(world.pickUps.isEmpty)
        #expect(world.binLevel == 0.5)
    }

    @Test func severalCaughtAtOnceRaiseTheLevelByThatManyShares() {
        let world = home(withMessAt: [HomePoint(x: 195, y: 245), HomePoint(x: 200, y: 250), HomePoint(x: 195, y: 255),
                                      HomePoint(x: 526, y: 174)])
        world.place(at: HomePoint(x: 150, y: 250), heading: 0)
        world.tick(dt: frame)
        #expect(world.caughtCount == 3)
        settle(world)
        #expect(world.binLevel == 0.75)
        #expect(world.binFill == 0.75)
    }

    @Test func theFillRisesToTheLevelOverItsTime() {
        let world = home(withMessAt: [HomePoint(x: 200, y: 250), HomePoint(x: 526, y: 174)])
        world.place(at: HomePoint(x: 150, y: 250), heading: 0)
        world.tick(dt: frame)
        world.tick(dt: HomeWorld.pickUpDuration)
        #expect(world.binLevel == 0.5)
        #expect(world.binFill == 0)

        world.tick(dt: HomeWorld.binRiseDuration / 2)
        #expect(world.binFill > 0.25 && world.binFill < 0.5)
        world.tick(dt: HomeWorld.binRiseDuration / 2 + 0.001)
        #expect(world.binFill == 0.5)
    }

    @Test func theFillHoldsStillWhilePausedEvenPartWayUp() {
        let world = home(withMessAt: [HomePoint(x: 200, y: 250), HomePoint(x: 526, y: 174)])
        let pause = CleanPause()
        world.place(at: HomePoint(x: 150, y: 250), heading: 0)
        for _ in 0..<60 where world.binFill == 0 { pause.tick(world, dt: frame) }
        let fill = world.binFill
        #expect(fill > 0 && fill < 0.5)

        #expect(pause.pause(world))
        for _ in 0..<60 { pause.tick(world, dt: frame) }
        #expect(world.binFill == fill)
        #expect(world.binLevel == 0.5)

        pause.end()
        for _ in 0..<60 { pause.tick(world, dt: frame) }
        #expect(world.binFill == 0.5)
    }

    /// A clean with the starting rooms open in each place, the robot sent to
    /// each mess in turn until none is left.
    @Test(arguments: [RoomKind.livingRoom, .loadingBay])
    func theBinOnlyFillsAndIsExactlyFullWhenEveryMessIsIn(room: RoomKind) {
        let world = HomeWorld(plan: room.place.plan.opening(only: [room]))
        world.driveOff()
        var level = 0.0
        var fill = 0.0
        var neverDrops = true
        func tick() {
            world.tick(dt: frame)
            if world.binLevel < level || world.binFill < fill { neverDrops = false }
            level = world.binLevel
            fill = world.binFill
        }
        while let mess = world.messes.first {
            guard world.go(to: mess.position) else { break }
            for _ in 0..<(60 * 60) where world.messes.contains(mess) { tick() }
            guard !world.messes.contains(mess) else { break }
        }
        #expect(world.isAllClean)
        #expect(world.binLevel < 1)
        for _ in 0..<60 { tick() }
        #expect(neverDrops)
        #expect(world.binLevel == 1)
        #expect(world.binFill == 1)
    }
}

/// The moment after docking: the bin sucked empty, then the tick, then Home
/// again.
@MainActor
struct DockingHoldTests {

    private let frame = 1.0 / 60

    /// Every hundredth of a second from docking to a little after Home again.
    private let moments = (0...300).map { Double($0) / 100 }

    /// A home with one mess, already caught by a robot that has only just
    /// driven back onto its dock.
    private func justDocked() -> HomeWorld {
        let standard = FloorPlan.standard
        let world = HomeWorld(plan: FloorPlan(
            size: standard.size, rooms: standard.rooms, walls: standard.walls, doorways: standard.doorways,
            openRooms: standard.openRooms, furniture: standard.furniture,
            dockPosition: standard.dockPosition, dockHeading: standard.dockHeading,
            parcelPosition: standard.parcelPosition, messPositions: [HomePoint(x: 200, y: 250)]
        ))
        world.place(at: HomePoint(x: 150, y: 250), heading: 0)
        for _ in 0..<(60 * 60) where !world.isDocked { world.tick(dt: frame) }
        return world
    }

    @Test func theMomentsFollowOneAnother() {
        #expect(DockingHold.chimeStart == 0.35)
        #expect(DockingHold.emptyingStart == 0.9)
        #expect(DockingHold.emptyingEnd == 1.6)
        #expect(DockingHold.tickStart == DockingHold.emptyingEnd)
        #expect(DockingHold.tickEnd == 2)
        #expect(DockingHold.homeAgainStart == 2.5)
        #expect(DockingHold.homeAgainStart >= DockingHold.tickEnd + 0.4)
    }

    @Test func theEmptyingLevelFallsFromFullToEmptyAndNeverRises() {
        #expect(DockingHold.emptyingLevel(at: 0) == 1)
        #expect(DockingHold.emptyingLevel(at: DockingHold.emptyingStart) == 1)
        #expect(DockingHold.emptyingLevel(at: DockingHold.emptyingEnd) == 0)
        #expect(DockingHold.emptyingLevel(at: 10) == 0)
        let levels = moments.map(DockingHold.emptyingLevel)
        #expect(zip(levels, levels.dropFirst()).allSatisfy { $1 <= $0 })
        let halfWay = DockingHold.emptyingLevel(at: (DockingHold.emptyingStart + DockingHold.emptyingEnd) / 2)
        #expect(abs(halfWay - 0.5) < 1e-9)
    }

    @Test func theTickIsDrawnFromNothingToWholeWithoutGoingBack() {
        #expect(DockingHold.tickProgress(at: 0) == 0)
        #expect(DockingHold.tickProgress(at: DockingHold.tickStart) == 0)
        #expect(DockingHold.tickProgress(at: DockingHold.tickEnd) == 1)
        #expect(DockingHold.tickProgress(at: DockingHold.homeAgainStart) == 1)
        let progress = moments.map { DockingHold.tickProgress(at: $0) }
        #expect(zip(progress, progress.dropFirst()).allSatisfy { $1 >= $0 })
        #expect(progress.contains { $0 > 0 && $0 < 1 })
    }

    @Test func withReduceMotionTheTickIsWholeAsSoonAsItShows() {
        for moment in moments {
            let progress = DockingHold.tickProgress(at: moment, reduceMotion: true)
            #expect(progress == (DockingHold.isTickShowing(at: moment) ? 1 : 0))
        }
    }

    @Test func theBinIsEmptyByTheTimeTheTickShows() {
        #expect(moments.allSatisfy { !DockingHold.isTickShowing(at: $0) || DockingHold.emptyingLevel(at: $0) == 0 })
    }

    @Test func theTimeSinceDockingRunsOnlyOnceTheRobotIsBack() {
        let fresh = HomeWorld()
        fresh.tick(dt: 1)
        #expect(fresh.isDocked)
        #expect(fresh.timeSinceDocked == nil)
        fresh.driveOff()
        fresh.tick(dt: frame)
        #expect(fresh.timeSinceDocked == nil)

        let world = justDocked()
        #expect(world.isDocked)
        #expect(world.timeSinceDocked == 0)
        world.tick(dt: 0.5)
        #expect(world.timeSinceDocked == 0.5)
        world.driveOff()
        #expect(world.timeSinceDocked == nil)
    }

    @Test func theBinStaysFullUntilTheDockEmptiesIt() {
        let world = justDocked()
        #expect(world.binFill == 1)
        world.tick(dt: 0.85)
        #expect(world.binFill == 1)

        var last = world.binFill
        while let elapsed = world.timeSinceDocked, elapsed < DockingHold.emptyingEnd {
            world.tick(dt: frame)
            #expect(world.binFill <= last)
            last = world.binFill
        }
        #expect(world.binFill == 0)
        // What was caught is still counted.
        #expect(world.binLevel == 1)
        world.tick(dt: 1)
        #expect(world.binFill == 0)
    }
}

/// The sticky spill in the loading bay, the prints it leaves, and what both do
/// to the end of the clean and to the bin.
@MainActor
struct SpillTests {

    private let frame = 1.0 / 60

    private var bay: FloorPlan { FloorPlan.warehouse.opening(only: [.loadingBay]) }

    /// The loading bay with its spill, and crumbs only at `crumbs`.
    private func bay(withCrumbsAt crumbs: [HomePoint]) -> FloorPlan {
        let bay = bay
        return FloorPlan(
            size: bay.size, rooms: bay.rooms, walls: bay.walls, doorways: bay.doorways,
            openRooms: bay.openRooms, furniture: bay.furniture,
            dockPosition: bay.dockPosition, dockHeading: bay.dockHeading,
            parcelPosition: bay.parcelPosition, messPositions: crumbs, spills: bay.spills
        )
    }

    private func run(_ world: HomeWorld, for seconds: Double) {
        for _ in 0..<Int((seconds / frame).rounded()) { world.tick(dt: frame) }
    }

    private func isPrint(_ mess: Mess) -> Bool {
        if case .wheelPrint = mess.kind { true } else { false }
    }

    private func hasSpill(_ world: HomeWorld) -> Bool {
        world.messes.contains { if case .spill = $0.kind { true } else { false } }
    }

    /// How many prints have been laid, caught ones included.
    private func printsLaid(_ world: HomeWorld) -> Int {
        world.caughtCount + world.messes.count - world.plan.messPositions.count - world.plan.spills.count
    }

    /// Puts the robot left of the spill and drives it to the right across the
    /// spill's edge, well clear of its middle, until its wheels are clean.
    private func crossTheEdge(_ world: HomeWorld) {
        let spill = world.plan.spills[0]
        world.place(at: spill.centre + HomePoint(x: -spill.radius - 10, y: 25), heading: 0)
        run(world, for: 1)
        #expect(world.areWheelsSticky)
        for _ in 0..<600 where world.areWheelsSticky { world.tick(dt: frame) }
        #expect(!world.areWheelsSticky)
    }

    // MARK: - Where it lies

    @Test func onlyTheWarehouseHasASpillAndOnlyWithItsZoneOpen() {
        #expect(FloorPlan.standard.spills.isEmpty)
        #expect(HomeWorld().messes.allSatisfy { $0.kind == .crumb })
        #expect(bay.spills == [Spill(centre: HomePoint(x: 110, y: 320), radius: 34)])
        #expect(FloorPlan.warehouse.opening(only: [.aisles]).spills.isEmpty)

        let world = HomeWorld(plan: bay)
        #expect(world.messes.count == bay.messPositions.count + 1)
        #expect(world.messes.last?.kind == .spill(radius: 34))
        #expect(world.messes.last?.position == HomePoint(x: 110, y: 320))
        #expect(Set(world.messes.map(\.id)).count == world.messes.count)
    }

    @Test func theSpillLiesOnOpenFloorWithRoomToPass() throws {
        let plan = bay
        let spill = try #require(plan.spills.first)
        let room = try #require(plan.rooms.first { $0.kind == .loadingBay }).frame
        let c = spill.centre, r = spill.radius
        #expect(c.x - r > room.minX && c.x + r < room.maxX && c.y - r > room.minY && c.y + r < room.maxY)
        for piece in plan.furniture {
            #expect(piece.footprint.closestPoint(to: c).distance(to: c) > r, "the spill reaches the \(piece.kind)")
        }
        #expect(plan.parcelFootprint.closestPoint(to: c).distance(to: c) > r)
        #expect(plan.dockPosition.distance(to: c) > r + HomeWorld.robotRadius)
        #expect(plan.dockApproach.distance(to: c) > r + HomeWorld.robotRadius)

        // On one side at least, a strip 36 wide beside it is clear floor.
        let strips = [HomeRect(x: c.x - r - 36, y: c.y - r, width: 36, height: 2 * r),
                      HomeRect(x: c.x + r, y: c.y - r, width: 36, height: 2 * r)]
        #expect(strips.contains { strip in
            strip.minX >= room.minX && strip.maxX <= room.maxX && plan.furniture.allSatisfy { piece in
                let f = piece.footprint
                return strip.maxX <= f.minX || f.maxX <= strip.minX || strip.maxY <= f.minY || f.maxY <= strip.minY
            }
        })
    }

    @Test func theSpillIsNotSolid() {
        let world = HomeWorld(plan: bay)
        #expect(!world.isBlocked(at: bay.spills[0].centre))
        world.place(at: HomePoint(x: 50, y: 320), heading: 0)
        run(world, for: 2)
        #expect(world.bumpCount == 0)
        #expect(abs(world.robotPosition.x - 170) < 0.01)
    }

    // MARK: - Cleaning it

    @Test func drivingOverTheMiddleShrinksTheSpillAwayAndThenCountsIt() throws {
        let world = HomeWorld(plan: bay)
        world.place(at: HomePoint(x: 110, y: 370), heading: -.pi / 2)
        for _ in 0..<120 where world.pickUpFlights.isEmpty { world.tick(dt: frame) }
        #expect(abs(world.robotPosition.distance(to: HomePoint(x: 110, y: 320)) - 17) <= 1)

        // Still mess while it shrinks, where it lies.
        let caught = world.caughtCount
        let start = try #require(world.pickUpFlights.first)
        #expect(start.scale == 1)
        #expect(hasSpill(world))
        #expect(!world.restingMesses.contains(start.mess))
        run(world, for: 0.2)
        let middle = try #require(world.pickUpFlights.first)
        #expect(middle.position == HomePoint(x: 110, y: 320))
        #expect(middle.scale > 0 && middle.scale < 1)
        #expect(hasSpill(world))
        #expect(world.caughtCount == caught)

        run(world, for: 0.25)
        #expect(!hasSpill(world))
        #expect(world.caughtCount == caught + 1)
        #expect(world.pickUpFlights.isEmpty)
    }

    @Test func drivingAcrossTheEdgeLeavesTheSpill() {
        let world = HomeWorld(plan: bay)
        crossTheEdge(world)
        #expect(hasSpill(world))
        #expect(world.restingMesses.contains { $0.kind == .spill(radius: 34) })
    }

    @Test func theMouthDoesNotReachTheSpill() {
        let world = HomeWorld(plan: bay)
        // Facing its middle from just off its edge, 40 away.
        world.place(at: HomePoint(x: 150, y: 320), heading: .pi)
        world.tick(dt: frame)
        #expect(hasSpill(world))
        #expect(world.pickUpFlights.isEmpty)
        #expect(!world.areWheelsSticky)
    }

    // MARK: - Prints

    @Test func stickyWheelsLayPrints22ApartAndStopBy150() {
        let world = HomeWorld(plan: bay)
        let spill = bay.spills[0]
        world.place(at: HomePoint(x: 66, y: 345), heading: 0)
        run(world, for: 1)
        // Inside the spill the wheels are sticky but lay nothing.
        #expect(world.areWheelsSticky)
        #expect(printsLaid(world) == 0)
        run(world, for: 2.5)
        #expect(world.bumpCount == 0)

        let prints = world.messes.filter(isPrint)
        #expect(prints.count == 6)
        let left = spill.centre.x + (34.0 * 34 - 25 * 25).squareRoot()
        for (index, print) in prints.enumerated() {
            #expect(print.kind == .wheelPrint(heading: 0))
            #expect(abs(print.position.y - 345) < 1e-6)
            #expect(abs(print.position.x - (left + 22 * Double(index + 1))) <= 1)
            #expect(print.position.x <= left + 150)
        }
        for (a, b) in zip(prints, prints.dropFirst()) {
            #expect(abs(a.position.distance(to: b.position) - 22) < 1e-6)
        }

        // Past 150 the wheels are clean, and no more are laid.
        run(world, for: 0.3)
        #expect(!world.areWheelsSticky)
        run(world, for: 2)
        #expect(printsLaid(world) == 6)
    }

    @Test func aLongFrameLaysTheSamePrintsAsManyShortOnes() {
        let short = HomeWorld(plan: bay), long = HomeWorld(plan: bay)
        for world in [short, long] { world.place(at: HomePoint(x: 66, y: 345), heading: 0) }
        run(short, for: 3)
        long.tick(dt: 3)
        let a = short.messes.filter(isPrint), b = long.messes.filter(isPrint)
        #expect(!a.isEmpty)
        #expect(a.count == b.count)
        // The robot is seen to leave the spill within one step either way.
        #expect(zip(a, b).allSatisfy { $0.position.distance(to: $1.position) <= 2 })
    }

    @Test func aPrintIsCaughtByTheMouthAndLaysNoMore() throws {
        let world = HomeWorld(plan: bay)
        crossTheEdge(world)
        let laid = printsLaid(world)
        let last = try #require(world.messes.last(where: isPrint))
        let caught = world.caughtCount

        // Back over the last print from in front of it, not yet on top of it:
        // the wall is just behind the robot.
        world.place(at: last.position + HomePoint(x: 18, y: 0), heading: .pi)
        #expect(!world.isBlocked(at: world.robotPosition))
        world.tick(dt: frame)
        #expect(!world.messes.contains(last))
        #expect(world.caughtCount > caught)
        #expect(world.pickUpFlights.contains { $0.mess == last && $0.scale == 1 })
        // Up to the print itself and past it, still clear of the spill.
        run(world, for: 1)
        #expect(!world.areWheelsSticky)
        #expect(printsLaid(world) == laid)
    }

    @Test func aSpillNeverGivesMoreThan12Prints() {
        let world = HomeWorld(plan: bay)
        crossTheEdge(world)
        #expect(printsLaid(world) == 6)
        crossTheEdge(world)
        #expect(printsLaid(world) == 12)
        for _ in 0..<3 { crossTheEdge(world) }
        #expect(printsLaid(world) == 12)
        #expect(hasSpill(world))
    }

    // MARK: - What the screen reacts to

    @Test func theWheelsAreFullyStickyInTheSpillAndRunCleanEvenlyOver150() {
        let world = HomeWorld(plan: bay)
        let spill = bay.spills[0]
        world.place(at: HomePoint(x: 66, y: 345), heading: 0)
        #expect(world.wheelStickiness == 0)
        let left = spill.centre.x + (34.0 * 34 - 25 * 25).squareRoot()
        var wasInside = false
        for _ in 0..<600 {
            world.tick(dt: frame)
            let x = world.robotPosition.x
            if world.robotPosition.distance(to: spill.centre) <= spill.radius {
                wasInside = true
                #expect(world.wheelStickiness == 1)
            } else if !wasInside {
                #expect(world.wheelStickiness == 0)
            } else {
                // The robot is seen to leave the spill within one step.
                #expect(abs(world.wheelStickiness - max(0, 1 - (x - left) / 150)) <= 2.0 / 150)
                if !world.areWheelsSticky { break }
            }
        }
        #expect(wasInside)
        #expect(world.bumpCount == 0)
        #expect(abs(world.robotPosition.x - (left + 150)) <= 2)
        #expect(world.wheelStickiness == 0)
    }

    @Test func theCountOfPrintsLaidRisesByOneForEach() {
        let world = HomeWorld(plan: bay)
        world.place(at: HomePoint(x: 66, y: 345), heading: 0)
        #expect(world.printsLaidCount == 0)
        for _ in 0..<240 {
            let before = world.printsLaidCount
            world.tick(dt: frame)
            #expect(world.printsLaidCount - before <= 1)
            #expect(world.printsLaidCount == printsLaid(world))
        }
        #expect(world.printsLaidCount == 6)
    }

    @Test func aSpentSpillLeavesTheWheelsCleanButIsStillDrivenInto() {
        let world = HomeWorld(plan: bay)
        crossTheEdge(world)
        #expect(world.spillEntryCount == 1)

        // The second crossing uses the prints up, and the wheels are clean as
        // the last one is laid.
        world.place(at: HomePoint(x: 66, y: 345), heading: 0)
        for _ in 0..<600 where world.printsLaidCount < 12 {
            world.tick(dt: frame)
            #expect(world.printsLaidCount == 12 || !world.areWheelsSticky || world.wheelStickiness > 0)
        }
        #expect(world.printsLaidCount == 12)
        #expect(world.wheelStickiness == 0)
        #expect(world.spillEntryCount == 2)

        // Through it once more, from outside to well past it.
        world.place(at: HomePoint(x: 66, y: 345), heading: 0)
        for _ in 0..<240 {
            world.tick(dt: frame)
            #expect(world.wheelStickiness == 0)
        }
        #expect(world.printsLaidCount == 12)
        #expect(world.spillEntryCount == 3)
    }

    @Test func drivingOverTheMiddleIsOneEntry() {
        let world = HomeWorld(plan: bay)
        world.place(at: HomePoint(x: 110, y: 370), heading: -.pi / 2)
        #expect(world.spillEntryCount == 0)
        for _ in 0..<120 where hasSpill(world) { world.tick(dt: frame) }
        #expect(!hasSpill(world))
        #expect(world.spillEntryCount == 1)
        run(world, for: 1)
        #expect(world.spillEntryCount == 1)
    }

    @Test func theHomeHasNothingSticky() {
        let world = HomeWorld()
        world.driveOff()
        for _ in 0..<(20 * 60) {
            world.tick(dt: frame)
            #expect(world.wheelStickiness == 0)
        }
        #expect(world.spillEntryCount == 0)
        #expect(world.printsLaidCount == 0)
    }

    // MARK: - The end of the clean

    @Test func theCleanIsNotOverWhileASpillOrAPrintRemains() {
        // One crumb beyond where the prints stop.
        let world = HomeWorld(plan: bay(withCrumbsAt: [HomePoint(x: 24, y: 222)]))
        crossTheEdge(world)
        world.place(at: HomePoint(x: 24, y: 260), heading: -.pi / 2)
        world.tick(dt: frame)
        #expect(!world.messes.contains { $0.kind == .crumb })
        #expect(hasSpill(world))
        #expect(!world.isAllClean)
        #expect(world.parcelSpot == nil)

        // Over the middle, leaving only prints.
        world.place(at: HomePoint(x: 110, y: 370), heading: -.pi / 2)
        for _ in 0..<120 where hasSpill(world) { world.tick(dt: frame) }
        #expect(!hasSpill(world))
        #expect(world.messes.allSatisfy(isPrint))
        #expect(!world.messes.isEmpty)
        #expect(!world.isAllClean)
        #expect(!world.isShowingWayHome)
        #expect(world.parcelSpot == nil)
    }

    @Test func aSpillCleanedLastEndsTheCleanAtOnceWithNoPrints() {
        let world = HomeWorld(plan: bay(withCrumbsAt: []))
        world.place(at: HomePoint(x: 110, y: 370), heading: -.pi / 2)
        for _ in 0..<120 where hasSpill(world) {
            #expect(!world.isAllClean)
            world.tick(dt: frame)
        }
        #expect(world.isAllClean)
        #expect(world.isHomeButtonShowing)
        #expect(world.parcelSpot != nil)
        #expect(world.binLevel == 1)
        for _ in 0..<(60 * 60) where !world.isDocked {
            world.tick(dt: frame)
            #expect(world.isAllClean)
        }
        #expect(world.isDocked)
        #expect(printsLaid(world) == 0)
    }

    @Test func theHintCoversASpillLeftOnItsOwn() {
        let world = HomeWorld(plan: bay(withCrumbsAt: []))
        // Round and round, well clear of the spill.
        world.place(at: HomePoint(x: 150, y: 170), heading: 0)
        world.turn(1)
        run(world, for: HomeWorld.hintDelay + 0.1)
        #expect(hasSpill(world))
        #expect(world.isHintShowing)
    }

    // MARK: - The bin

    @Test func newPrintsHoldTheBinsLevelUntilItsShareHasPassedIt() throws {
        let world = HomeWorld(plan: bay(withCrumbsAt: [HomePoint(x: 24, y: 222)]))
        world.place(at: HomePoint(x: 24, y: 260), heading: -.pi / 2)
        run(world, for: 0.5)
        #expect(world.binLevel == 0.5)
        crossTheEdge(world)
        // One caught of eight, yet the level has not dropped.
        #expect(world.caughtCount == 1)
        #expect(world.messes.count == 7)
        #expect(world.binLevel == 0.5)

        // It passes a half with the fifth of the eight, and not before.
        let last = try #require(world.messes.last(where: isPrint))
        world.place(at: last.position + HomePoint(x: 18, y: 0), heading: .pi)
        for _ in 0..<600 where world.caughtCount - world.pickUps.count < 5 {
            #expect(world.binLevel == 0.5)
            world.tick(dt: frame)
        }
        #expect(world.binLevel > 0.5)
    }

    @Test func theBinNeverDropsAndIsFullOnlyOnceAllIsClean() {
        let world = HomeWorld(plan: bay)
        var level = 0.0
        var fill = 0.0
        var neverDrops = true
        var fullEarly = false
        func tick() {
            world.tick(dt: frame)
            if world.binLevel < level || world.binFill < fill { neverDrops = false }
            level = world.binLevel
            fill = world.binFill
            let isIn = world.isAllClean && world.pickUps.isEmpty
            if (level == 1) != isIn { fullEarly = true }
        }
        // Through the edge of the spill first, then over all the rest.
        world.place(at: HomePoint(x: 66, y: 345), heading: 0)
        for _ in 0..<240 { tick() }
        while let mess = world.messes.first {
            guard world.go(to: mess.position) else { break }
            for _ in 0..<(60 * 60) where world.messes.contains(mess) { tick() }
            guard !world.messes.contains(mess) else { break }
        }
        #expect(world.isAllClean)
        #expect(printsLaid(world) > 0)
        #expect(printsLaid(world) <= HomeWorld.maxPrintsPerSpill)
        for _ in 0..<60 { tick() }
        #expect(neverDrops)
        #expect(!fullEarly)
        #expect(world.binLevel == 1)
        #expect(world.binFill == 1)
    }
}

/// The crumbs in fresh spots at the start of every clean.
@MainActor
struct ScatterTests {

    private let frame = 1.0 / 60

    /// A generator that gives the same numbers for the same seed (SplitMix64).
    private struct SeededGenerator: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    private static let scenes = ["home", "living room only", "loading bay"]

    private func plan(_ scene: String) -> FloorPlan {
        switch scene {
        case "home": .standard
        case "living room only": FloorPlan.standard.opening(only: [.livingRoom])
        default: FloorPlan.warehouse.opening(only: [.loadingBay])
        }
    }

    private func scattered(_ plan: FloorPlan, seed: UInt64) -> FloorPlan {
        var generator = SeededGenerator(state: seed)
        return plan.scatteringCrumbs(using: &generator)
    }

    private func crumbCounts(_ plan: FloorPlan) -> [RoomKind?: Int] {
        Dictionary(grouping: plan.messPositions) { plan.room(containing: $0)?.kind }.mapValues(\.count)
    }

    /// The same plan with its crumbs at `spots`.
    private func plan(_ plan: FloorPlan, withCrumbsAt spots: [HomePoint],
                      furniture: [Furniture]? = nil) -> FloorPlan {
        FloorPlan(
            size: plan.size, rooms: plan.rooms, walls: plan.walls, doorways: plan.doorways,
            openRooms: plan.openRooms, furniture: furniture ?? plan.furniture,
            dockPosition: plan.dockPosition, dockHeading: plan.dockHeading,
            parcelPosition: plan.parcelPosition, messPositions: spots, spills: plan.spills
        )
    }

    /// Every safe-spot rule the crumb at `spot` breaks.
    private func brokenRules(at spot: HomePoint, in plan: FloorPlan, world: HomeWorld) -> [String] {
        let radius = HomeWorld.robotRadius
        var broken: [String] = []
        if let room = plan.room(containing: spot) {
            if !plan.openRooms.contains(room.kind) { broken.append("in a closed room") }
        } else {
            broken.append("in no room")
        }
        if plan.walls.contains(where: { $0.closestPoint(to: spot).distance(to: spot) < radius }) {
            broken.append("near a wall")
        }
        if plan.doorways.contains(where: { $0.span.closestPoint(to: spot).distance(to: spot) < radius }) {
            broken.append("near a doorway")
        }
        if plan.furniture.contains(where: { $0.footprint.closestPoint(to: spot).distance(to: spot) < radius }) {
            broken.append("near furniture")
        }
        if plan.parcelFootprint.closestPoint(to: spot).distance(to: spot) < radius {
            broken.append("near the parcel's place")
        }
        if spot.distance(to: plan.dockPosition) < 80 { broken.append("near the dock") }
        if plan.spills.contains(where: { $0.centre.distance(to: spot) <= $0.radius }) {
            broken.append("in a spill")
        }
        if world.isBlocked(at: spot) { broken.append("where the robot does not fit") }
        if world.route(to: spot) == nil { broken.append("with no route to it") }
        return broken
    }

    @Test(arguments: scenes)
    func theSameSeedGivesTheSameSpotsAndAnotherSeedOthers(scene: String) {
        let written = plan(scene)
        let first = scattered(written, seed: 1)
        #expect(scattered(written, seed: 1) == first)

        let second = scattered(written, seed: 2)
        #expect(Set(first.messPositions).isDisjoint(with: second.messPositions))
        #expect(Set(first.messPositions).isDisjoint(with: written.messPositions))
    }

    @Test(arguments: scenes)
    func everyScatteredCrumbLiesInASafeSpot(scene: String) {
        let written = plan(scene)
        for seed in UInt64(0)..<50 {
            let fresh = scattered(written, seed: seed)
            #expect(crumbCounts(fresh) == crumbCounts(written), "seed \(seed)")
            #expect(fresh.spills == written.spills)
            // Nothing but the crumbs has moved.
            #expect(plan(fresh, withCrumbsAt: written.messPositions) == written)

            let world = HomeWorld(plan: fresh)
            for spot in fresh.messPositions {
                let broken = brokenRules(at: spot, in: fresh, world: world)
                #expect(broken.isEmpty, "seed \(seed): the crumb at \(spot.x), \(spot.y) is \(broken)")
            }
        }
    }

    @Test(arguments: scenes)
    func scatteredCrumbsLieInGroupsButNotOnTopOfEachOther(scene: String) {
        for seed in UInt64(0)..<10 {
            let spots = scattered(plan(scene), seed: seed).messPositions
            for (index, spot) in spots.enumerated() {
                let others = spots.enumerated().filter { $0.offset != index }.map { $0.element.distance(to: spot) }
                let nearest = others.min() ?? .infinity
                #expect(nearest <= FloorPlan.crumbGroupSpread, "seed \(seed): a crumb lies on its own")
                #expect(nearest >= FloorPlan.crumbSpacing, "seed \(seed): two crumbs lie on one another")
            }
        }
    }

    @Test func aSpotWhoseRouteEndsBeyondAWallIsOutOfReach() throws {
        let world = HomeWorld()
        // In the tight gap between the kitchen table and the outside wall: the
        // robot fits, but the nearest square a route passes is in the bedroom.
        let spot = HomePoint(x: 546, y: 135)
        #expect(!world.isBlocked(at: spot))
        #expect(world.route(to: spot) != nil)
        #expect(!world.canReach(spot))
        #expect(world.canReach(HomePoint(x: 420, y: 100)))
    }

    @Test func crumbsWithNoSafeSpotStayWhereTheyAreWritten() {
        let home = FloorPlan.standard
        // The bedroom's floor is all bed.
        let bedroom = home.rooms.first { $0.kind == .bedroom }!.frame
        let full = plan(home, withCrumbsAt: home.messPositions,
                        furniture: home.furniture + [Furniture(kind: .bed, footprint: bedroom)])
        let fresh = scattered(full, seed: 1)
        #expect(fresh.messPositions.count == full.messPositions.count)
        for (before, after) in zip(full.messPositions, fresh.messPositions) {
            #expect((before == after) == bedroom.contains(before))
        }
    }

    @Test func aPlanWithoutCrumbsStaysAsItIs() {
        let bare = plan(.warehouse, withCrumbsAt: [])
        #expect(scattered(bare, seed: 1) == bare)
    }

    @Test(arguments: scenes)
    func aScatteredCleanEndsWithAFullBinTheHomeButtonAndTheParcel(scene: String) {
        for seed in UInt64(0)..<3 {
            let world = HomeWorld(plan: scattered(plan(scene), seed: seed))
            world.driveOff()
            while let mess = world.messes.first {
                guard world.go(to: mess.position) else { break }
                for _ in 0..<(60 * 60) where world.messes.contains(mess) { world.tick(dt: frame) }
                guard !world.messes.contains(mess) else { break }
            }
            #expect(world.isAllClean, "seed \(seed): \(world.messes.count) left")
            #expect(world.isHomeButtonShowing)
            #expect(world.parcelSpot == world.plan.parcelPosition)
            for _ in 0..<(60 * 60) where !world.isDocked { world.tick(dt: frame) }
            #expect(world.isDocked)
            #expect(world.binLevel == 1)
        }
    }

    @Test(arguments: scenes)
    func anAutoCleanOfAScatteredPlanCatchesEveryMessAndDocks(scene: String) {
        for seed in UInt64(0)..<5 {
            let world = HomeWorld(plan: scattered(plan(scene), seed: seed))
            world.driveOff()
            world.setAutoCleaning(true)
            for _ in 0..<(60 * 300) where !world.isDocked { world.tick(dt: frame) }
            #expect(world.isDocked, "seed \(seed): still out with \(world.messes.count) left")
            #expect(world.isAllClean, "seed \(seed): \(world.messes.count) left")
            #expect(world.binLevel == 1)
        }
    }
}

/// Auto clean: the robot driving itself to every mess and then home.
@MainActor
struct AutoCleanTests {

    private let frame = 1.0 / 60

    /// `plan` with its crumbs at `spots`.
    private func plan(_ plan: FloorPlan, withCrumbsAt spots: [HomePoint]) -> FloorPlan {
        FloorPlan(
            size: plan.size, rooms: plan.rooms, walls: plan.walls, doorways: plan.doorways,
            openRooms: plan.openRooms, furniture: plan.furniture,
            dockPosition: plan.dockPosition, dockHeading: plan.dockHeading,
            parcelPosition: plan.parcelPosition, messPositions: spots, spills: plan.spills
        )
    }

    /// A clean of the home under way with every mess still there and the robot
    /// on its way to one of them by itself.
    private func autoCleaning() -> HomeWorld {
        let world = HomeWorld()
        world.place(at: HomePoint(x: 60, y: 210), heading: 0)
        world.setAutoCleaning(true)
        world.tick(dt: frame)
        #expect(world.isAutoCleaning)
        #expect(isOnRoute(world))
        return world
    }

    private func isOnRoute(_ world: HomeWorld) -> Bool {
        if case .route = world.driving { true } else { false }
    }

    private func runUntilDocked(_ world: HomeWorld) {
        for _ in 0..<(60 * 300) where !world.isDocked { world.tick(dt: frame) }
    }

    // MARK: - A whole clean

    @Test(arguments: Place.allCases)
    func itCatchesEveryMessAndDocksWithNoHandOnTheStick(place: Place) {
        let world = HomeWorld(plan: place.plan)
        world.driveOff()
        world.setAutoCleaning(true)
        for _ in 0..<(60 * 300) where !world.isDocked {
            world.tick(dt: frame)
            #expect(world.isAutoCleaning == !world.isDocked)
            #expect(!world.isSteering)
        }

        #expect(world.isDocked)
        #expect(world.robotPosition == world.plan.dockPosition)
        #expect(world.isAllClean)
        #expect(world.binLevel == 1)
        #expect(world.binFill == 1)
        #expect(world.parcelSpot == world.plan.parcelPosition)
    }

    @Test func itCleansUpTheSpillAndThePrintsItLays() {
        let bay = FloorPlan.warehouse.opening(only: [.loadingBay])
        let world = HomeWorld(plan: plan(bay, withCrumbsAt: []))
        // Across the spill's edge, by hand, until a print lies under the robot.
        let spill = bay.spills[0]
        world.place(at: spill.centre + HomePoint(x: -spill.radius - 10, y: 25), heading: 0)
        for _ in 0..<600 where world.printsLaidCount == 0 { world.tick(dt: frame) }
        #expect(world.printsLaidCount == 1)

        world.setAutoCleaning(true)
        runUntilDocked(world)
        #expect(world.isDocked)
        #expect(world.isAllClean)
        #expect(world.caughtCount == 1 + world.printsLaidCount)
    }

    @Test func aMessThatCannotBeReachedIsSkipped() {
        // The first is where the robot fits but the nearest route ends beyond
        // the wall; the second lies in the open.
        let unreachable = HomePoint(x: 546, y: 135)
        let world = HomeWorld(plan: plan(.standard, withCrumbsAt: [unreachable, HomePoint(x: 366, y: 278)]))
        world.place(at: HomePoint(x: 526, y: 178), heading: .pi)
        world.setAutoCleaning(true)
        runUntilDocked(world)
        #expect(world.isDocked)
        #expect(world.messes.map(\.position) == [unreachable])
        #expect(!world.isAutoCleaning)
    }

    // MARK: - Choosing the next mess

    @Test func theNextMessIsTheOneWithTheShortestRouteNotTheShortestLine() {
        // The first is just beyond the kitchen wall, a long way round by the
        // doorway; the second is further off across open floor.
        let beyondTheWall = HomePoint(x: 330, y: 140)
        let acrossTheFloor = HomePoint(x: 260, y: 250)
        let robot = HomePoint(x: 270, y: 150)
        #expect(robot.distance(to: beyondTheWall) < robot.distance(to: acrossTheFloor))

        for spots in [[beyondTheWall, acrossTheFloor], [acrossTheFloor, beyondTheWall]] {
            let world = HomeWorld(plan: plan(.standard, withCrumbsAt: spots))
            world.place(at: robot, heading: 0)
            world.setAutoCleaning(true)
            world.tick(dt: frame)
            #expect(world.plannedRoute.last == acrossTheFloor)
        }
    }

    @Test func aRouteAlreadyUnderWayIsFinishedFirst() {
        let world = HomeWorld()
        world.place(at: HomePoint(x: 60, y: 210), heading: 0)
        let spot = HomePoint(x: 100, y: 280)
        #expect(world.go(to: spot))
        world.setAutoCleaning(true)
        world.tick(dt: frame)
        #expect(world.plannedRoute.last == spot)
        #expect(world.isAutoCleaning)
    }

    // MARK: - Taking over

    @Test func theStickTakesOverAtOnce() {
        let world = autoCleaning()
        world.turn(0.5)
        #expect(!world.isAutoCleaning)
        #expect(world.driving == .free)
        let heading = world.heading
        world.tick(dt: frame)
        #expect(abs(world.heading - heading - 0.5 * HomeWorld.turnRate * frame) < 1e-9)

        // Letting go does not hand it back.
        world.letGo()
        for _ in 0..<60 { world.tick(dt: frame) }
        #expect(world.driving == .free)
    }

    @Test func aTappedSpotTakesOver() {
        let world = autoCleaning()
        let spot = HomePoint(x: 100, y: 280)
        #expect(MapTouch.send(world, to: spot) == spot)
        #expect(!world.isAutoCleaning)
        #expect(world.plannedRoute.last == spot)
    }

    @Test func theHomeButtonTakesOver() {
        let world = autoCleaning()
        #expect(world.pressHome())
        #expect(!world.isAutoCleaning)
        if case .home = world.driving {} else { Issue.record("the robot is not on its way home") }
    }

    @Test func turnedOffTheRobotDrivesOnFreely() {
        let world = autoCleaning()
        let heading = world.heading
        world.setAutoCleaning(false)
        #expect(!world.isAutoCleaning)
        #expect(world.driving == .free)
        let before = world.robotPosition
        world.tick(dt: frame)
        #expect(world.driving == .free)
        #expect(world.heading == heading)
        #expect(world.robotPosition != before)
    }

    @Test func pausingLeavesItOn() {
        let world = autoCleaning()
        let pause = CleanPause()
        #expect(pause.pause(world))
        #expect(pause.end())
        pause.tick(world, dt: frame)
        #expect(world.isAutoCleaning)
        #expect(isOnRoute(world))
    }

    // MARK: - How long it has been on

    @Test func itsTimeCountsOnlyTheDrivingSinceItWasTurnedOn() throws {
        let world = HomeWorld()
        world.place(at: HomePoint(x: 60, y: 210), heading: 0)
        for _ in 0..<30 { world.tick(dt: frame) }
        #expect(world.timeAutoCleaning == nil)

        world.setAutoCleaning(true)
        #expect(world.timeAutoCleaning == 0)
        let pause = CleanPause()
        for _ in 0..<60 { pause.tick(world, dt: frame) }
        let time = try #require(world.timeAutoCleaning)
        #expect(abs(time - 1) < 1e-9)

        // Paused, it stands still.
        #expect(pause.pause(world))
        for _ in 0..<600 { pause.tick(world, dt: frame) }
        #expect(world.timeAutoCleaning == time)
        #expect(pause.end())

        // Taken over, it is gone, and the next time starts from nothing.
        world.turn(0)
        #expect(world.timeAutoCleaning == nil)
        world.setAutoCleaning(true)
        #expect(world.timeAutoCleaning == 0)
    }

    @Test func theTripHomeLastsFromSettingOffUntilDocked() {
        let world = HomeWorld(plan: plan(.standard, withCrumbsAt: [HomePoint(x: 150, y: 250)]))
        #expect(!world.isOnTripHome)
        world.driveOff()
        world.setAutoCleaning(true)
        for _ in 0..<(60 * 300) where !world.isDocked {
            world.tick(dt: frame)
            #expect(world.isOnTripHome == (world.isAllClean && !world.isDocked))
        }
        #expect(world.isDocked)
    }

    // MARK: - The button

    @Test func itIsOffUntilTurnedOnAndStaysOffOnTheDock() {
        let world = HomeWorld()
        world.setAutoCleaning(true)
        #expect(!world.isAutoCleaning)
        #expect(world.isDocked)
        world.driveOff()
        world.tick(dt: frame)
        #expect(!world.isAutoCleaning)
        #expect(world.driving == .free)
    }

    @Test func theButtonShowsOnlyWithMessLeftAndTheRobotOffItsDock() {
        let world = HomeWorld(plan: plan(.standard, withCrumbsAt: [HomePoint(x: 150, y: 250)]))
        #expect(!world.isAutoButtonShowing)
        world.driveOff()
        #expect(world.isAutoButtonShowing)
        world.setAutoCleaning(true)
        for _ in 0..<(60 * 300) where !world.isDocked {
            world.tick(dt: frame)
            #expect(world.isAutoButtonShowing == !world.isAllClean)
            // The home button shows beside it, and stays once it is gone.
            #expect(world.isHomeButtonShowing == !world.isDocked)
        }
        #expect(world.isDocked)
        #expect(!world.isAutoButtonShowing)
    }
}

/// The cleaned floor kept as runs, which the maps draw, beside the cells it is
/// made of.
@MainActor
struct CleanedRunTests {

    private let frame = 1.0 / 60

    /// A whole clean of `place` driven by auto clean, back on the dock.
    private func cleaned(_ place: Place) -> HomeWorld {
        let world = HomeWorld(plan: place.plan)
        world.driveOff()
        world.setAutoCleaning(true)
        for _ in 0..<(60 * 300) where !world.isDocked { world.tick(dt: frame) }
        #expect(world.isDocked)
        return world
    }

    private func cells(of run: CleanedRun) -> [FloorCell] {
        run.columns.map { FloorCell(column: $0, row: run.row) }
    }

    @Test(arguments: Place.allCases)
    func theRunsAreTheCleanedCellsInFarFewerPieces(place: Place) {
        let world = cleaned(place)
        let runs = world.cleanedRuns
        #expect(Set(runs.flatMap(cells)) == world.cleanedCells)
        #expect(runs.reduce(0) { $0 + $1.columns.count } == world.cleanedCells.count)
        // In order, with at least one cell not yet clean between two in a row.
        for (run, next) in zip(runs, runs.dropFirst()) {
            #expect(run.row < next.row
                || (run.row == next.row && run.columns.upperBound + 1 < next.columns.lowerBound))
        }
        #expect(runs.count * 4 < world.cleanedCells.count,
                "\(runs.count) runs for \(world.cleanedCells.count) cells")
    }

    @Test(arguments: Place.allCases)
    func drivingOverCleanFloorAgainChangesNeither(place: Place) {
        let world = cleaned(place)
        func driveOutOfTheDock() {
            world.place(at: world.plan.dockPosition, heading: world.plan.dockHeading)
            for _ in 0..<60 { world.tick(dt: frame) }
        }
        driveOutOfTheDock()
        let cells = world.cleanedCells
        let runs = world.cleanedRuns
        driveOutOfTheDock()
        #expect(world.robotPosition.distance(to: world.plan.dockPosition) > HomeWorld.robotRadius)
        #expect(world.cleanedCells == cells)
        #expect(world.cleanedRuns == runs)
    }

    @Test func aRunCoversTheFloorOfItsCells() throws {
        let world = HomeWorld()
        world.place(at: HomePoint(x: 60, y: 250), heading: 0)
        world.tick(dt: 1)
        let run = try #require(world.cleanedRuns.first)
        let first = world.center(of: FloorCell(column: run.columns.lowerBound, row: run.row))
        let last = world.center(of: FloorCell(column: run.columns.upperBound, row: run.row))
        let half = HomeWorld.cellSize / 2
        #expect(run.frame.minX == first.x - half && run.frame.maxX == last.x + half)
        #expect(run.frame.minY == first.y - half && run.frame.maxY == first.y + half)
    }

    @Test(arguments: Place.allCases)
    func theMapSparklesOnTheSameCells(place: Place) {
        let world = cleaned(place)
        let sparkling = world.cleanedRuns.flatMap { run in
            MapArt.sparkleColumns(in: run).map { FloorCell(column: $0, row: run.row) }
        }
        let expected = world.cleanedCells.filter { ($0.column * 31 + $0.row * 17) % 41 == 0 }
        #expect(!expected.isEmpty)
        #expect(sparkling.count == expected.count)
        #expect(Set(sparkling) == expected)
    }
}

/// The wet stripe a mopping robot leaves behind it.
@MainActor
struct MoppingTests {

    private let frame = 1.0 / 60

    private var bay: FloorPlan { FloorPlan.warehouse.opening(only: [.loadingBay]) }

    private func run(_ world: HomeWorld, for seconds: Double) {
        for _ in 0..<Int((seconds / frame).rounded()) { world.tick(dt: frame) }
    }

    // MARK: - Laying it

    @Test func aRobotDrivingOffItsDockLeavesAStripeReachingItsBack() throws {
        let world = HomeWorld(mops: true)
        #expect(world.wetPatches.isEmpty)
        run(world, for: 1)
        #expect(world.wetPatches.isEmpty, "a docked robot lays nothing")

        world.driveOff()
        run(world, for: 1)
        #expect(abs(world.robotPosition.distance(to: world.plan.dockPosition) - 60) < 1e-6)
        let ahead = HomePoint(angle: world.plan.dockHeading)
        // One on the dock and one every 12 until the robot is still over them.
        #expect(world.wetPatches.count == 4)
        for (index, patch) in world.wetPatches.enumerated() {
            let spot = world.plan.dockPosition + ahead * (HomeWorld.wetPatchSpacing * Double(index))
            #expect(patch.position.distance(to: spot) < 1e-6)
            #expect(patch.heading == world.plan.dockHeading)
            #expect(patch.wetness > 0 && patch.wetness <= 1)
        }
        let newest = try #require(world.wetPatches.last)
        let back = world.robotPosition - ahead * HomeWorld.robotRadius
        #expect(newest.position.distance(to: back) < HomeWorld.wetPatchSpacing)
        #expect(HomeWorld.wetPatchLength > HomeWorld.wetPatchSpacing)
    }

    @Test func aPatchIsLaidAsTheRobotsBackLeavesTheSpot() {
        let world = HomeWorld(mops: true)
        world.place(at: HomePoint(x: 60, y: 210), heading: 0)
        run(world, for: 0.25)
        #expect(world.wetPatches.isEmpty)
        run(world, for: 0.05)
        #expect(world.wetPatches.map(\.position) == [HomePoint(x: 60, y: 210)])
    }

    @Test func aLongFrameLaysTheSamePatchesAsManyShortOnes() {
        let short = HomeWorld(mops: true), long = HomeWorld(mops: true)
        for world in [short, long] { world.driveOff() }
        run(short, for: 1)
        long.tick(dt: 1)
        #expect(short.wetPatches.count == long.wetPatches.count)
        #expect(zip(short.wetPatches, long.wetPatches).allSatisfy { $0.position.distance(to: $1.position) < 1e-6 })
    }

    @Test func bumpsLeaveNoGapInTheStripeAndNoPatchInAWall() {
        let world = HomeWorld(mops: true)
        world.place(at: HomePoint(x: 60, y: 210), heading: .pi)
        for _ in 0..<(60 * 10) {
            world.tick(dt: frame)
            for (a, b) in zip(world.wetPatches, world.wetPatches.dropFirst()) {
                #expect(a.position.distance(to: b.position) <= HomeWorld.wetPatchSpacing + 1e-6)
            }
            #expect(world.wetPatches.allSatisfy { !world.isBlocked(at: $0.position) })
        }
        #expect(world.bumpCount > 0)
        // No corner of a patch lies beyond the floor under the robot.
        let corner = HomePoint(x: HomeWorld.wetPatchLength, y: HomeWorld.wetPatchWidth).length / 2
        #expect(corner <= HomeWorld.robotRadius)
    }

    @Test func turningInFrontOfTheDockLaysNothingAndDockingEndsTheStripe() {
        let world = HomeWorld(mops: true)
        world.place(at: world.plan.dockApproach + HomePoint(angle: world.plan.dockHeading) * 40,
                    heading: world.plan.dockHeading)
        run(world, for: 0.5)
        #expect(world.pressHome())
        for _ in 0..<(60 * 30) where world.driving != .turningToDock { world.tick(dt: frame) }
        #expect(world.driving == .turningToDock)
        let newest = world.wetPatches.last?.id
        #expect(newest != nil)
        world.tick(dt: frame)
        while world.driving == .turningToDock {
            #expect(world.wetPatches.last?.id == newest)
            world.tick(dt: frame)
        }
        for _ in 0..<(60 * 5) where !world.isDocked { world.tick(dt: frame) }
        #expect(world.isDocked)
        #expect(world.wetPatches.isEmpty)
        run(world, for: 1)
        #expect(world.wetPatches.isEmpty)
    }

    // MARK: - Drying

    @Test func aPatchOnlyDriesAndIsGoneAfterSixSecondsOfDriving() {
        let world = HomeWorld(mops: true)
        world.place(at: HomePoint(x: 60, y: 210), heading: 0)
        var wetness: [Int: Double] = [:]
        var framesSeen: [Int: Int] = [:]
        for _ in 0..<(60 * 10) {
            world.tick(dt: frame)
            for patch in world.wetPatches {
                #expect(patch.wetness > 0 && patch.wetness <= 1)
                if let before = wetness[patch.id] { #expect(patch.wetness < before) }
                wetness[patch.id] = patch.wetness
                framesSeen[patch.id, default: 0] += 1
            }
        }
        let wet = Set(world.wetPatches.map(\.id))
        let dried = framesSeen.filter { !wet.contains($0.key) }
        #expect(dried.count > 10)
        for (id, frames) in dried {
            #expect(abs(Double(frames) * frame - 6) <= 1.5 * frame, "patch \(id) lasted \(frames) frames")
        }
        // Never more than six seconds' worth at once.
        #expect(Double(wet.count) <= HomeWorld.wetPatchLifetime * HomeWorld.driveSpeed / HomeWorld.wetPatchSpacing + 1)
    }

    @Test func aPausedCleanHoldsTheStripeStill() {
        let world = HomeWorld(mops: true)
        world.driveOff()
        run(world, for: 1)
        let before = world.wetPatches
        let pause = CleanPause()
        #expect(pause.pause(world))
        for _ in 0..<600 { pause.tick(world, dt: frame) }
        #expect(!before.isEmpty)
        #expect(world.wetPatches == before)
    }

    // MARK: - What it leaves alone

    /// The same auto clean by a robot with a mop and one without, in the home,
    /// in the loading bay and in the car bay. Any spill is left out: it is the
    /// one thing the two handle differently, as `MopAndSpillTests` covers.
    @Test(arguments: Place.allCases)
    func aMopChangesNothingElseAboutAClean(place: Place) {
        var plan = switch place {
        case .home: FloorPlan.standard
        case .warehouse: bay
        case .garage: FloorPlan.garage.opening(only: [.carBay])
        }
        plan.spills = []
        let mopping = HomeWorld(plan: plan, mops: true), dry = HomeWorld(plan: plan)
        for world in [mopping, dry] {
            world.driveOff()
            world.setAutoCleaning(true)
        }
        var mostWet = 0
        for _ in 0..<(60 * 300) where !(mopping.isDocked && dry.isDocked) {
            mopping.tick(dt: frame)
            dry.tick(dt: frame)
            mostWet = max(mostWet, mopping.wetPatches.count)
            let isSame = mopping.robotPosition == dry.robotPosition && mopping.heading == dry.heading
                && mopping.driving == dry.driving && mopping.messes == dry.messes
                && mopping.caughtCount == dry.caughtCount && mopping.binLevel == dry.binLevel
                && mopping.printsLaidCount == dry.printsLaidCount
                && mopping.cleanedCells.count == dry.cleanedCells.count
            #expect(isSame)
            #expect(dry.wetPatches.isEmpty)
            if !isSame { break }
        }
        #expect(mostWet > 0)
        #expect(mopping.isDocked && mopping.isAllClean)
        #expect(mopping.cleanedCells == dry.cleanedCells)
    }
}

/// A sticky spill met by a robot with a mop, which wipes it up from its edge
/// and leaves no prints.
@MainActor
struct MopAndSpillTests {

    private let frame = 1.0 / 60

    private var bay: FloorPlan { FloorPlan.warehouse.opening(only: [.loadingBay]) }
    private var spill: Spill { bay.spills[0] }

    /// How far below the spill's middle `atTheEdge` drives past it.
    private let edgeOffset = 25.0

    /// The loading bay with no crumbs, only its spill.
    private var onlyTheSpill: FloorPlan {
        let bay = bay
        return FloorPlan(
            size: bay.size, rooms: bay.rooms, walls: bay.walls, doorways: bay.doorways,
            openRooms: bay.openRooms, furniture: bay.furniture,
            dockPosition: bay.dockPosition, dockHeading: bay.dockHeading,
            parcelPosition: bay.parcelPosition, messPositions: [], spills: bay.spills
        )
    }

    private func run(_ world: HomeWorld, for seconds: Double) {
        for _ in 0..<Int((seconds / frame).rounded()) { world.tick(dt: frame) }
    }

    private func hasSpill(_ world: HomeWorld) -> Bool {
        world.messes.contains { $0.kind == .spill(radius: spill.radius) }
    }

    /// A robot just left of the spill, facing right to cross its edge without
    /// ever coming near enough to its middle to clean it with no mop.
    private func atTheEdge(of plan: FloorPlan, mops: Bool) -> HomeWorld {
        let world = HomeWorld(plan: plan, mops: mops)
        world.place(at: spill.centre + HomePoint(x: -spill.radius - 10, y: edgeOffset), heading: 0)
        return world
    }

    @Test func drivingIntoTheEdgeWipesTheSpillUpAtOnce() throws {
        #expect(edgeOffset > spill.radius * HomeWorld.spillCleanShare)
        let world = atTheEdge(of: onlyTheSpill, mops: true)
        for _ in 0..<120 where world.spillEntryCount == 0 {
            #expect(world.restingMesses.contains { $0.kind == .spill(radius: spill.radius) })
            world.tick(dt: frame)
        }
        #expect(world.spillEntryCount == 1)

        // Shrinking where it lies from the step the robot drove into it, and
        // still mess until it is gone.
        #expect(!world.restingMesses.contains { $0.kind == .spill(radius: spill.radius) })
        let shrinking = try #require(world.pickUpFlights.first { $0.mess.kind == .spill(radius: spill.radius) })
        #expect(shrinking.position == spill.centre)
        run(world, for: HomeWorld.spillShrinkDuration - 0.05)
        #expect(hasSpill(world))
        #expect(world.caughtCount == 0)
        run(world, for: 0.1)
        #expect(!hasSpill(world))
        #expect(world.caughtCount == 1)
    }

    @Test func aRobotWithNoMopLeavesTheSameEdgeStickyAndPrinted() {
        let world = atTheEdge(of: bay, mops: false)
        run(world, for: 2)
        #expect(hasSpill(world))
        #expect(world.spillEntryCount == 1)
        #expect(world.printsLaidCount > 0)
    }

    /// Across the edge and across the middle, with crumbs left so the clean is
    /// not over, and on for longer than the wheels would have stayed sticky.
    @Test(arguments: [25.0, 0])
    func theWheelsNeverGoStickyAndLayNoPrints(offset: Double) {
        let world = HomeWorld(plan: bay, mops: true)
        world.place(at: spill.centre + HomePoint(x: -spill.radius - 10, y: offset), heading: 0)
        let distance = 2 * spill.radius + 10 + HomeWorld.stickyDistance + 40
        for _ in 0..<Int(distance / HomeWorld.driveSpeed / frame) {
            world.tick(dt: frame)
            #expect(!world.areWheelsSticky)
            #expect(world.wheelStickiness == 0)
        }
        #expect(!hasSpill(world))
        #expect(!world.isAllClean)
        #expect(world.spillEntryCount == 1)
        #expect(world.printsLaidCount == 0)
        #expect(!world.messes.contains { if case .wheelPrint = $0.kind { true } else { false } })
    }

    @Test func theMopDoesNotReachASpillItIsOnlyFacing() {
        let world = HomeWorld(plan: bay, mops: true)
        world.place(at: spill.centre + HomePoint(x: spill.radius + 6, y: 0), heading: .pi)
        world.tick(dt: frame)
        #expect(world.restingMesses.contains { $0.kind == .spill(radius: spill.radius) })
        #expect(world.spillEntryCount == 0)
    }

    @Test func aSpillWipedLastEndsTheClean() {
        let world = atTheEdge(of: onlyTheSpill, mops: true)
        for _ in 0..<180 where hasSpill(world) {
            #expect(!world.isAllClean)
            #expect(world.binLevel == 0)
            world.tick(dt: frame)
        }
        #expect(world.isAllClean)
        #expect(world.binLevel == 1)
        #expect(world.isHomeButtonShowing)
        #expect(world.parcelSpot != nil)
    }

    /// The whole loading bay by auto clean, after first crossing the spill's
    /// edge, by a robot with a mop and by one without.
    @Test(arguments: [true, false])
    func theCleanEndsWithAFullBinWithAMopOrWithout(mops: Bool) {
        let world = atTheEdge(of: bay, mops: mops)
        run(world, for: 2)
        #expect(hasSpill(world) == !mops)
        world.setAutoCleaning(true)
        for _ in 0..<(60 * 300) where !world.isDocked { world.tick(dt: frame) }
        #expect(world.isDocked)
        #expect(world.isAllClean)
        #expect(world.binLevel == 1)
        #expect((world.printsLaidCount == 0) == mops)
        #expect(world.caughtCount == bay.messPositions.count + 1 + world.printsLaidCount)
    }
}

/// A tick longer than any slow frame: the phone was locked or another app was
/// open, and the clean waits where it was left.
@MainActor
struct TimeAwayTests {

    private let frame = 1.0 / 60

    /// How long the app is away in these tests, in seconds.
    private let timeAway = 600.0

    /// Everything about a clean that can be seen or heard.
    private struct Snapshot: Equatable {
        let robotPosition: HomePoint
        let heading: Double
        let driving: HomeWorld.Driving
        let messes: [Mess]
        let cleanedCells: Set<FloorCell>
        let pickUps: [PickUp]
        let caughtCount: Int
        let bumpCount: Int
        let binLevel: Double
        let binFill: Double
        let wetPatches: [WetPatch]
        let trailHome: [HomePoint]
        let isAutoCleaning: Bool
        let timeAutoCleaning: TimeInterval?
        let timeSinceLastPickUp: TimeInterval
        let timeSinceAllClean: TimeInterval?
        let timeSinceDocked: TimeInterval?

        @MainActor init(_ world: HomeWorld) {
            robotPosition = world.robotPosition
            heading = world.heading
            driving = world.driving
            messes = world.messes
            cleanedCells = world.cleanedCells
            pickUps = world.pickUps
            caughtCount = world.caughtCount
            bumpCount = world.bumpCount
            binLevel = world.binLevel
            binFill = world.binFill
            wetPatches = world.wetPatches
            trailHome = world.trailHome
            isAutoCleaning = world.isAutoCleaning
            timeAutoCleaning = world.timeAutoCleaning
            timeSinceLastPickUp = world.timeSinceLastPickUp
            timeSinceAllClean = world.timeSinceAllClean
            timeSinceDocked = world.timeSinceDocked
        }
    }

    private func run(_ world: HomeWorld, for seconds: Double) {
        for _ in 0..<Int((seconds / frame).rounded()) { world.tick(dt: frame) }
    }

    private func runUntilDocked(_ world: HomeWorld, within seconds: Double) {
        for _ in 0..<Int(seconds / frame) where !world.isDocked { world.tick(dt: frame) }
    }

    /// The standard home with its crumbs only at `messes`.
    private func home(withMessAt messes: [HomePoint], mops: Bool = false) -> HomeWorld {
        let standard = FloorPlan.standard
        return HomeWorld(plan: FloorPlan(
            size: standard.size, rooms: standard.rooms, walls: standard.walls, doorways: standard.doorways,
            openRooms: standard.openRooms, furniture: standard.furniture,
            dockPosition: standard.dockPosition, dockHeading: standard.dockHeading,
            parcelPosition: standard.parcelPosition, messPositions: messes
        ), mops: mops)
    }

    /// Driven by hand for 3 seconds, with a crumb just caught and still sliding
    /// in, wet floor behind the robot and another crumb left far off.
    private func midClean() -> HomeWorld {
        let world = home(withMessAt: [HomePoint(x: 290, y: 250), HomePoint(x: 526, y: 174)], mops: true)
        world.place(at: HomePoint(x: 60, y: 250), heading: 0)
        run(world, for: 3)
        #expect(world.driving == .free)
        #expect(world.pickUps.count == 1)
        #expect(world.messes.count == 1)
        #expect(!world.wetPatches.isEmpty)
        return world
    }

    /// Part-way home with every mess caught.
    private func partWayHome() -> HomeWorld {
        let world = home(withMessAt: [HomePoint(x: 250, y: 250)])
        world.place(at: HomePoint(x: 180, y: 250), heading: 0)
        run(world, for: 1)
        #expect(world.isAllClean)
        if case .home = world.driving {} else { Issue.record("the robot is not on its way home") }
        return world
    }

    /// Every mess caught and the stick let go a second ago, so the robot is
    /// part-way through its wait before it sets off home again.
    private func waitingToHeadHome() -> HomeWorld {
        let world = partWayHome()
        world.turn(0)
        world.letGo()
        run(world, for: 1)
        #expect(world.driving == .free)
        return world
    }

    /// Back on the dock for half a second, before the bin is emptied.
    private func justDocked() -> HomeWorld {
        let world = partWayHome()
        runUntilDocked(world, within: 30)
        #expect(world.isDocked)
        run(world, for: 0.5)
        #expect(world.binFill == 1)
        return world
    }

    /// The whole home, 3 seconds into cleaning it by itself.
    private func autoCleaning() -> HomeWorld {
        let world = HomeWorld()
        world.place(at: HomePoint(x: 60, y: 210), heading: 0)
        world.setAutoCleaning(true)
        run(world, for: 3)
        #expect(world.isAutoCleaning)
        #expect(!world.isAllClean)
        return world
    }

    @Test func aCleanWaitsWhereItWasLeftAndDrivesOnAtTheUsualSpeed() {
        let world = midClean()
        let left = Snapshot(world)
        world.tick(dt: timeAway)
        #expect(Snapshot(world) == left)

        world.tick(dt: frame)
        #expect(abs(world.robotPosition.distance(to: left.robotPosition) - HomeWorld.driveSpeed * frame) < 1e-9)
        #expect(world.heading == left.heading)
    }

    @Test func aRobotPartWayHomeIsStillOnItsWayAndThenDocks() {
        let world = partWayHome()
        let left = Snapshot(world)
        world.tick(dt: timeAway)
        #expect(Snapshot(world) == left)
        #expect(world.isOnTripHome)

        runUntilDocked(world, within: 30)
        #expect(world.isDocked)
        #expect(world.robotPosition == world.plan.dockPosition)
        #expect(world.timeSinceDocked == 0)
    }

    @Test func anAutoCleanWaitsWhereItWasLeftAndThenFinishes() {
        let world = autoCleaning()
        let left = Snapshot(world)
        world.tick(dt: timeAway)
        #expect(Snapshot(world) == left)
        #expect(world.isAutoCleaning)

        runUntilDocked(world, within: 300)
        #expect(world.isDocked)
        #expect(world.isAllClean)
    }

    @Test func theDockingWaitsWhereItWasLeft() {
        let world = justDocked()
        let left = Snapshot(world)
        world.tick(dt: timeAway)
        #expect(Snapshot(world) == left)
    }

    /// Beside a clean that was never left, the one that was goes on exactly the
    /// same, so nothing out of sight moved on either.
    @Test func aCleanThatWasLeftGoesOnLikeOneThatWasNot() {
        for scene in [midClean, partWayHome, waitingToHeadHome, justDocked, autoCleaning] {
            let left = scene()
            let stayed = scene()
            left.tick(dt: timeAway)
            #expect(Snapshot(left) == Snapshot(stayed))
            for _ in 0..<(60 * 4) {
                left.tick(dt: frame)
                stayed.tick(dt: frame)
            }
            #expect(Snapshot(left) == Snapshot(stayed))
        }
    }

    @Test func fiveSecondsIsStillASlowFrameAndAnyLongerIsTimeAway() {
        let start = HomePoint(x: 60, y: 250)
        let world = home(withMessAt: [HomePoint(x: 526, y: 174)])
        world.place(at: start, heading: 0)
        world.tick(dt: 5.001)
        #expect(world.robotPosition == start)
        #expect(world.timeSinceLastPickUp == 0)

        world.tick(dt: 5)
        #expect(world.robotPosition.distance(to: start) > HomeWorld.driveSpeed)
        #expect(world.timeSinceLastPickUp == 5)
    }

    /// The screen's own time stands still while the phone is asleep.
    @Test func aFrameLastsAsLongAsTheScreenSaysUnlessTheClockSaysTheAppWasAway() {
        #expect(FrameLink.elapsed(onScreen: frame, onClock: frame + 0.004) == frame)
        #expect(FrameLink.elapsed(onScreen: 0.5, onClock: 0.5) == 0.5)
        #expect(FrameLink.elapsed(onScreen: frame, onClock: timeAway) == timeAway)
    }
}
