//
//  MapTests.swift
//  DustBotTests
//

import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import DustBot

@MainActor
struct MapTests {

    private let plan = FloorPlan.standard

    // MARK: - Fitting the home on the screen

    @Test func theHomeFitsInsideTheAreaWithoutStretching() {
        let area = CGRect(x: 104, y: 16, width: 540, height: 360)
        let layout = MapLayout(planSize: plan.size, fitting: area)
        let frame = layout.homeFrame

        #expect(frame.minX >= area.minX - 1e-9)
        #expect(frame.maxX <= area.maxX + 1e-9)
        #expect(frame.minY >= area.minY - 1e-9)
        #expect(frame.maxY <= area.maxY + 1e-9)
        #expect(abs(frame.width / frame.height - plan.size.x / plan.size.y) < 1e-9)
        // It fills the area in its tighter direction.
        #expect(abs(frame.width - area.width) < 1e-9 || abs(frame.height - area.height) < 1e-9)
    }

    /// The Map view's area beside its controls, and the mini map's card, on
    /// phones from the smallest to the largest.
    @Test(arguments: [CGSize(width: 568, height: 320), CGSize(width: 844, height: 390), CGSize(width: 932, height: 430)])
    func theWarehouseFitsTheMapAndTheMiniMap(screen: CGSize) {
        let warehouse = FloorPlan.warehouse.size
        let areas = [
            MapLayout.area(in: screen),
            CGRect(x: 4, y: 4, width: 116, height: 72),
        ]
        for area in areas {
            let frame = MapLayout(planSize: warehouse, fitting: area).homeFrame
            #expect(frame.width > 0 && frame.height > 0)
            #expect(area.insetBy(dx: -1e-9, dy: -1e-9).contains(frame))
            #expect(abs(frame.width / frame.height - warehouse.x / warehouse.y) < 1e-9)
        }
    }

    @Test(arguments: [CGSize(width: 568, height: 320), CGSize(width: 844, height: 390), CGSize(width: 932, height: 430)])
    func thePauseAndHomeButtonsNeverCoverTheHome(screen: CGSize) {
        let buttons = CleanButtonsLayout.map
        let corner = CleanButtonsLayout.margin
        for size in Place.allCases.map(\.plan.size) {
            let home = MapLayout(planSize: size, fitting: MapLayout.area(in: screen)).homeFrame
            #expect(!home.intersects(buttons.pauseFrame.offsetBy(dx: corner, dy: corner)))
            #expect(!home.intersects(buttons.homeFrame.offsetBy(dx: corner, dy: corner)))
        }
    }

    @Test func theHomeIsCentredInTheArea() {
        let area = CGRect(x: 100, y: 0, width: 900, height: 300)
        let layout = MapLayout(planSize: plan.size, fitting: area)

        #expect(abs(layout.homeFrame.midX - area.midX) < 1e-9)
        #expect(abs(layout.homeFrame.midY - area.midY) < 1e-9)
    }

    @Test func aTouchMapsToTheHomePointDrawnUnderIt() {
        let layout = MapLayout(planSize: plan.size, fitting: CGRect(x: 104, y: 22, width: 600, height: 380))
        let sofa = plan.furniture.first { $0.kind == .sofa }!.footprint.center

        let onScreen = layout.screenPoint(for: sofa)
        let back = layout.homePoint(for: onScreen)

        #expect(abs(back.x - sofa.x) < 1e-9)
        #expect(abs(back.y - sofa.y) < 1e-9)
        #expect(layout.homePoint(for: layout.origin) == .zero)
    }

    @Test func onlyTouchesOnTheHomeCount() {
        let layout = MapLayout(planSize: plan.size, fitting: CGRect(x: 104, y: 22, width: 564, height: 346))

        #expect(layout.isInsideHome(layout.screenPoint(for: HomePoint(x: 100, y: 100))))
        #expect(!layout.isInsideHome(CGPoint(x: 40, y: 40)))
        #expect(!layout.isInsideHome(CGPoint(x: layout.homeFrame.maxX + 20, y: 40)))
    }

    // MARK: - Touch to send

