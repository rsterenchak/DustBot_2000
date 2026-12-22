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
        for size in [FloorPlan.standard.size, FloorPlan.warehouse.size] {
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

    @Test func aNewTouchReplacesTheOldSpot() {
        let world = HomeWorld()
        world.place(at: HomePoint(x: 266, y: 220), heading: 0)

        MapTouch.send(world, to: HomePoint(x: 420, y: 100))
        let second = HomePoint(x: 360, y: 290)
        MapTouch.send(world, to: second)

        #expect(MapTouch.destination(in: world) == second)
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
