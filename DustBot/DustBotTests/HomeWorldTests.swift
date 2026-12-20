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
        #expect(Set(world.plan.rooms.map(\.kind)) == Set(RoomKind.allCases))
        #expect(Set(world.plan.furniture.map(\.kind)) == Set(FurnitureKind.allCases))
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

    // MARK: - Cleaning

    @Test func drivingOverMessRemovesItAndCleansTheFloor() {
        let world = HomeWorld()
        let mess = world.messes.first { $0.position == HomePoint(x: 366, y: 278) }!
        world.place(at: HomePoint(x: mess.position.x - 50, y: mess.position.y), heading: 0)

        run(world, for: 0.5)
        #expect(world.messes.contains(mess))

        run(world, for: 0.5)
        #expect(!world.messes.contains(mess))
        #expect(world.isCleaned(world.cell(containing: mess.position)))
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
}