    @Test func touchingTheFloorRingsThatSpotAndTheRobotDrivesThere() {
        let world = HomeWorld()
        world.place(at: HomePoint(x: 266, y: 220), heading: 0)
        let spot = HomePoint(x: 420, y: 100)

        let ring = try! #require(MapTouch.send(world, to: spot))

        #expect(ring == spot)
        #expect(MapTouch.destination(in: world) == spot)
        #expect(world.plannedRoute.last == spot)

        for _ in 0..<(60 * 20) where MapTouch.destination(in: world) != nil {
            world.tick(dt: 1.0 / 60)
        }
        #expect(world.robotPosition.distance(to: spot) <= HomeWorld.driveSpeed / 60 * 2)
        // Once there the ring goes and the robot carries on, never stopping.
        #expect(MapTouch.destination(in: world) == nil)
        #expect(world.speed == HomeWorld.driveSpeed)
    }

    @Test func touchingFurnitureRingsTheNearestReachableFloor() {
        let world = HomeWorld()
        world.place(at: HomePoint(x: 266, y: 220), heading: 0)
        let sofa = plan.furniture.first { $0.kind == .sofa }!.footprint

        let ring = try! #require(MapTouch.send(world, to: sofa.center))

        #expect(!sofa.contains(ring))
        #expect(!world.isBlocked(at: ring))
        // The nearest floor: just clear of the sofa's front edge, not across the room.
        #expect(ring.distance(to: sofa.closestPoint(to: ring)) <= HomeWorld.robotRadius + HomeWorld.cellSize * 2)
    }

    @Test func touchingAClosedRoomRingsTheNearestOpenFloor() {
        let world = HomeWorld(plan: plan.opening(only: [.livingRoom]))
        world.place(at: HomePoint(x: 150, y: 250), heading: 0)
        let living = world.plan.rooms.first { $0.kind == .livingRoom }!.frame

        let ring = try! #require(MapTouch.send(world, to: HomePoint(x: 330, y: 83)))

        #expect(living.contains(ring))
        #expect(!world.isBlocked(at: ring))
        // Just this side of the kitchen door, not across the room.
        #expect(ring.distance(to: HomePoint(x: 300, y: 83)) <= HomeWorld.robotRadius + HomeWorld.cellSize * 2)
    }

    @Test func theDottedRouteKeepsClearOfFurniture() {
        let world = HomeWorld()
        world.place(at: HomePoint(x: 40, y: 230), heading: 0)

        MapTouch.send(world, to: HomePoint(x: 230, y: 110))

        var from = world.robotPosition
        for stop in world.plannedRoute {
            let samples = max(1, Int(from.distance(to: stop).rounded(.up)))
            for i in 0...samples {
                let p = from + (stop - from) * (Double(i) / Double(samples))
                #expect(!world.isBlocked(at: p))
            }
            from = stop
        }
    }

    @Test func noRingWhileDrivingFreelyOrHeadingHome() {
        let world = HomeWorld()
        world.place(at: HomePoint(x: 266, y: 220), heading: 0)
        #expect(MapTouch.destination(in: world) == nil)

        MapTouch.send(world, to: HomePoint(x: 420, y: 100))
        #expect(MapTouch.destination(in: world) != nil)

        world.sendHome()
        #expect(MapTouch.destination(in: world) == nil)
        #expect(!world.plannedRoute.isEmpty)
    }

    @Test func touchingTheMapLeavesADockedRobotOnItsDock() {
        let world = HomeWorld()
        #expect(world.isDocked)
        #expect(MapTouch.send(world, to: HomePoint(x: 420, y: 100)) == nil)
        #expect(world.isDocked)
    }

    @Test func touchingTheMapSendsAParkedRobotOff() {
        let world = HomeWorld()
        world.place(at: HomePoint(x: 150, y: 250), heading: 0)
        #expect(world.pressHome())
        for _ in 0..<(60 * 30) where !world.isDocked { world.tick(dt: 1.0 / 60) }
        #expect(world.isParked)

        let spot = HomePoint(x: 420, y: 100)
        #expect(MapTouch.send(world, to: spot) == spot)
        #expect(!world.isDocked)
        #expect(MapTouch.destination(in: world) == spot)
        for _ in 0..<60 { world.tick(dt: 1.0 / 60) }
        #expect(world.robotPosition.distance(to: world.plan.dockPosition) > HomeWorld.robotRadius)
    }

    @Test func aNewTouchReplacesTheOldSpot() {
        let world = HomeWorld()
        world.place(at: HomePoint(x: 266, y: 220), heading: 0)

        MapTouch.send(world, to: HomePoint(x: 420, y: 100))
        let second = HomePoint(x: 360, y: 290)
        MapTouch.send(world, to: second)

        #expect(MapTouch.destination(in: world) == second)
    }

    // MARK: - The spill and its prints

    /// The Map view's area on a phone, and the mini map's card.
    @Test(arguments: [MapLayout.area(in: CGSize(width: 844, height: 390)), CGRect(x: 4, y: 4, width: 116, height: 72)])
    func theSpillIsDrawnAtItsPlaceAndSize(area: CGRect) throws {
        let warehouse = FloorPlan.warehouse
        let spill = try #require(warehouse.spills.first)
        let layout = MapLayout(planSize: warehouse.size, fitting: area)
        let bounds = SpillArt.puddle(centre: spill.centre, radius: spill.radius, in: layout).boundingRect
        let corner = layout.screenPoint(for: HomePoint(x: 76, y: 286))
        #expect(abs(bounds.minX - corner.x) < 1e-6)
        #expect(abs(bounds.minY - corner.y) < 1e-6)
        #expect(abs(bounds.width - 68 * layout.scale) < 1e-6)
        #expect(abs(bounds.height - 68 * layout.scale) < 1e-6)

        // Shrinking, it stays where it is.
        let half = SpillArt.puddle(centre: spill.centre, radius: spill.radius, size: 0.5, in: layout).boundingRect
        #expect(abs(half.midX - bounds.midX) < 1e-6 && abs(half.midY - bounds.midY) < 1e-6)
        #expect(abs(half.width - bounds.width / 2) < 1e-6)
    }

    @Test func aPrintIsDrawnAlongItsHeading() {
        let layout = MapLayout(planSize: HomePoint(x: 100, y: 100), fitting: CGRect(x: 0, y: 0, width: 100, height: 100))
        let spot = HomePoint(x: 50, y: 40)
        let across = SpillArt.printBars(at: spot, heading: 0, in: layout)
        let down = SpillArt.printBars(at: spot, heading: .pi / 2, in: layout)
        let long = WheelPrint.barLength, wide = 3 * WheelPrint.wheelWidth
        #expect(abs(across.boundingRect.width - long) < 1e-6)
        #expect(abs(across.boundingRect.height - wide) < 1e-6)
        #expect(abs(down.boundingRect.width - wide) < 1e-6)
        #expect(abs(down.boundingRect.height - long) < 1e-6)
        for path in [across, down] {
            #expect(abs(path.boundingRect.midX - 50) < 1e-6)
            #expect(abs(path.boundingRect.midY - 40) < 1e-6)
            // Two bars with a gap between them.
            #expect(!path.contains(CGPoint(x: 50, y: 40)))
        }
        #expect(across.contains(CGPoint(x: 50, y: 44)) && across.contains(CGPoint(x: 50, y: 36)))
    }

    @Test func theHintRingAroundASpillIsAsWideAsTheSpill() {
        let spill = Mess(id: 9, position: HomePoint(x: 110, y: 320), kind: .spill(radius: 34))
        let print = Mess(id: 10, position: HomePoint(x: 180, y: 345), kind: .wheelPrint(heading: 0))
        let crumb = Mess(id: 0, position: HomePoint(x: 160, y: 60))
        #expect(HintRing.mapRadius(around: spill, at: 0) == 34)
        #expect(HintRing.miniMapRadius(around: spill, at: 0, scale: 0.13) == 34 * 0.13)
        for mess in [print, crumb] {
            #expect(HintRing.mapRadius(around: mess, at: 0) == 8)
            #expect(HintRing.mapRadius(around: mess, at: 1) == 26)
            #expect(HintRing.miniMapRadius(around: mess, at: 0, scale: 0.13) == 3)
            #expect(HintRing.miniMapRadius(around: mess, at: 1, scale: 0.13) == 10)
        }
        #expect(HintRing.mapRadius(around: spill, at: 1) > HintRing.mapRadius(around: spill, at: 0))
    }

    // MARK: - The robot

    private static let robotSpot = HomePoint(x: 200, y: 120)
    private static let otherShapes = BodyShape.allCases.filter { $0 != .round }

    /// The size `shape` is drawn on the Map with its front at the top, worked
    /// out from its picture: 142 points of it are the round robot's radius.
    private func drawnBounds(_ shape: BodyShape) -> CGRect {
        let scale = MapArt.bodyRadius / 142
        let picture = RobotTopArt.outline(shape, inset: 0).boundingRect
        return CGRect(x: (picture.minX - 150) * scale, y: (picture.minY - 150) * scale,
                      width: picture.width * scale, height: picture.height * scale)
    }

    @Test(arguments: [0, 0.7, Double.pi / 2, .pi, -2.5])
    func theRoundRobotIsTheSameDiscAsEver(heading: Double) {
        let spot = Self.robotSpot
        let robot = MapRobot(.round, at: spot, heading: heading)
        for (path, middle, radius) in [(robot.body, spot.y, 19.0), (robot.shadow, spot.y + 4, 20)] {
            // The curve's own bounds: `boundingRect` is loose around a circle
            // that has been turned part of the way to the next quarter.
            let bounds = path.cgPath.boundingBoxOfPath
            #expect(abs(bounds.minX - (spot.x - radius)) < 0.01)
            #expect(abs(bounds.maxX - (spot.x + radius)) < 0.01)
            #expect(abs(bounds.minY - (middle - radius)) < 0.01)
            #expect(abs(bounds.maxY - (middle + radius)) < 0.01)
        }
    }

    @Test func everyOtherRobotHasAnOutlineOfItsOwn() {
        /// Which of a grid of points around the robot lie on it.
        func covered(_ shape: BodyShape) -> [Bool] {
            let body = MapRobot(shape, at: .zero, heading: 0).body
            return stride(from: -20.0, through: 20, by: 1).flatMap { x in
                stride(from: -20.0, through: 20, by: 1).map { y in body.contains(CGPoint(x: x, y: y)) }
            }
        }
        let all = BodyShape.allCases.map(covered)
        for i in all.indices {
            for j in all.indices where j > i {
                let differing = zip(all[i], all[j]).filter { $0 != $1 }.count
                #expect(differing > 20, "\(BodyShape.allCases[i]) looks like \(BodyShape.allCases[j])")
            }
        }
    }

    /// Facing right, down and left on the screen.
    @Test(arguments: otherShapes, [0, Double.pi / 2, .pi])
    func theRobotsFrontFollowsItsHeading(shape: BodyShape, heading: Double) {
        let spot = Self.robotSpot
        let robot = MapRobot(shape, at: spot, heading: heading)
        let drawn = drawnBounds(shape)
        let bounds = robot.body.boundingRect
        let (front, back): (CGFloat, CGFloat) = switch heading {
        case 0: (bounds.maxX - spot.x, spot.x - bounds.minX)
        case .pi: (spot.x - bounds.minX, bounds.maxX - spot.x)
        default: (bounds.maxY - spot.y, spot.y - bounds.minY)
        }
        #expect(abs(front + drawn.minY) < 0.02)
        #expect(abs(back - drawn.maxY) < 0.02)

        // The bumper is on the front's side.
        let ahead = HomePoint(angle: heading)
        let bumper = robot.bumper.boundingRect
        let reach = (bumper.midX - spot.x) * ahead.x + (bumper.midY - spot.y) * ahead.y
        #expect(reach > MapArt.bumperRadius / 2)
    }

    /// The sweeper's brushes and the drum vac's nozzle stick out in front, and
    /// nothing reaches as far behind, so a robot drawn back to front would show
    /// here.
    @Test(arguments: [0, Double.pi / 2, .pi])
    func whatSticksOutInFrontIsDrawnInFront(heading: Double) {
        let spot = Self.robotSpot
        let ahead = HomePoint(angle: heading), across = HomePoint(angle: heading + .pi / 2)
        func isOnRobot(_ shape: BodyShape, ahead a: Double, across b: Double) -> Bool {
            MapRobot(shape, at: spot, heading: heading).body
                .contains(CGPoint(x: spot.x + ahead.x * a + across.x * b, y: spot.y + ahead.y * a + across.y * b))
        }
        for side in [-1.0, 1] {
            #expect(isOnRobot(.sweeper, ahead: 10, across: side * 14))
            #expect(!isOnRobot(.sweeper, ahead: -14, across: side * 14))
            #expect(isOnRobot(.drumVac, ahead: 15, across: side * 8))
            #expect(!isOnRobot(.drumVac, ahead: -15, across: side * 8))
        }
    }

    @Test(arguments: BodyShape.allCases, [0, 0.7, Double.pi / 2, .pi])
    func theBinsWindowIsTheSameOnEveryRobotWhicheverWayItFaces(shape: BodyShape, heading: Double) {
        let robot = MapRobot(shape, at: Self.robotSpot, heading: heading)
        #expect(robot.binWindow == CGRect(x: 192, y: 114, width: 16, height: 12))
        #expect(robot.body.contains(CGPoint(x: 200, y: 120)))
    }

    @Test(arguments: BodyShape.allCases)
    func theDocksTowerIsOverTheBackOfEveryParkedRobot(shape: BodyShape) {
        let robot = MapRobot(shape, at: plan.dockPosition, heading: plan.dockHeading)
        let tower = DockFromAbove(in: MapArt.dockFrame(at: plan.dockPosition)).tower
        let back = robot.body.boundingRect.minX
        #expect(tower.minX < robot.binWindow.minX)
        #expect(tower.maxX > back + 5)
    }

    // MARK: - The dock's pulse

    @Test func theDockRingStartsJustOutsideTheDockAndGrowsAndFadesLikeTheMessHint() {
        let corner = DockPulse.mapDockSize.length / 2
        #expect(DockPulse.mapRadius(at: 0) > corner)
        #expect(abs(DockPulse.mapRadius(at: 1) - DockPulse.mapRadius(at: 0) - 18) < 1e-9)
        #expect(DockPulse.miniMapRadius(at: 1) > DockPulse.miniMapRadius(at: 0))
        #expect(DockPulse.opacity(at: 0) == 1)
        #expect(DockPulse.opacity(at: 1) == 0)
    }

    @Test func theDockRingIsCentredOnTheDockTheMapDraws() {
        let centre = DockPulse.mapCentre(of: plan)
        #expect(centre.y == plan.dockPosition.y)
        #expect(abs(centre.x - (plan.dockPosition.x - 5)) < 1e-9)
    }

    @Test func theDockRingKeepsTimeWithTheButtonAndHoldsStillWithReduceMotion() {
        let time = Date(timeIntervalSinceReferenceDate: MessPulse.period * 3.3)
        #expect(DockPulse.progress(at: time, still: false) == MessPulse.progress(at: time))
        #expect(DockPulse.progress(at: time, still: true) == 0)
    }

    // MARK: - The trail home

    @Test func theTrailIsDrawnAsOneSmallDotPerPoint() {
        let points = [CGPoint(x: 10, y: 20), CGPoint(x: 40, y: 20)]
        let dots = TrailDots.path(for: points, radius: TrailDots.miniMapRadius)
        let bounds = dots.boundingRect
        #expect(abs(bounds.minX - (10 - TrailDots.miniMapRadius)) < 1e-6)
        #expect(abs(bounds.maxX - (40 + TrailDots.miniMapRadius)) < 1e-6)
        #expect(abs(bounds.height - 2 * TrailDots.miniMapRadius) < 1e-6)
        #expect(TrailDots.path(for: [], radius: TrailDots.mapRadius).isEmpty)
        // Faint, yet at least two points across wherever they are drawn.
        #expect(TrailDots.opacity == 0.5)
        #expect(2 * TrailDots.miniMapRadius >= 2)
    }
}
