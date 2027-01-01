//
//  HomeWorld.swift
//  DustBot
//

import Foundation
import Observation

/// A point or a direction in the home, in home points.
///
/// The home is measured from its top-left corner, x to the right and y down,
/// on the same scale as the floor plan in docs/mockups/map-view.html.
struct HomePoint: Equatable, Hashable {
    var x: Double
    var y: Double

    static let zero = HomePoint(x: 0, y: 0)

    var length: Double { (x * x + y * y).squareRoot() }

    func distance(to other: HomePoint) -> Double { (other - self).length }

    static func + (a: HomePoint, b: HomePoint) -> HomePoint { HomePoint(x: a.x + b.x, y: a.y + b.y) }
    static func - (a: HomePoint, b: HomePoint) -> HomePoint { HomePoint(x: a.x - b.x, y: a.y - b.y) }
    static func * (a: HomePoint, k: Double) -> HomePoint { HomePoint(x: a.x * k, y: a.y * k) }

    /// The unit vector pointing along `angle`, in radians from the +x axis.
    init(angle: Double) {
        self.init(x: cos(angle), y: sin(angle))
    }

    init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    /// The angle of this vector, in radians from the +x axis.
    var angle: Double { atan2(y, x) }

    func dot(_ other: HomePoint) -> Double { x * other.x + y * other.y }
}

/// An upright rectangle in the home.
struct HomeRect: Equatable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    var minX: Double { x }
    var minY: Double { y }
    var maxX: Double { x + width }
    var maxY: Double { y + height }
    var center: HomePoint { HomePoint(x: x + width / 2, y: y + height / 2) }

    func contains(_ point: HomePoint) -> Bool {
        point.x >= minX && point.x <= maxX && point.y >= minY && point.y <= maxY
    }

    /// The point of this rectangle, edge or inside, closest to `point`.
    func closestPoint(to point: HomePoint) -> HomePoint {
        HomePoint(x: min(max(point.x, minX), maxX), y: min(max(point.y, minY), maxY))
    }
}

/// A straight stretch of wall, drawn as a line with no thickness.
struct HomeWall: Equatable {
    var start: HomePoint
    var end: HomePoint

    /// The point on this wall closest to `point`.
    func closestPoint(to point: HomePoint) -> HomePoint {
        let along = end - start
        let lengthSquared = along.dot(along)
        guard lengthSquared > 0 else { return start }
        let t = min(max((point - start).dot(along) / lengthSquared, 0), 1)
        return start + along * t
    }
}

/// A place the robot can clean, each with its own floor plan.
enum Place: String, Codable, CaseIterable {
    case home
    case warehouse
    case garage

    /// The place's full floor plan, every room open.
    var plan: FloorPlan {
        switch self {
        case .home: .standard
        case .warehouse: .warehouse
        case .garage: .garage
        }
    }

    /// The rooms of this place.
    var rooms: [RoomKind] {
        RoomKind.allCases.filter { $0.place == self }
    }
}

enum RoomKind: CaseIterable {
    case livingRoom
    case kitchen
    case bedroom
    case loadingBay
    case aisles
    case racking
    case carBay
    case workshop
    case storage

    /// The place this room is part of.
    var place: Place {
        switch self {
        case .livingRoom, .kitchen, .bedroom: .home
        case .loadingBay, .aisles, .racking: .warehouse
        case .carBay, .workshop, .storage: .garage
        }
    }
}

struct HomeRoom: Equatable {
    let kind: RoomKind
    let frame: HomeRect
}

enum FurnitureKind: CaseIterable {
    case sofa
    case coffeeTable
    case plant
    case kitchenCounter
    case kitchenTable
    case bed
    /// A wooden pallet stacked with cardboard boxes.
    case palletOfBoxes
    /// Wooden crates, one on top of another.
    case crateStack
    case barrel
    /// A long steel shelf unit with cardboard boxes on its two boards.
    case shelfUnit
    /// A parked forklift truck, its forks flat on the floor.
    case forklift
    /// A small parked car, its nose toward the top of the map.
    case car
    /// Three car tyres lying one on another.
    case tyreStack
    /// A long wooden workbench with a vice at its left end.
    case workbench
    /// A round workshop stool.
    case stool
    /// A cabinet of tool drawers on small wheels, its front toward the left of
    /// the map.
    case toolChest
    /// A steel table with a round saw blade standing up through its middle.
    case sawTable
    /// Two bicycles side by side along a wall, the smaller one in front.
    case bikes
    /// A parked lawnmower, its front toward the top of the map and its handle
    /// behind it.
    case mower
    /// Three tins of paint, one standing on the other two.
    case paintTins
}

/// A gap in a wall that leads into a room. While that room is closed a door
/// shuts the gap, and the robot cannot pass it.
struct HomeDoorway: Equatable {
    /// The room the doorway leads into.
    let room: RoomKind
    /// The stretch of wall line the doorway leaves open.
    let span: HomeWall
}

/// A piece of furniture, as the floor space the robot cannot drive into.
struct Furniture: Equatable {
    let kind: FurnitureKind
    let footprint: HomeRect
}

/// A sticky spill on the floor when a clean starts: a round puddle the robot
/// can drive over, not a solid thing to go around.
struct Spill: Equatable {
    let centre: HomePoint
    let radius: Double
}

/// The shape of a spill, the same in every view: a round puddle with a
/// smaller, lighter sheen on it.
enum SpillShape {
    /// The sheen on a puddle, a little toward the top left on the map and
    /// wholly inside the puddle.
    static func sheen(centre: HomePoint, radius: Double) -> (centre: HomePoint, radius: Double) {
        (centre + HomePoint(x: -0.28, y: -0.28) * radius, radius * 0.42)
    }
}

/// One piece of mess on the floor.
struct Mess: Identifiable, Equatable {
    enum Kind: Equatable {
        case crumb
        /// A sticky puddle, `radius` from its middle to its edge.
        case spill(radius: Double)
        /// The mark sticky wheels left, by the way the robot faced as it was
        /// laid.
        case wheelPrint(heading: Double)
    }

    let id: Int
    /// Where it lies: the middle of a spill or a wheel print.
    let position: HomePoint
    var kind = Kind.crumb
}

/// The shape of a wheel print, the same in every view: two short bars side by
/// side, a wheel's width apart, along the way the robot was facing.
enum WheelPrint {
    /// How long each bar is, along the heading.
    static let barLength = 10.0
    /// How wide each bar is, and the gap between the two.
    static let wheelWidth = 4.0

    /// The middles of the two bars of a print at `position`, the robot's left
    /// one first.
    static func barCentres(at position: HomePoint, heading: Double) -> [HomePoint] {
        let right = HomePoint(angle: heading + .pi / 2)
        return [position - right * wheelWidth, position + right * wheelWidth]
    }
}

/// A stretch of floor a mopping robot has left wet. It is only something to
/// look at, never mess, and it dries by itself.
struct WetPatch: Identifiable, Equatable {
    let id: Int
    /// The middle of the patch.
    let position: HomePoint
    /// The way the robot faced as it drove over the spot, which the patch's
    /// length runs along.
    let heading: Double
    /// The driving time since it was laid.
    fileprivate(set) var age: TimeInterval = 0

    /// How wet it still is, from 1 as it is laid evenly down to 0 once it has
    /// dried.
    var wetness: Double { max(0, 1 - age / HomeWorld.wetPatchLifetime) }
}

/// The parts of a shelf unit on the floor plan, the same in every view. A unit
/// runs along the longer side of its footprint: steel uprights in pairs at both
/// ends and the middle, with a row of four boxes along each board, two in each
/// half.
enum ShelfUnitShape {
    /// How wide each upright is, each way.
    static let uprightSide = 4.0

    /// Whether the unit on `footprint` runs across the map rather than down it.
    static func runsAcross(_ footprint: HomeRect) -> Bool { footprint.width > footprint.height }

    /// The six uprights of the unit standing on `footprint`, against its edges.
    static func uprights(in footprint: HomeRect) -> [HomeRect] {
        let side = uprightSide
        return laidOut(in: footprint) { unit in
            [unit.minY, unit.center.y - side / 2, unit.maxY - side].flatMap { y in
                [unit.minX, unit.maxX - side].map { HomeRect(x: $0, y: y, width: side, height: side) }
            }
        }
    }

    /// The floor under each of the two boards, set in a little so the
    /// uprights stand proud of them.
    static func board(in footprint: HomeRect) -> HomeRect {
        HomeRect(x: footprint.minX + 1, y: footprint.minY + 1, width: footprint.width - 2, height: footprint.height - 2)
    }

    /// The boxes on the upper board, or on the lower one, from the top of the
    /// map down, or from its left on a unit that runs across. The long and the
    /// short ones lie the other way about below.
    static func boxes(in footprint: HomeRect, isUpper: Bool) -> [HomeRect] {
        let gap = 3.0
        let inset = uprightSide + 2
        let firstShares = isUpper ? [0.56, 0.42] : [0.44, 0.58]
        return laidOut(in: footprint) { unit in
            // From one pair of uprights to the next, less the gaps.
            let half = (unit.height - 3 * uprightSide) / 2
            let room = half - 3 * gap
            return firstShares.enumerated().flatMap { index, share -> [HomeRect] in
                let top = unit.minY + uprightSide + gap + Double(index) * (half + uprightSide)
                let first = room * share
                return [(top, first), (top + first + gap, room - first)].map { y, length in
                    HomeRect(x: unit.minX + inset, y: y, width: unit.width - 2 * inset, height: length)
                }
            }
        }
    }

    /// The parts `layout` gives a unit running down the map, for the one on
    /// `footprint`: turned on its side when that runs across.
    private static func laidOut(in footprint: HomeRect, _ layout: (HomeRect) -> [HomeRect]) -> [HomeRect] {
        guard runsAcross(footprint) else { return layout(footprint) }
        return layout(onItsSide(footprint)).map { onItsSide($0) }
    }

    /// `rect` with its x and its y swapped. Done twice, it is itself again.
    private static func onItsSide(_ rect: HomeRect) -> HomeRect {
        HomeRect(x: rect.y, y: rect.x, width: rect.height, height: rect.width)
    }
}

/// The parts of a parked forklift on the floor plan, the same in every view.
/// It faces left on the map: its two forks, then the mast they ride on, then
/// the body on four wheels with the seat in front of the counterweight. All of
/// it lies inside its footprint.
enum ForkliftShape {
    /// How far the forks reach out in front of the mast.
    static let forkLength = 40.0
    /// How thick the mast is, front to back.
    static let mastDepth = 6.0

    /// The two forks, reaching to the front edge of `footprint`.
    static func forks(in footprint: HomeRect) -> [HomeRect] {
        let width = 8.0
        return [-15.0, 7].map {
            HomeRect(x: footprint.minX, y: footprint.center.y + $0, width: forkLength, height: width)
        }
    }

    /// The two upright rails of the mast.
    static func mastRails(in footprint: HomeRect) -> [HomeRect] {
        [-20.0, 14].map {
            HomeRect(x: footprint.minX + forkLength, y: footprint.center.y + $0, width: mastDepth, height: mastDepth)
        }
    }

    /// The bars that cross from one rail of the mast to the other.
    static func mastBar(in footprint: HomeRect) -> HomeRect {
        HomeRect(x: footprint.minX + forkLength + 1, y: footprint.center.y - 14, width: mastDepth - 2, height: 28)
    }

    /// The body, from the mast to the back edge of `footprint`.
    static func body(in footprint: HomeRect) -> HomeRect {
        let front = footprint.minX + forkLength + mastDepth
        return HomeRect(x: front, y: footprint.minY + 8, width: footprint.maxX - front, height: footprint.height - 16)
    }

    /// The counterweight standing on the back of the body.
    static func counterweight(in footprint: HomeRect) -> HomeRect {
        let body = body(in: footprint)
        return HomeRect(x: body.maxX - 18, y: body.minY, width: 18, height: body.height)
    }

    /// The seat's cushion, and its back against the counterweight.
    static func seat(in footprint: HomeRect) -> (cushion: HomeRect, back: HomeRect) {
        let end = counterweight(in: footprint).minX
        let y = footprint.center.y - 11
        return (HomeRect(x: end - 22, y: y, width: 18, height: 22), HomeRect(x: end - 4, y: y, width: 4, height: 22))
    }

    /// The four wheels, standing out from the sides of the body.
    static func wheels(in footprint: HomeRect) -> [HomeRect] {
        let body = body(in: footprint)
        let across = 20.0, width = 10.0
        return [body.minX + 3, body.maxX - across - 3].flatMap { x in
            [footprint.minY, footprint.maxY - width].map { HomeRect(x: x, y: $0, width: across, height: width) }
        }
    }
}

/// The parts of a parked car on the floor plan, the same in every view. Its
/// nose points to the top of the map: a rounded body on four wheels, with a
/// long bonnet in front of the windows and a roof over them. All of it lies
/// inside its footprint.
enum CarShape {
    /// How round the corners of the body, the windows and the roof are.
    static let bodyCorner = 24.0
    static let windowCorner = 14.0
    static let roofCorner = 10.0

    /// The body, over the whole length of `footprint` and set in a little at
    /// the sides, where the wheels stand out.
    static func body(in footprint: HomeRect) -> HomeRect {
        HomeRect(x: footprint.minX + 6, y: footprint.minY, width: footprint.width - 12, height: footprint.height)
    }

    /// The windows all the way round, standing on the body behind the bonnet.
    static func windows(in footprint: HomeRect) -> HomeRect {
        let body = body(in: footprint)
        return HomeRect(x: body.minX + 6, y: body.minY + 70, width: body.width - 12, height: body.height - 104)
    }

    /// The roof on top of the windows, which show most at the windscreen.
    static func roof(in footprint: HomeRect) -> HomeRect {
        let windows = windows(in: footprint)
        return HomeRect(x: windows.minX + 7, y: windows.minY + 26, width: windows.width - 14, height: windows.height - 42)
    }

    /// The four wheels, standing out from the sides of the body.
    static func wheels(in footprint: HomeRect) -> [HomeRect] {
        let along = 44.0, width = 14.0
        return [footprint.minY + 26, footprint.maxY - along - 26].flatMap { y in
            [footprint.minX, footprint.maxX - width].map { HomeRect(x: $0, y: y, width: width, height: along) }
        }
    }
}

/// The parts of a stack of tyres on the floor plan, the same in every view:
/// round, and as wide as its footprint.
enum TyreStackShape {
    static let tyreCount = 3
    /// How wide the hole in the middle of a tyre is, as a share of the tyre.
    static let holeShare = 0.46

    /// How wide each tyre lying on `footprint` is.
    static func diameter(in footprint: HomeRect) -> Double { min(footprint.width, footprint.height) }
}

/// The parts of a workbench on the floor plan, the same in every view. Its
/// back is on the footprint's top edge on the map, and its wooden top covers
/// the whole footprint.
enum WorkbenchShape {
    /// The six legs, in pairs at both ends and the middle.
    static func legs(in footprint: HomeRect) -> [HomeRect] {
        let side = 8.0, inset = 6.0
        return [footprint.minX + inset, footprint.center.x - side / 2, footprint.maxX - inset - side].flatMap { x in
            [footprint.minY + inset, footprint.maxY - inset - side].map { HomeRect(x: x, y: $0, width: side, height: side) }
        }
    }

    /// The vice on the front edge of the left end: its two jaws, the back one
    /// first, and the slide that joins them.
    static func vice(in footprint: HomeRect) -> (jaws: [HomeRect], slide: HomeRect) {
        let left = footprint.minX + 16, width = 36.0, jaw = 8.0, opening = 8.0
        let front = footprint.maxY - jaw
        return ([front - opening - jaw, front].map { HomeRect(x: left, y: $0, width: width, height: jaw) },
                HomeRect(x: left + width / 2 - 6, y: front - opening, width: 12, height: opening))
    }
}

/// The parts of a tool chest on the floor plan, the same in every view. Its
/// front faces left on the map: the drawers' handles, then the drawers, then
/// the cabinet with a lid on it. All of it lies inside its footprint.
enum ToolChestShape {
    static let drawerCount = 5

    /// The cabinet, to the back edge of `footprint`.
    static func cabinet(in footprint: HomeRect) -> HomeRect {
        HomeRect(x: footprint.minX + 5, y: footprint.minY, width: footprint.width - 5, height: footprint.height)
    }

    /// The lid, set in a little from the cabinet's edges.
    static func lid(in footprint: HomeRect) -> HomeRect {
        let cabinet = cabinet(in: footprint)
        return HomeRect(x: cabinet.minX + 4, y: cabinet.minY + 4, width: cabinet.width - 8, height: cabinet.height - 8)
    }

    /// The front of every drawer, one above another.
    static func drawer(in footprint: HomeRect) -> HomeRect {
        HomeRect(x: footprint.minX + 3, y: footprint.minY + 4, width: 2, height: footprint.height - 8)
    }

    /// The handle on the front of every drawer.
    static func handle(in footprint: HomeRect) -> HomeRect {
        HomeRect(x: footprint.minX, y: footprint.minY + 20, width: 3, height: footprint.height - 40)
    }

    /// The four wheels under the corners of the cabinet.
    static func wheels(in footprint: HomeRect) -> [HomeRect] {
        let cabinet = cabinet(in: footprint)
        let along = 10.0, width = 6.0, inset = 6.0
        return [cabinet.minX + inset, cabinet.maxX - inset - width].flatMap { x in
            [cabinet.minY + inset, cabinet.maxY - inset - along].map { HomeRect(x: x, y: $0, width: width, height: along) }
        }
    }
}

/// The parts of a saw table on the floor plan, the same in every view. Its top
/// covers the whole footprint, and the blade stands in a slot in the middle of
/// it that runs up and down the map.
enum SawTableShape {
    /// How far across the round blade is.
    static let bladeDiameter = 46.0

    /// The blade, seen edge on from above.
    static func blade(in footprint: HomeRect) -> HomeRect { middle(of: footprint, width: 3, height: bladeDiameter) }

    /// The slot in the top that the blade stands in.
    static func slot(in footprint: HomeRect) -> HomeRect { middle(of: footprint, width: 7, height: bladeDiameter + 8) }

    /// The housing under the top that the lower half of the blade is in.
    static func housing(in footprint: HomeRect) -> HomeRect {
        middle(of: footprint, width: footprint.width * 0.5, height: bladeDiameter + 6)
    }

    /// The four legs, one in each corner.
    static func legs(in footprint: HomeRect) -> [HomeRect] {
        let side = 6.0, inset = 4.0
        return [footprint.minX + inset, footprint.maxX - inset - side].flatMap { x in
            [footprint.minY + inset, footprint.maxY - inset - side].map { HomeRect(x: x, y: $0, width: side, height: side) }
        }
    }

    private static func middle(of footprint: HomeRect, width: Double, height: Double) -> HomeRect {
        HomeRect(x: footprint.center.x - width / 2, y: footprint.center.y - height / 2, width: width, height: height)
    }
}

/// The parts of the two bikes on the floor plan, the same in every view. They
/// stand side by side facing left on the map: the larger with the end of its
/// handlebars against the wall on the footprint's top edge, the smaller in
/// front of it and a little further back. All of it lies inside its footprint.
enum BikesShape {
    /// One bike seen from above, where every part is a thin strip.
    struct Bike: Equatable {
        /// How large it is, as a share of the larger bike.
        let scale: Double
        /// The front wheel, then the back one.
        let wheels: [HomeRect]
        /// The upright bars that hold the front wheel and the saddle.
        let fork: HomeRect
        let seatPost: HomeRect
        /// The bar from the fork to the seat post, and the one from there to
        /// the middle of the back wheel.
        let crossbar: HomeRect
        let stay: HomeRect
        let saddle: HomeRect
        /// The bar across the top of the fork.
        let handlebars: HomeRect
    }

    /// How far across the larger bike's wheels are.
    static let wheelDiameter = 52.0
    /// The smaller bike's size, as a share of the larger.
    static let smallerScale = 0.76

    static func larger(in footprint: HomeRect) -> Bike {
        bike(at: HomePoint(x: footprint.minX + 65, y: footprint.minY + 19), scale: 1)
    }

    static func smaller(in footprint: HomeRect) -> Bike {
        bike(at: HomePoint(x: footprint.maxX - 50, y: footprint.minY + 39), scale: smallerScale)
    }

    /// The bike whose wheels stand as far to the left of `middle` as to the
    /// right of it.
    private static func bike(at middle: HomePoint, scale: Double) -> Bike {
        /// The strip `from` to `to` along the bike and `width` across it, as
        /// the larger bike has it.
        func strip(from: Double, to: Double, width: Double) -> HomeRect {
            HomeRect(x: middle.x + from * scale, y: middle.y - width * scale / 2,
                     width: (to - from) * scale, height: width * scale)
        }
        let axle = 37.0, wheel = wheelDiameter / 2, tube = 4.0, seat = 9.0
        return Bike(
            scale: scale,
            wheels: [-axle, axle].map { strip(from: $0 - wheel, to: $0 + wheel, width: 5) },
            // Wider than the wheels, so they show on both sides of them.
            fork: strip(from: -axle - tube / 2, to: -axle + tube / 2, width: 7),
            seatPost: strip(from: seat - tube / 2, to: seat + tube / 2, width: tube),
            crossbar: strip(from: -axle + tube / 2, to: seat - tube / 2, width: tube),
            stay: strip(from: seat + tube / 2, to: axle, width: 7),
            saddle: strip(from: seat - 7, to: seat + 13, width: 9),
            handlebars: strip(from: -axle - tube / 2, to: -axle + tube / 2, width: 27)
        )
    }
}

/// The parts of a parked lawnmower on the floor plan, the same in every view.
/// Its front points to the top of the map: a body on four wheels with the
/// engine on it, and a handle reaching back from it. All of it lies inside its
/// footprint.
enum MowerShape {
    /// How many short pieces each side of the handle climbs in.
    static let handleSteps = 9

    /// The body, set in a little at the sides, where the wheels stand out.
    static func body(in footprint: HomeRect) -> HomeRect {
        HomeRect(x: footprint.minX + 5, y: footprint.minY, width: footprint.width - 10, height: 54)
    }

    /// The round engine in the middle of the body.
    static func engine(in footprint: HomeRect) -> HomeRect {
        let body = body(in: footprint), side = 28.0
        return HomeRect(x: body.center.x - side / 2, y: body.center.y - side / 2, width: side, height: side)
    }

    /// The four wheels, standing out from the sides of the body.
    static func wheels(in footprint: HomeRect) -> [HomeRect] {
        let body = body(in: footprint)
        let along = 18.0, width = 9.0
        return [body.minY + 3, body.maxY - along - 3].flatMap { y in
            [footprint.minX, footprint.maxX - width].map { HomeRect(x: $0, y: y, width: width, height: along) }
        }
    }

    /// The two sides of the handle, from the back of the body to the back edge
    /// of `footprint`, each as the pieces it climbs in, the lowest first.
    static func handleSides(in footprint: HomeRect) -> [[HomeRect]] {
        let body = body(in: footprint)
        let width = 4.0, start = body.maxY - 4
        let each = (footprint.maxY - start) / Double(handleSteps)
        return [body.minX + 6, body.maxX - 6 - width].map { x in
            (0..<handleSteps).map { HomeRect(x: x, y: start + Double($0) * each, width: width, height: each) }
        }
    }

    /// The grip that joins the tops of the two sides.
    static func grip(in footprint: HomeRect) -> HomeRect {
        let body = body(in: footprint), depth = 5.0
        return HomeRect(x: body.minX + 6, y: footprint.maxY - depth, width: body.width - 12, height: depth)
    }
}

/// The parts of a stack of paint tins on the floor plan, the same in every
/// view: round tins with a lid as wide as they are, two on the floor from one
/// corner of the footprint to the other and one standing across both.
enum PaintTinsShape {
    /// How wide each tin is.
    static let diameter = 27.0

    /// Where each tin stands, the two on the floor first and then the top one.
    static func tins(in footprint: HomeRect) -> [HomeRect] {
        // Clear of the wall on the footprint's right edge.
        let wallGap = 6.0
        let right = footprint.maxX - wallGap - diameter, front = footprint.maxY - diameter
        return [(right, footprint.minY), (footprint.minX, front),
                ((right + footprint.minX) / 2, (footprint.minY + front) / 2)].map { x, y in
            HomeRect(x: x, y: y, width: diameter, height: diameter)
        }
    }
}

/// A mess the robot has caught, on its short trip into the robot's mouth.
/// It is no longer mess: nothing counts it, hints it or routes to it.
struct PickUp: Equatable {
    let mess: Mess
    /// How long ago it was caught.
    var age: TimeInterval
}

/// Where a pick-up in flight is right now and how big, as every view draws it.
/// A cleaned spill shrinks where it lies rather than travelling.
struct PickUpFlight: Equatable {
    let mess: Mess
    let position: HomePoint
    /// Its size as a share of the mess it was: 1 when caught, 0 on arrival.
    let scale: Double
}

/// One square of the floor grid, by column and row.
struct FloorCell: Hashable {
    let column: Int
    let row: Int
}

/// An unbroken stretch of cleaned floor along one row of the floor grid, so
/// it can be drawn as one rectangle.
struct CleanedRun: Equatable {
    let row: Int
    let columns: ClosedRange<Int>

    /// The floor it covers.
    var frame: HomeRect {
        let size = HomeWorld.cellSize
        return HomeRect(x: Double(columns.lowerBound) * size, y: Double(row) * size,
                        width: Double(columns.count) * size, height: size)
    }
}

/// The fixed layout of the home: rooms, walls, furniture, the dock, where
/// mess starts and which rooms are open. Nothing here changes while the robot
/// cleans.
struct FloorPlan: Equatable {
    let size: HomePoint
    let rooms: [HomeRoom]
    let walls: [HomeWall]
    /// Every doorway leading into a room, open or shut.
    let doorways: [HomeDoorway]
    /// The rooms the robot may enter. Every other room is shut off by a
    /// closed door in each of its doorways and has no mess.
    let openRooms: Set<RoomKind>
    let furniture: [Furniture]
    /// Where the robot sits when it is on its dock.
    let dockPosition: HomePoint
    /// The way the robot faces when it sits on its dock.
    let dockHeading: Double
    /// Where the parcel waits once the last mess is caught: on the floor
    /// beside the dock, against the same wall, clear of the robot's way onto
    /// the dock.
    let parcelPosition: HomePoint
    /// Where each crumb of mess starts: as written here, or in fresh spots from
    /// `scatteringCrumbs(using:)`, as every clean the player starts has them.
    let messPositions: [HomePoint]
    /// The sticky spills on the floor when a clean starts.
    var spills: [Spill] = []

    /// How wide the waiting parcel is, each way across the floor.
    static let parcelSide = 30.0

    /// How far in front of the dock the robot turns round to back onto it.
    static let dockApproachDistance = 60.0

    /// Where a trip home stops to turn round: straight out in front of the
    /// dock, so the robot can reverse in a straight line onto it.
    var dockApproach: HomePoint {
        dockPosition + HomePoint(angle: dockHeading) * Self.dockApproachDistance
    }

    /// The floor the waiting parcel stands on.
    var parcelFootprint: HomeRect {
        HomeRect(x: parcelPosition.x - Self.parcelSide / 2, y: parcelPosition.y - Self.parcelSide / 2,
                 width: Self.parcelSide, height: Self.parcelSide)
    }

    /// The home in docs/mockups/map-view.html, moved so its top-left corner is
    /// the origin: the living room on the left with the dock on its left wall,
    /// the kitchen top right, the bedroom bottom right. Two doorways lead from
    /// the living room, one into each of the other rooms.
    static let standard: FloorPlan = {
        let width = 564.0
        let height = 346.0
        let split = 300.0       // the wall between the living room and the rest
        let kitchenFloor = 158.0 // the wall between the kitchen and the bedroom

        func wall(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) -> HomeWall {
            HomeWall(start: HomePoint(x: x1, y: y1), end: HomePoint(x: x2, y: y2))
        }

        return FloorPlan(
            size: HomePoint(x: width, y: height),
            rooms: [
                HomeRoom(kind: .livingRoom, frame: HomeRect(x: 0, y: 0, width: split, height: height)),
                HomeRoom(kind: .kitchen, frame: HomeRect(x: split, y: 0, width: width - split, height: kitchenFloor)),
                HomeRoom(kind: .bedroom, frame: HomeRect(x: split, y: kitchenFloor, width: width - split, height: height - kitchenFloor)),
            ],
            walls: [
                // The outside of the home.
                wall(0, 0, width, 0),
                wall(width, 0, width, height),
                wall(width, height, 0, height),
                wall(0, height, 0, 0),
                // Living room to the rest, with a doorway to the kitchen
                // (y 58–108) and one to the bedroom (y 228–278).
                wall(split, 0, split, 58),
                wall(split, 108, split, 228),
                wall(split, 278, split, height),
                // Kitchen to bedroom, with no doorway.
                wall(split, kitchenFloor, width, kitchenFloor),
            ],
            doorways: [
                HomeDoorway(room: .kitchen, span: wall(split, 58, split, 108)),
                HomeDoorway(room: .bedroom, span: wall(split, 228, split, 278)),
            ],
            openRooms: Set(Place.home.rooms),
            furniture: [
                Furniture(kind: .sofa, footprint: HomeRect(x: 36, y: 14, width: 170, height: 56)),
                Furniture(kind: .coffeeTable, footprint: HomeRect(x: 66, y: 108, width: 110, height: 60)),
                Furniture(kind: .plant, footprint: HomeRect(x: 240, y: 22, width: 36, height: 36)),
                Furniture(kind: .kitchenCounter, footprint: HomeRect(x: 326, y: 8, width: 228, height: 40)),
                // The gaps above and below the table are narrower than the robot,
                // so it cannot get into the dead end behind it.
                Furniture(kind: .kitchenTable, footprint: HomeRect(x: 476, y: 78, width: 52, height: 52)),
                Furniture(kind: .bed, footprint: HomeRect(x: 436, y: 198, width: 118, height: 130)),
            ],
            dockPosition: HomePoint(x: 24, y: 301),
            dockHeading: 0,
            // 45 cm along the left wall from the dock, toward the room.
            parcelPosition: HomePoint(x: 20, y: 256),
            messPositions: [
                // Living room, by the coffee table and the bedroom doorway.
                HomePoint(x: 196, y: 90), HomePoint(x: 208, y: 100), HomePoint(x: 188, y: 102),
                HomePoint(x: 236, y: 174), HomePoint(x: 246, y: 184),
                // Kitchen floor.
                HomePoint(x: 412, y: 94), HomePoint(x: 426, y: 102), HomePoint(x: 416, y: 110), HomePoint(x: 434, y: 90),
                // Bedroom.
                HomePoint(x: 366, y: 278), HomePoint(x: 378, y: 288), HomePoint(x: 358, y: 292),
                HomePoint(x: 526, y: 174), HomePoint(x: 516, y: 182),
            ]
        )
    }()

    /// The warehouse: the loading bay down the left side with the dock on its
    /// left wall, the aisles top right and the racking bottom right. One
    /// doorway leads from the loading bay into each of the other zones, and
    /// the aisles and the racking have no way between them. Three shelf units
    /// stand in the aisles, open at the bottom, the top and the bottom again,
    /// so the lanes between them zigzag. Two more line the racking's top and
    /// right walls, round a parked forklift in the middle of its floor.
    static let warehouse: FloorPlan = {
        let width = 880.0
        let height = 520.0
        let split = 300.0       // the wall between the loading bay and the rest
        let aislesFloor = 270.0 // the wall between the aisles and the racking

        func wall(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) -> HomeWall {
            HomeWall(start: HomePoint(x: x1, y: y1), end: HomePoint(x: x2, y: y2))
        }

        return FloorPlan(
            size: HomePoint(x: width, y: height),
            rooms: [
                HomeRoom(kind: .loadingBay, frame: HomeRect(x: 0, y: 0, width: split, height: height)),
                HomeRoom(kind: .aisles, frame: HomeRect(x: split, y: 0, width: width - split, height: aislesFloor)),
                HomeRoom(kind: .racking, frame: HomeRect(x: split, y: aislesFloor, width: width - split,
                                                         height: height - aislesFloor)),
            ],
            walls: [
                // The outside of the warehouse.
                wall(0, 0, width, 0),
                wall(width, 0, width, height),
                wall(width, height, 0, height),
                wall(0, height, 0, 0),
                // Loading bay to the rest, with a doorway to the aisles
                // (y 100–170) and one to the racking (y 360–430).
                wall(split, 0, split, 100),
                wall(split, 170, split, 360),
                wall(split, 430, split, height),
                // Aisles to racking, with no doorway.
                wall(split, aislesFloor, width, aislesFloor),
            ],
            doorways: [
                HomeDoorway(room: .aisles, span: wall(split, 100, split, 170)),
                HomeDoorway(room: .racking, span: wall(split, 360, split, 430)),
            ],
            openRooms: Set(Place.warehouse.rooms),
            furniture: [
                Furniture(kind: .palletOfBoxes, footprint: HomeRect(x: 30, y: 30, width: 110, height: 80)),
                Furniture(kind: .palletOfBoxes, footprint: HomeRect(x: 190, y: 20, width: 90, height: 60)),
                Furniture(kind: .crateStack, footprint: HomeRect(x: 40, y: 190, width: 64, height: 64)),
                Furniture(kind: .crateStack, footprint: HomeRect(x: 196, y: 230, width: 64, height: 64)),
                Furniture(kind: .barrel, footprint: HomeRect(x: 236, y: 400, width: 40, height: 40)),
                Furniture(kind: .barrel, footprint: HomeRect(x: 190, y: 410, width: 40, height: 40)),
                // The aisles.
                Furniture(kind: .shelfUnit, footprint: HomeRect(x: 410, y: 0, width: 44, height: 190)),
                Furniture(kind: .shelfUnit, footprint: HomeRect(x: 560, y: 80, width: 44, height: 190)),
                Furniture(kind: .shelfUnit, footprint: HomeRect(x: 710, y: 0, width: 44, height: 190)),
                // The racking.
                Furniture(kind: .shelfUnit, footprint: HomeRect(x: 350, y: 270, width: 280, height: 44)),
                Furniture(kind: .shelfUnit, footprint: HomeRect(x: 836, y: 310, width: 44, height: 190)),
                Furniture(kind: .forklift, footprint: HomeRect(x: 556, y: 372, width: 104, height: 56)),
                Furniture(kind: .palletOfBoxes, footprint: HomeRect(x: 380, y: 448, width: 90, height: 60)),
                Furniture(kind: .barrel, footprint: HomeRect(x: 750, y: 456, width: 40, height: 40)),
                Furniture(kind: .barrel, footprint: HomeRect(x: 704, y: 464, width: 40, height: 40)),
            ],
            dockPosition: HomePoint(x: 24, y: 470),
            dockHeading: 0,
            parcelPosition: HomePoint(x: 20, y: 425),
            messPositions: [
                // Between the pallets.
                HomePoint(x: 160, y: 60), HomePoint(x: 165, y: 75),
                // Beside the crates.
                HomePoint(x: 24, y: 222), HomePoint(x: 150, y: 170), HomePoint(x: 140, y: 182),
                HomePoint(x: 270, y: 190),
                // By the barrels.
                HomePoint(x: 176, y: 372), HomePoint(x: 186, y: 384), HomePoint(x: 268, y: 480),
                // The aisles: by the doorway, at the top of the first lane,
                HomePoint(x: 340, y: 128), HomePoint(x: 352, y: 138), HomePoint(x: 338, y: 144),
                HomePoint(x: 350, y: 36), HomePoint(x: 362, y: 44), HomePoint(x: 372, y: 34),
                // part-way along the second and the third,
                HomePoint(x: 500, y: 100), HomePoint(x: 512, y: 108), HomePoint(x: 498, y: 114),
                HomePoint(x: 516, y: 95),
                HomePoint(x: 650, y: 150), HomePoint(x: 662, y: 158), HomePoint(x: 646, y: 162),
                // and up the far right one.
                HomePoint(x: 820, y: 60), HomePoint(x: 832, y: 70),
                // The racking: by the doorway, in front of the top rack,
                HomePoint(x: 340, y: 388), HomePoint(x: 352, y: 398), HomePoint(x: 338, y: 402),
                HomePoint(x: 440, y: 340), HomePoint(x: 452, y: 348), HomePoint(x: 438, y: 354),
                // beside the forklift, between it and the pallet,
                HomePoint(x: 600, y: 466), HomePoint(x: 612, y: 474), HomePoint(x: 598, y: 480),
                HomePoint(x: 510, y: 440), HomePoint(x: 520, y: 450),
                // and by the right rack.
                HomePoint(x: 806, y: 380), HomePoint(x: 814, y: 392), HomePoint(x: 802, y: 396),
            ],
            spills: [
                // Between the crates and the dock, with room to pass either side.
                Spill(centre: HomePoint(x: 110, y: 320), radius: 34),
                // Between the forklift and the right rack, with room to pass
                // above it and to its right.
                Spill(centre: HomePoint(x: 740, y: 396), radius: 28),
            ]
        )
    }()

    /// The garage, laid out like the warehouse: the car bay down the left side
    /// with the dock on its left wall, the workshop top right and the storage
    /// bottom right, one doorway leading from the car bay into each. A parked
    /// car stands in the middle of the car bay with a lane all the way round
    /// it, two stacks of tyres in the corners ahead of it and an oil spill
    /// behind it. The workshop has a workbench with a stool along its top wall,
    /// a tool chest on its right one and a saw table to drive around in the
    /// middle of its floor. The storage has two bikes along its top wall, a
    /// shelf unit along its bottom one, paint tins on its right one, a parked
    /// mower to drive around and a spill of paint.
    static let garage: FloorPlan = {
        let width = 880.0
        let height = 520.0
        let split = 300.0         // the wall between the car bay and the rest
        let workshopFloor = 270.0 // the wall between the workshop and the storage

        func wall(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) -> HomeWall {
            HomeWall(start: HomePoint(x: x1, y: y1), end: HomePoint(x: x2, y: y2))
        }

        return FloorPlan(
            size: HomePoint(x: width, y: height),
            rooms: [
                HomeRoom(kind: .carBay, frame: HomeRect(x: 0, y: 0, width: split, height: height)),
                HomeRoom(kind: .workshop, frame: HomeRect(x: split, y: 0, width: width - split, height: workshopFloor)),
                HomeRoom(kind: .storage, frame: HomeRect(x: split, y: workshopFloor, width: width - split,
                                                         height: height - workshopFloor)),
            ],
            walls: [
                // The outside of the garage.
                wall(0, 0, width, 0),
                wall(width, 0, width, height),
                wall(width, height, 0, height),
                wall(0, height, 0, 0),
                // Car bay to the rest, with a doorway to the workshop
                // (y 100–170) and one to the storage (y 360–430).
                wall(split, 0, split, 100),
                wall(split, 170, split, 360),
                wall(split, 430, split, height),
                // Workshop to storage, with no doorway.
                wall(split, workshopFloor, width, workshopFloor),
            ],
            doorways: [
                HomeDoorway(room: .workshop, span: wall(split, 100, split, 170)),
                HomeDoorway(room: .storage, span: wall(split, 360, split, 430)),
            ],
            openRooms: Set(Place.garage.rooms),
            furniture: [
                Furniture(kind: .car, footprint: HomeRect(x: 95, y: 130, width: 110, height: 220)),
                Furniture(kind: .tyreStack, footprint: HomeRect(x: 30, y: 30, width: 56, height: 56)),
                Furniture(kind: .tyreStack, footprint: HomeRect(x: 220, y: 24, width: 56, height: 56)),
                // The workshop.
                Furniture(kind: .workbench, footprint: HomeRect(x: 420, y: 0, width: 300, height: 50)),
                Furniture(kind: .stool, footprint: HomeRect(x: 520, y: 50, width: 36, height: 36)),
                Furniture(kind: .toolChest, footprint: HomeRect(x: 826, y: 90, width: 54, height: 90)),
                Furniture(kind: .sawTable, footprint: HomeRect(x: 560, y: 150, width: 120, height: 70)),
                // The storage.
                Furniture(kind: .shelfUnit, footprint: HomeRect(x: 420, y: 476, width: 280, height: 44)),
                Furniture(kind: .bikes, footprint: HomeRect(x: 380, y: 270, width: 130, height: 50)),
                Furniture(kind: .mower, footprint: HomeRect(x: 600, y: 340, width: 70, height: 90)),
                Furniture(kind: .paintTins, footprint: HomeRect(x: 830, y: 290, width: 50, height: 50)),
            ],
            dockPosition: HomePoint(x: 24, y: 470),
            dockHeading: 0,
            parcelPosition: HomePoint(x: 20, y: 425),
            messPositions: [
                // Between the tyres, in front of the car.
                HomePoint(x: 110, y: 50), HomePoint(x: 122, y: 60), HomePoint(x: 108, y: 66),
                // In the lanes on its left and its right.
                HomePoint(x: 40, y: 220), HomePoint(x: 50, y: 232),
                HomePoint(x: 250, y: 240), HomePoint(x: 262, y: 250), HomePoint(x: 248, y: 256),
                // Behind it, across from the dock.
                HomePoint(x: 240, y: 470), HomePoint(x: 252, y: 480),
                // The workshop: by the doorway, in front of the workbench,
                HomePoint(x: 340, y: 130), HomePoint(x: 352, y: 142),
                HomePoint(x: 450, y: 80), HomePoint(x: 462, y: 92), HomePoint(x: 448, y: 98),
                // to the left of the saw table and below it,
                HomePoint(x: 520, y: 190), HomePoint(x: 530, y: 202),
                HomePoint(x: 600, y: 244), HomePoint(x: 614, y: 250),
                // toward the tool chest and in the far corner.
                HomePoint(x: 760, y: 120), HomePoint(x: 772, y: 132), HomePoint(x: 758, y: 140),
                HomePoint(x: 840, y: 230), HomePoint(x: 850, y: 242),
                // The storage: by the doorway, under the bikes,
                HomePoint(x: 340, y: 395), HomePoint(x: 352, y: 407),
                HomePoint(x: 400, y: 345), HomePoint(x: 412, y: 357), HomePoint(x: 398, y: 363),
                // in front of the shelf unit,
                HomePoint(x: 470, y: 440), HomePoint(x: 482, y: 448),
                // to the left of the mower and above it,
                HomePoint(x: 550, y: 380), HomePoint(x: 560, y: 392),
                HomePoint(x: 640, y: 300), HomePoint(x: 652, y: 310),
                // and by the paint tins.
                HomePoint(x: 800, y: 360), HomePoint(x: 812, y: 372), HomePoint(x: 798, y: 378),
            ],
            spills: [
                // The oil behind the car, with room to pass on either side
                // and below.
                Spill(centre: HomePoint(x: 150, y: 420), radius: 30),
                // The paint in the storage, with room to pass on every side.
                Spill(centre: HomePoint(x: 770, y: 430), radius: 28),
            ]
        )
    }()

    /// The place this plan is of, told by its rooms.
    var place: Place { rooms.first?.kind.place ?? .home }

    /// The doorways of closed rooms, each shut by a door.
    var closedDoorways: [HomeDoorway] {
        doorways.filter { !openRooms.contains($0.room) }
    }

    /// The rooms the robot may not enter.
    var closedRooms: [HomeRoom] {
        rooms.filter { !openRooms.contains($0.kind) }
    }

    /// The first room whose floor `point` lies on, edges included.
    func room(containing point: HomePoint) -> HomeRoom? {
        rooms.first { $0.frame.contains(point) }
    }

    /// This plan with only those of `rooms` open that are open here already.
    /// Doorways into the other rooms get closed doors and their mess, spills
    /// included, is left out. Mess that lies in no room is kept.
    func opening(only rooms: Set<RoomKind>) -> FloorPlan {
        let open = openRooms.intersection(rooms)
        func isOpen(_ spot: HomePoint) -> Bool {
            room(containing: spot).map { open.contains($0.kind) } ?? true
        }
        return FloorPlan(
            size: size,
            rooms: self.rooms,
            walls: walls,
            doorways: doorways,
            openRooms: open,
            furniture: furniture,
            dockPosition: dockPosition,
            dockHeading: dockHeading,
            parcelPosition: parcelPosition,
            messPositions: messPositions.filter(isOpen),
            spills: spills.filter { isOpen($0.centre) }
        )
    }

    /// How many times a group of crumbs is started somewhere new before its
    /// crumbs are left where they are written.
    private static let crumbGroupTries = 20

    /// How many spots are tried for each crumb of a group.
    private static let crumbSpotTries = 100

    /// How far apart two crumbs of one scattered group lie at most.
    static let crumbGroupSpread = 16.0

    /// How far apart two scattered crumbs lie at least, so each is seen as
    /// one of its own.
    static let crumbSpacing = 6.0

    /// How far from the dock scattered crumbs stay, out of the mouth's reach
    /// as the robot drives off.
    static let crumbDockClearance = 80.0

    /// This plan with its crumbs in fresh spots picked by `generator`: as many
    /// in each room as before, in groups of two to four, all of them where the
    /// robot can get at them. A crumb no spot is found for stays where it is,
    /// as does one that lies in no room. Everything else is unchanged.
    func scatteringCrumbs(using generator: inout some RandomNumberGenerator) -> FloorPlan {
        // A clean of this plan that never starts, to ask where the robot fits.
        let world = HomeWorld(plan: self)
        var spots = messPositions
        var placed: [HomePoint] = []
        for room in rooms {
            var waiting = messPositions.indices.filter { self.room(containing: messPositions[$0]) == room }
            while !waiting.isEmpty {
                let count = Self.crumbGroupSize(from: waiting.count, using: &generator)
                for _ in 0..<Self.crumbGroupTries {
                    guard let group = freshCrumbGroup(of: count, in: room, clearOf: placed, world: world,
                                                      using: &generator) else { continue }
                    for (index, spot) in zip(waiting, group) { spots[index] = spot }
                    placed += group
                    break
                }
                waiting.removeFirst(count)
            }
        }
        return FloorPlan(
            size: size,
            rooms: rooms,
            walls: walls,
            doorways: doorways,
            openRooms: openRooms,
            furniture: furniture,
            dockPosition: dockPosition,
            dockHeading: dockHeading,
            parcelPosition: parcelPosition,
            messPositions: spots,
            spills: spills
        )
    }

    /// How many of the `count` crumbs still to scatter fall together next: two
    /// to four, never leaving one on its own unless there is only one.
    private static func crumbGroupSize(from count: Int, using generator: inout some RandomNumberGenerator) -> Int {
        (2...4).filter { $0 == count || $0 <= count - 2 }.randomElement(using: &generator) ?? count
    }

    /// Spots on the floor of `room` for `count` crumbs lying together, clear of
    /// those `placed` already, or nil when one of them finds no room.
    private func freshCrumbGroup(of count: Int, in room: HomeRoom, clearOf placed: [HomePoint], world: HomeWorld,
                                 using generator: inout some RandomNumberGenerator) -> [HomePoint]? {
        let spread = Self.crumbGroupSpread
        var group: [HomePoint] = []
        // Anywhere in the room for the first crumb, then around it.
        var area = room.frame
        for _ in 0..<count {
            var found: HomePoint?
            for _ in 0..<Self.crumbSpotTries where found == nil {
                let spot = HomePoint(x: .random(in: area.minX...area.maxX, using: &generator),
                                     y: .random(in: area.minY...area.maxY, using: &generator))
                if room.frame.contains(spot),
                   group.allSatisfy({ $0.distance(to: spot) <= spread }),
                   (placed + group).allSatisfy({ $0.distance(to: spot) >= Self.crumbSpacing }),
                   isSafeForCrumb(spot, in: world) {
                    found = spot
                }
            }
            guard let found else { return nil }
            if group.isEmpty {
                area = HomeRect(x: found.x - spread, y: found.y - spread, width: 2 * spread, height: 2 * spread)
            }
            group.append(found)
        }
        return group
    }

    /// Whether a scattered crumb may lie at `spot`: the robot of `world` can
    /// stand there and get there from its dock, and it is clear of the
    /// doorways, the parcel's place, the dock and every spill.
    private func isSafeForCrumb(_ spot: HomePoint, in world: HomeWorld) -> Bool {
        let clearance = HomeWorld.robotRadius
        return spot.distance(to: dockPosition) >= Self.crumbDockClearance
            && parcelFootprint.closestPoint(to: spot).distance(to: spot) >= clearance
            && doorways.allSatisfy { $0.span.closestPoint(to: spot).distance(to: spot) >= clearance }
            && spills.allSatisfy { $0.centre.distance(to: spot) > $0.radius }
            // Last, as finding a route takes far longer than the rest.
            && world.canReach(spot)
    }
}

/// When the moments after the robot docks happen, in seconds from the docking.
/// The clean's screen holds while the connection chime plays, the dock sucks
/// the robot's dust bin empty and a tick draws itself, one after another.
enum DockingHold {
    /// When the connection chime plays, clear of the docking thump.
    static let chimeStart: TimeInterval = 0.35
    /// When the dock starts to empty the bin, once the chime has died away.
    static let emptyingStart: TimeInterval = 0.9
    /// When the bin is empty.
    static let emptyingEnd: TimeInterval = 1.6
    /// When the tick starts to draw: as soon as the bin is empty.
    static let tickStart = emptyingEnd
    /// When the tick is fully drawn.
    static let tickEnd: TimeInterval = 2
    /// When Home again appears.
    static let homeAgainStart: TimeInterval = 2.5

    /// How much of what the bin held is still in it `elapsed` seconds after
    /// docking: 1 until the emptying starts, falling smoothly to 0 at its end.
    static func emptyingLevel(at elapsed: TimeInterval) -> Double {
        let progress = progress(at: elapsed, from: emptyingStart, to: emptyingEnd)
        return 1 - progress * progress * (3 - 2 * progress)
    }

    /// Whether the tick's badge shows `elapsed` seconds after docking.
    static func isTickShowing(at elapsed: TimeInterval) -> Bool {
        elapsed >= tickStart
    }

    /// How much of the tick is drawn `elapsed` seconds after docking, from 0
    /// to 1. With Reduce Motion on it is whole from the start.
    static func tickProgress(at elapsed: TimeInterval, reduceMotion: Bool = false) -> Double {
        if reduceMotion { return isTickShowing(at: elapsed) ? 1 : 0 }
        return progress(at: elapsed, from: tickStart, to: tickEnd)
    }

    /// How far `elapsed` is from `start` to `end`: 0 before, 1 after.
    private static func progress(at elapsed: TimeInterval, from start: TimeInterval, to end: TimeInterval) -> Double {
        if elapsed <= start { return 0 }
        if elapsed >= end { return 1 }
        return (elapsed - start) / (end - start)
    }
}

/// The home the robot cleans, independent of how it is drawn: the Camera view
/// and the Map view both read the same robot, mess and cleaned floor from here.
///
/// The robot always drives at one gentle speed. The player chooses only its
/// direction — by thumb-stick, by tapping a spot, or by sending it home — and
/// when it bumps a wall or furniture it turns away and carries on rather than
/// stopping. While the player holds the Camera view's stick it runs along
/// what it touched instead, so the player keeps their line. It comes to rest
/// only on its dock, or while a paused clean leaves it unticked. A closed door is just another wall to it, and it never
/// enters a closed room.
///
/// The robot catches mess under it and, with nothing solid in between, mess
/// just ahead of it, which then slides into its front and shrinks away.
/// Cleaning the last mess ends the clean: the robot sets off home by itself,
/// and from then on a parcel waits beside the dock, as solid as furniture.
/// Every trip home ends the same way: the robot drives to a spot in front of
/// the dock, turns on the spot to face the room and reverses onto the dock.
/// The player can still take the stick and drive on, and once the stick has
/// been left alone for a few seconds it sets off home again. While mess
/// remains but none has been picked up for a while, the leftovers are hinted.
///
/// A sticky spill is mess too, but out of the mouth's reach: the robot has to
/// drive over its middle, and then it shrinks away. Driving through any part
/// of it makes the wheels sticky, and for a short way after leaving it the
/// robot lays wheel prints, which are more mess to catch. A spill gives only
/// so many prints, and none are laid once no mess is left, so a finished
/// clean stays finished.
///
/// A robot with a mop handles a spill better: it wipes it up from the moment
/// it drives into any part of it, and its wheels never go sticky. It also
/// leaves the floor wet behind it, in patches that dry within a few seconds.
/// They are only to look at and change nothing else.
///
/// The player can also leave the driving to auto clean, which only chooses
/// where to go: to the mess with the shortest route, then the next, and home
/// once none is left. Taking the stick, tapping a spot or pressing the home
/// button ends it.
///
/// Sent home with mess left, the robot parks on its dock and waits there with
/// everything as it was. Taking the stick, tapping a spot or turning auto
/// clean on drives it off again to finish the clean.
///
/// What the robot catches collects in its dust bin, which starts each clean
/// empty, only ever fills while the robot cleans, and is full once the last
/// mess is in. Docked with no mess left, the bin is sucked empty as
/// `DockingHold` says.
@Observable
final class HomeWorld {
    /// How the robot is choosing where to go.
    enum Driving: Equatable {
        /// Straight ahead along its heading, as the stick last pointed.
        case free
        /// Along a route to a spot the player tapped or a mess auto clean
        /// picked.
        case route([HomePoint])
        /// Along a route to the spot in front of its dock.
        case home([HomePoint])
        /// Turning on the spot in front of its dock, to face the way it sits
        /// on it.
        case turningToDock
        /// Reversing in a straight line onto its dock, where it stops.
        case backingIn
        /// Sitting on its dock.
        case docked
    }

    /// The robot's one driving speed, in home points per second.
    static let driveSpeed = 60.0

    /// The robot's radius. It cleans everything under it.
    static let robotRadius = 16.0

    /// How far ahead of its centre the robot's mouth reaches for mess.
    static let catchReach = 60.0

    /// How far either side of its heading the robot's mouth reaches.
    static let catchHalfAngle = 30 * Double.pi / 180

    /// How long a caught mess takes to slide into the robot.
    static let pickUpDuration: TimeInterval = 0.3

    /// How long a spill the robot has cleaned or wiped takes to shrink away.
    static let spillShrinkDuration: TimeInterval = 0.4

    /// How near a spill's middle the centre of a robot with no mop must come to
    /// clean it, as a share of the spill's radius. A mop wipes it up from
    /// anywhere inside it.
    static let spillCleanShare = 0.5

    /// How far apart sticky wheels lay prints, the first that far from where
    /// the robot left the spill.
    static let printSpacing = 22.0

    /// How far from the spill the wheels stay sticky, along the way driven.
    static let stickyDistance = 150.0

    /// The most prints one spill gives in a clean, however often it is
    /// crossed.
    static let maxPrintsPerSpill = 12

    /// How far apart a mopping robot lays wet patches, along the way driven.
    static let wetPatchSpacing = 12.0

    /// How long each wet patch is along the way driven: a little more than
    /// `wetPatchSpacing`, so patches overlap into one stripe.
    static let wetPatchLength = 14.0

    /// How wide each wet patch is: about as wide as the robot, but narrow
    /// enough that a patch never reaches past the round floor the robot
    /// itself covered, and so never through a wall.
    static let wetPatchWidth = 28.0

    /// The driving time a wet patch takes to dry away.
    static let wetPatchLifetime: TimeInterval = 6

    /// How long the dust bin's fill takes to rise once mess has arrived in it.
    static let binRiseDuration: TimeInterval = 0.3

    /// The side of one square of the floor grid used for cleaning and routes.
    static let cellSize = 8.0

    /// How long the stick must be left alone, with no mess left, before the
    /// robot sets off home again by itself.
    static let restBeforeHome: TimeInterval = 3

    /// How long the robot can go without picking up mess, while some remains,
    /// before the leftovers are hinted.
    static let hintDelay: TimeInterval = 20

    /// The extra gap a route keeps from walls and furniture. Without it a
    /// straight run between two open squares could graze a corner between
    /// them; a diagonal step dips at most this much closer.
    private static let routeClearance = 1.0

    /// How far apart the dots of the trail home are along the way, in home
    /// points, and how far ahead of the robot the first one lies.
    static let trailSpacing = 24.0

    /// How far the robot moves from where the trail home was last worked out
    /// before it is worked out again.
    static let trailRefreshDistance = 16.0

    /// A stick pushed less than this far is treated as let go.
    static let stickDeadZone = 0.1

    /// How fast the robot turns with the stick held all the way to one side,
    /// in radians per second: about 110° a second.
    static let turnRate = 110 * Double.pi / 180

    /// How fast the robot turns on the spot in front of its dock, in radians
    /// per second: 180° a second.
    static let dockTurnRate = Double.pi

    /// The longest step `tick(dt:)` moves in one go, so a slow frame cannot
    /// carry the robot through a wall.
    private static let maxStep = 2.0

    /// The longest `tick(dt:)` that is still a slow frame. The clock that
    /// measures frames keeps counting while the phone is locked or another app
    /// is open, so anything longer is time the app was away, and the clean
    /// waits where it was left instead of making that time up in one go.
    static let longestTick: TimeInterval = 5

    /// How far past a straight bounce the robot turns, so it does not shuttle
    /// back and forth on one line between two facing walls.
    private static let bumpTurnBias = Double.pi / 7

    /// How close to a surface the robot running along it must stay to count
    /// as still touching it.
    private static let contactReach = maxStep

    /// Above this, a surface hit faces the same way as the one the robot was
    /// running along: the cosine of the angle between their normals.
    private static let sameSurfaceLimit = 0.7

    let plan: FloorPlan
    /// Whether the robot carries a mop, which leaves `wetPatches` behind it and
    /// wipes up a spill without its wheels going sticky.
    let mops: Bool
    let columns: Int
    let rows: Int

    /// The plan's walls together with a door across each closed doorway:
    /// everything line-shaped the robot bumps into.
    private let barriers: [HomeWall]
    /// The floors of closed rooms, which count as blocked.
    private let closedFloors: [HomeRect]
    /// The floor under each piece of furniture.
    private let furnitureFloors: [HomeRect]
    /// The same with the floor under the parcel, for once it waits.
    private let furnitureAndParcelFloors: [HomeRect]

    private(set) var robotPosition: HomePoint
    /// The way the robot faces, in radians from the +x axis (y points down).
    private(set) var heading: Double
    private(set) var driving: Driving = .docked
    private(set) var messes: [Mess]
    private(set) var cleanedCells: Set<FloorCell> = []
    /// The same floor as `cleanedCells`, in as few stretches as it takes: from
    /// the top row down and left to right along each, no two in a row touching.
    private(set) var cleanedRuns: [CleanedRun] = []
    /// How many messes have been caught since the clean began.
    private(set) var caughtCount = 0
    /// Mess caught in the last `pickUpDuration`, still sliding into the robot.
    private(set) var pickUps: [PickUp] = []
    /// How long ago each spill that is shrinking away began to, by its mess id.
    /// It is mess until it is gone.
    private var spillAges: [Int: TimeInterval] = [:]
    /// The spill the robot's centre is inside, by its mess id, or nil while it
    /// is in none.
    private var spillUnderRobot: Int?
    /// The spill that last made the wheels sticky, how far the robot has
    /// driven since it left it and how far on the next print is due, or nil
    /// while the wheels are clean.
    private var stickyWheels: (spillID: Int, travelled: Double, nextPrint: Double)?
    /// How many prints each spill has given, by its mess id.
    private var printCounts: [Int: Int] = [:]
    /// Prints still under the robot that laid them. They cannot be caught
    /// until it has driven clear of them.
    private var printsUnderRobot: Set<Int> = []
    /// How full the dust bin is, from 0 to 1: the share of the mess caught and
    /// left that has arrived in the robot. Mess still sliding toward it is not
    /// in the bin yet. New wheel prints lower that share but never the level,
    /// which holds until the share has passed it again.
    private(set) var binLevel = 0.0
    /// How far the dust bin has filled during the clean, from 0 to 1:
    /// `binLevel`, reached over `binRiseDuration` each time that goes up. The
    /// dock's emptying is not taken off it; `binFill` is what shows.
    private var caughtFill = 0.0
    /// The rise `caughtFill` is on: where it started from and how long ago,
    /// or nil while it is at `binLevel`.
    private var binRise: (start: Double, age: TimeInterval)?
    /// How many times the robot has bumped into something, whether it turned
    /// away or ran along it.
    private(set) var bumpCount = 0
    /// How many times the robot has bumped into something it was not already
    /// running along. Holding the stick into a wall the robot runs along
    /// bumps it again every step but adds nothing here.
    private(set) var freshBumpCount = 0
    /// How many times the robot has driven into a spill from outside it, spent
    /// or not.
    private(set) var spillEntryCount = 0
    /// How many wheel prints have been laid, those caught since included.
    private(set) var printsLaidCount = 0
    /// The floor a mopping robot has left wet and that has not dried yet, the
    /// oldest first. Always empty while the robot sits on its dock and for a
    /// robot with no mop.
    private(set) var wetPatches: [WetPatch] = []
    /// How many wet patches have been laid, those dried since included.
    private var wetPatchesLaid = 0
    /// The way driven that is still to be made wet.
    private var mopTrail = MopTrail()
    /// The normal of the surface the robot is running along while steered,
    /// or nil when it is touching nothing that way.
    private var runningAlong: HomePoint?
    /// The turn the Camera view's stick is holding, from −1 (full left) to
    /// +1 (full right). Applied only while the robot drives freely.
    private(set) var turnAmount = 0.0
    /// Whether the player's thumb is on the Camera view's stick, even held
    /// straight up where the turn is 0. While it is, a bump runs the robot
    /// along what it touched rather than bouncing it off.
    private(set) var isSteering = false
    /// Whether the robot is choosing its own way to every mess and then home.
    /// It stays on until the robot docks or the player takes over.
    private(set) var isAutoCleaning = false
    /// How long the robot has driven since auto clean was last turned on. Read
    /// through `timeAutoCleaning`.
    private var autoCleanAge: TimeInterval = 0
    /// The mess auto clean last set out for, by its id.
    private var autoCleanTarget: Int?
    /// The messes auto clean drove all the way to without catching them, by
    /// id. It leaves them be, so it never circles one it cannot get.
    private var autoCleanMissed: Set<Int> = []
    /// The driving time since mess was last picked up, or since the clean
    /// began if none has been yet.
    private(set) var timeSinceLastPickUp: TimeInterval = 0
    /// How long the robot has driven freely with the stick alone and no mess
    /// left. Reaching `restBeforeHome` sends it home.
    private var restTime: TimeInterval = 0
    /// How long it has been since the last mess was caught, or nil while
    /// mess remains.
    private(set) var timeSinceAllClean: TimeInterval?
    /// How long ago the robot last drove onto its dock, or nil if it has not
    /// yet. Read through `timeSinceDocked`.
    private var dockedAge: TimeInterval?
    /// The faint dots on the floor leading from just ahead of the robot to
    /// its dock: the route the home button would take, a dot every
    /// `trailSpacing` points. Empty unless the way home is shown and a route
    /// to the dock exists.
    private(set) var trailHome: [HomePoint] = []
    /// Where the robot was when `trailHome` was last worked out, or nil while
    /// the way home is not shown.
    private var trailOrigin: HomePoint?

    /// How long the waiting parcel takes to pop in beside the dock.
    static let parcelPopDuration: TimeInterval = 0.25

    /// The spots a mopping robot is about to leave wet: those it has driven
    /// over but not yet cleared.
    private struct MopTrail {
        /// How far the robot has driven since it left its dock or was placed.
        var travelled = 0.0
        /// How far along that way the next spot is.
        var nextSpot = 0.0
        /// The spots passed, each with the way the robot faced there and how
        /// far along the way it is, the first passed first.
        var spots: [(position: HomePoint, heading: Double, at: Double)] = []
    }

    /// A fresh clean of `plan`, with the robot on its dock. `mops` says whether
    /// that robot leaves the floor wet behind it.
    init(plan: FloorPlan = .standard, mops: Bool = false) {
        self.plan = plan
        self.mops = mops
        self.columns = Int((plan.size.x / Self.cellSize).rounded(.up))
        self.rows = Int((plan.size.y / Self.cellSize).rounded(.up))
        self.barriers = plan.walls + plan.closedDoorways.map(\.span)
        self.closedFloors = plan.closedRooms.map(\.frame)
        self.furnitureFloors = plan.furniture.map(\.footprint)
        self.furnitureAndParcelFloors = furnitureFloors + [plan.parcelFootprint]
        self.robotPosition = plan.dockPosition
        self.heading = plan.dockHeading
        let crumbs = plan.messPositions.map { (position: $0, kind: Mess.Kind.crumb) }
        let spills = plan.spills.map { (position: $0.centre, kind: Mess.Kind.spill(radius: $0.radius)) }
        self.messes = (crumbs + spills).enumerated().map {
            Mess(id: $0.offset, position: $0.element.position, kind: $0.element.kind)
        }
        // A home with no mess at all has its parcel already waiting, and
        // nothing was caught there to celebrate.
        self.timeSinceAllClean = messes.isEmpty ? .infinity : nil
    }

    /// The robot's speed right now: the drive speed, except on its dock and
    /// while it turns on the spot in front of it.
    var speed: Double { driving == .docked || driving == .turningToDock ? 0 : Self.driveSpeed }

    var isDocked: Bool { driving == .docked }

    /// Whether the robot waits on its dock part-way through a clean: back from
    /// a trip home with mess left, until the player drives it off again. Never
    /// for a robot that has not left its dock yet.
    var isParked: Bool { isDocked && dockedAge != nil && !isAllClean }

    /// Whether the robot sits on its dock and takes no orders: before it first
    /// leaves, and once it has docked with every mess caught.
    var isOffDuty: Bool { isDocked && !isParked }

    /// How long the robot has been back on its dock with the clean finished,
    /// or nil while it is out cleaning, while it is parked and before it first
    /// leaves.
    var timeSinceDocked: TimeInterval? { isDocked && !isParked ? dockedAge : nil }

    /// How long the robot has been driving on auto clean, or nil while that is
    /// off. It stands still while the clean is paused.
    var timeAutoCleaning: TimeInterval? { isAutoCleaning ? autoCleanAge : nil }

    /// Whether the robot is on a trip home, from setting off until it is
    /// docked.
    var isOnTripHome: Bool {
        switch driving {
        case .home, .turningToDock, .backingIn: true
        case .free, .route, .docked: false
        }
    }

    /// Whether every mess has been picked up.
    var isAllClean: Bool { messes.isEmpty }

    /// The mess left that lies still: all of it but a spill shrinking away,
    /// which is among `pickUpFlights`.
    var restingMesses: [Mess] { messes.filter { spillAges[$0.id] == nil } }

    /// Whether the wheels leave prints: from when the robot drives into a
    /// spill until it is `stickyDistance` past it. Never with a mop.
    var areWheelsSticky: Bool { stickyWheels != nil }

    /// How sticky the wheels are, from 0 to 1: 1 while the robot is in a
    /// spill, then falling evenly to 0 at `stickyDistance` past it. Always 0
    /// for a spill with no prints left to give, since its wheels lay nothing.
    var wheelStickiness: Double {
        guard let stickyWheels,
              printCounts[stickyWheels.spillID, default: 0] < Self.maxPrintsPerSpill else { return 0 }
        return max(0, 1 - stickyWheels.travelled / Self.stickyDistance)
    }

    /// How full the dust bin looks, from 0 to 1: rising as mess arrives, then
    /// falling to empty as the dock sucks it out at the end of the clean. A
    /// parked robot's bin keeps its fill. It moves only as the world is ticked,
    /// so it holds still while a clean is paused, and both views show the same
    /// fill at every moment.
    var binFill: Double {
        guard let timeSinceDocked else { return caughtFill }
        return caughtFill * DockingHold.emptyingLevel(at: timeSinceDocked)
    }

    /// Whether the home button shows: whenever the robot is off its dock,
    /// whether mess is left or not.
    var isHomeButtonShowing: Bool { !isDocked }

    /// Whether the auto clean button shows: while there is mess to drive to
    /// and the robot is out cleaning or parked.
    var isAutoButtonShowing: Bool { !isAllClean && !isOffDuty }

    /// Whether the leftover mess should be pointed out: some remains and none
    /// has been picked up for `hintDelay`.
    var isHintShowing: Bool { !isAllClean && timeSinceLastPickUp >= Self.hintDelay }

    /// Whether the way home should be pointed out: no mess is left, but the
    /// robot is neither on its dock nor already on a trip home. While it is,
    /// the home button and the dock pulse together.
    var isShowingWayHome: Bool {
        guard isAllClean else { return false }
        switch driving {
        case .free, .route: return true
        case .home, .turningToDock, .backingIn, .docked: return false
        }
    }

    /// Where the parcel waits beside the dock, or nil while mess remains.
    var parcelSpot: HomePoint? { isAllClean ? plan.parcelPosition : nil }

    /// Whether the robot overlaps the floor the parcel stands on.
    private var isOverParcelFloor: Bool {
        plan.parcelFootprint.closestPoint(to: robotPosition).distance(to: robotPosition) < Self.robotRadius
    }

    /// Whether the robot bumps into the parcel. A parcel that appeared under
    /// the robot lets it drive out first, so it is never caught inside.
    var isParcelSolid: Bool { parcelSpot != nil && !isOverParcelFloor }

    /// How large the waiting parcel is drawn, as a share of its full size: 0
    /// while mess remains, then popping up over `parcelPopDuration` with a
    /// small overshoot and settling at 1.
    var parcelScale: Double {
        guard let elapsed = timeSinceAllClean else { return 0 }
        let progress = min(max(elapsed / Self.parcelPopDuration, 0), 1)
        // Ease out with a little overshoot, landing exactly on 1.
        let overshoot = 1.7
        let t = progress - 1
        return 1 + (overshoot + 1) * t * t * t + overshoot * t * t
    }

    /// The points the robot is still to pass on its way, the dock included on
    /// a trip home. Empty when driving freely.
    var plannedRoute: [HomePoint] {
        switch driving {
        case .route(let points): points
        case .home(let points): points + [plan.dockPosition]
        case .turningToDock, .backingIn: [plan.dockPosition]
        case .free, .docked: []
        }
    }

    // MARK: - Steering

    /// Puts the robot at `position` facing `heading`, driving freely. Used to
    /// start a scene somewhere other than the dock.
    func place(at position: HomePoint, heading: Double) {
        robotPosition = position
        self.heading = heading
        driving = .free
        mopTrail = MopTrail()
        refreshTrail()
    }

    /// The robot leaves its dock and starts driving straight ahead.
    func driveOff() {
        if driving == .docked { driving = .free }
    }

    /// The player pushed the thumb-stick. The robot turns to the stick's
    /// direction and drives freely; how far the stick is pushed makes no
    /// difference to its speed. A stick inside the dead zone changes nothing,
    /// so letting go leaves the robot driving the way it was going.
    func steer(_ stick: HomePoint) {
        guard stick.length > Self.stickDeadZone else { return }
        isAutoCleaning = false
        heading = stick.angle
        turnAmount = 0
        isSteering = false
        driving = .free
        refreshTrail()
    }

    /// The player is holding the Camera view's stick, which steers like a
    /// steering wheel: `amount` runs from −1 (full left) to +1 (full right)
    /// and is held until changed, so 0 drives straight on. A positive turn
    /// raises the heading, which is the robot's right because the map's y
    /// points down. Taking the stick ends auto clean and any route or trip
    /// home and drives freely, and drives a parked robot off its dock. Does
    /// nothing while the robot is off duty.
    func turn(_ amount: Double) {
        guard !isOffDuty else { return }
        isAutoCleaning = false
        turnAmount = min(max(amount, -1), 1)
        isSteering = true
        restTime = 0
        driving = .free
        refreshTrail()
    }

    /// The player let go of the Camera view's stick. The robot drives straight
    /// on, and bounces off what it bumps again.
    func letGo() {
        turnAmount = 0
        isSteering = false
    }

    /// The player tapped a spot, which ends auto clean. The robot drives a
    /// route around the furniture to it, then carries on freely. A spot no
    /// route leads to, or whose route ends behind a wall from it or short of a
    /// gap too tight to drive through, becomes the nearest floor one does
    /// reach, in the spot's own room first. Returns false, changing nothing
    /// else, when no route leads to the spot and there is no such floor or the
    /// robot is cut off from its dock.
    @discardableResult
    func go(to target: HomePoint) -> Bool {
        isAutoCleaning = false
        var points = route(to: target)
        if points == nil || isCutOffFromItsSquare(target) {
            points = routeToReachableFloor(near: target) ?? points
        }
        guard let points else { return false }
        follow(points)
        return true
    }

    /// Sets the robot off along the route through `points`.
    private func follow(_ points: [HomePoint]) {
        driving = .route(points)
        turnAmount = 0
        isSteering = false
        refreshTrail()
    }

    /// The player pressed the auto clean button. Turned on, the robot drives
    /// itself to every mess and then home, once any route it is already on
    /// ends. With mess left it leaves the dock it is parked on, or breaks off
    /// a trip home, at once. Turned off, it drives on freely the way it is
    /// facing. Does nothing while the robot is off duty.
    func setAutoCleaning(_ isOn: Bool) {
        guard isOn != isAutoCleaning, !isOffDuty else { return }
        isAutoCleaning = isOn
        autoCleanAge = 0
        autoCleanTarget = nil
        autoCleanMissed = []
        letGo()
        if !isOn || isParked || (isOnTripHome && !isAllClean) {
            driving = .free
            refreshTrail()
        }
    }

    /// The trip home: the robot drives to the spot in front of its dock,
    /// turns to face the room, backs onto the dock and stops there. One
    /// already turning or backing in carries on.
    @discardableResult
    func sendHome() -> Bool {
        switch driving {
        case .turningToDock, .backingIn, .docked: return true
        case .free, .route, .home: break
        }
        guard let points = route(to: plan.dockApproach) else { return false }
        driving = .home(points)
        turnAmount = 0
        isSteering = false
        refreshTrail()
        return true
    }

    /// The player pressed the home button, which ends auto clean. Sends the
    /// robot home, where it parks if mess is still left, and returns whether
    /// that started a trip: a press while it is already on its way, docking or
    /// docked, or with no route to the dock, changes nothing.
    @discardableResult
    func pressHome() -> Bool {
        isAutoCleaning = false
        switch driving {
        case .free, .route: return sendHome()
        case .home, .turningToDock, .backingIn, .docked: return false
        }
    }

    // MARK: - Moving

    /// Moves the robot on by `dt` seconds at the drive speed, cleaning the
    /// floor and mess under it. A bump turns it away from what it hit and it
    /// keeps going. Picking up the last mess sends it home, as does leaving
    /// the stick alone for `restBeforeHome` once no mess is left. A tick longer
    /// than `longestTick` changes nothing at all.
    func tick(dt: TimeInterval) {
        guard dt > 0, dt <= Self.longestTick else { return }
        defer { refreshTrail() }
        raiseBinFill(by: dt)
        advancePickUps(by: dt)
        if let elapsed = timeSinceAllClean { timeSinceAllClean = elapsed + dt }
        if let elapsed = timeSinceDocked { dockedAge = elapsed + dt }
        guard driving != .docked else { return }
        let caughtBefore = caughtCount
        timeSinceLastPickUp += dt
        if isAutoCleaning { autoCleanAge += dt }
        var remaining = dt * Self.driveSpeed
        cleanUnderRobot()
        chooseAutoCleanRoute()
        while remaining > 0, driving != .docked {
            let step = min(remaining, Self.maxStep)
            remaining -= step
            let before = robotPosition
            advance(by: step)
            shrinkSpills(by: step / Self.driveSpeed)
            trackWheels(from: before)
            dryFloor(by: step / Self.driveSpeed)
            mopFloor(from: before)
            cleanUnderRobot()
        }
        if caughtCount > caughtBefore {
            timeSinceLastPickUp = 0
            restTime = 0
            if isAllClean {
                timeSinceAllClean = 0
                sendHome()
            }
        } else {
            headHomeIfLeftAlone(for: dt)
        }
    }

    // MARK: - Auto clean

    /// While auto clean is on and the robot is not on its way anywhere, sends
    /// it to the mess left with the shortest route, or home when there is none
    /// it can get to. While a spill is still shrinking away or a print still
    /// lies under the robot, and nothing else is left, it just drives on.
    private func chooseAutoCleanRoute() {
        guard isAutoCleaning, driving == .free else { return }
        if let target = autoCleanTarget, messes.contains(where: { $0.id == target }) {
            autoCleanMissed.insert(target)
        }
        autoCleanTarget = nil
        let waiting = restingMesses.filter { !printsUnderRobot.contains($0.id) && !autoCleanMissed.contains($0.id) }
        if let nearest = shortestRoute(toAnyOf: waiting) {
            autoCleanTarget = nearest.id
            follow(nearest.points)
        } else if spillAges.isEmpty, printsUnderRobot.isEmpty {
            sendHome()
        }
    }

    /// The shortest of the routes to `messes`, with the id of the mess it leads
    /// to, or nil when none of them has one.
    private func shortestRoute(toAnyOf messes: [Mess]) -> (id: Int, points: [HomePoint])? {
        let nearestFirst = messes
            .map { (mess: $0, distance: $0.position.distance(to: robotPosition)) }
            .sorted { $0.distance < $1.distance }
        var best: (id: Int, points: [HomePoint], length: Double)?
        for (mess, distance) in nearestFirst {
            // No route is shorter than the straight line, so nothing further
            // off than this can beat the best so far.
            if let best, distance >= best.length { break }
            guard let route = routeAndLength(to: mess) else { continue }
            if best.map({ route.length < $0.length }) ?? true {
                best = (id: mess.id, points: route.points, length: route.length)
            }
        }
        return best.map { (id: $0.id, points: $0.points) }
    }

    /// The route to `mess` and how long it is, all the way to the mess even
    /// when the robot cannot stand right on it. Nil when there is no route, or
    /// when it only leads to the other side of something solid.
    private func routeAndLength(to mess: Mess) -> (points: [HomePoint], length: Double)? {
        guard let points = route(to: mess.position) else { return nil }
        var stops = [robotPosition] + points
        if points.last != mess.position { stops.append(mess.position) }
        let approach = stops[stops.count - 2]
        guard approach.distance(to: mess.position) <= Self.robotRadius
                || isClearLine(from: approach, to: mess.position) else { return nil }
        let length = zip(stops, stops.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
        return (points, length)
    }

    // MARK: - The trail home

    /// Brings `trailHome` up to date: cleared when the way home stops being
    /// shown, and worked out again when it starts or once the robot has moved
    /// more than `trailRefreshDistance` from where it was last worked out,
    /// rather than every tick.
    private func refreshTrail() {
        guard isShowingWayHome else {
            trailOrigin = nil
            if !trailHome.isEmpty { trailHome = [] }
            return
        }
        if let origin = trailOrigin, origin.distance(to: robotPosition) <= Self.trailRefreshDistance { return }
        trailOrigin = robotPosition
        trailHome = route(to: plan.dockApproach).map {
            Self.trail(from: robotPosition, along: $0 + [plan.dockPosition])
        } ?? []
    }

    /// The dots of a trail from `start` through the points of `route`: one
    /// every `trailSpacing` along the way, the first that far from `start`,
    /// and the last on the route's end.
    static func trail(from start: HomePoint, along route: [HomePoint]) -> [HomePoint] {
        guard let end = route.last else { return [] }
        var dots: [HomePoint] = []
        var from = start
        // How far along the way the next dot lies from `from`.
        var untilNext = trailSpacing
        for corner in route {
            let leg = corner - from
            let length = leg.length
            var travelled = 0.0
            if length > 0 {
                while length - travelled >= untilNext {
                    travelled += untilNext
                    dots.append(from + leg * (travelled / length))
                    untilNext = trailSpacing
                }
            }
            untilNext -= length - travelled
            from = corner
        }
        if dots.last.map({ $0.distance(to: end) > 1e-6 }) ?? true { dots.append(end) }
        return dots
    }

    /// With no mess left, counts the time the robot drives freely with the
    /// stick alone, and sends it home once that reaches `restBeforeHome`.
    private func headHomeIfLeftAlone(for dt: TimeInterval) {
        guard isAllClean, driving == .free, !isSteering else {
            restTime = 0
            return
        }
        restTime += dt
        if restTime >= Self.restBeforeHome {
            restTime = 0
            sendHome()
        }
    }

    private func advance(by step: Double) {
        switch driving {
        case .docked:
            return
        case .free:
            // Turn for as long as this step takes at the drive speed.
            heading += turnAmount * Self.turnRate * step / Self.driveSpeed
            move(by: step)
        case .route(let points), .home(let points):
            followRoute(points, by: step)
        case .turningToDock:
            // Turn for as long as this step takes at the drive speed.
            turnToDockHeading(by: Self.dockTurnRate * step / Self.driveSpeed)
        case .backingIn:
            backIn(by: step)
        }
    }

    /// Turns the robot on the spot by up to `angle`, the shorter way, toward
    /// the way it faces on its dock. Once it faces that way it starts to
    /// back in.
    private func turnToDockHeading(by angle: Double) {
        let gap = remainder(plan.dockHeading - heading, 2 * Double.pi)
        if abs(gap) > angle {
            heading += gap > 0 ? angle : -angle
        } else {
            heading = plan.dockHeading
            driving = .backingIn
        }
    }

    /// Moves the robot `step` straight back toward its dock, still facing the
    /// room, and docks it on arrival.
    private func backIn(by step: Double) {
        let toDock = plan.dockPosition - robotPosition
        if toDock.length > step {
            robotPosition = robotPosition + toDock * (step / toDock.length)
        } else {
            robotPosition = plan.dockPosition
            driving = .docked
            dockedAge = 0
            isAutoCleaning = false
        }
    }

    private func followRoute(_ points: [HomePoint], by step: Double) {
        var points = points
        var step = step
        while step > 0, let next = points.first {
            let toNext = next - robotPosition
            let distance = toNext.length
            if distance > 0 { heading = toNext.angle }
            if distance > step {
                if !move(by: step) {
                    // Something was in the way and the robot has turned away
                    // from it. Plan again from here to the same end, or drive
                    // on freely if there is no way there.
                    replan(towards: points.last ?? next)
                    return
                }
                step = 0
            } else {
                if !isBlocked(at: next) { robotPosition = next }
                step -= distance
                points.removeFirst()
            }
        }
        switch driving {
        case .home where points.isEmpty:
            driving = .turningToDock
        case .home:
            driving = .home(points)
        case .route where points.isEmpty:
            driving = .free
            if step > 0 { move(by: step) }
        case .route:
            driving = .route(points)
        case .free, .turningToDock, .backingIn, .docked:
            break
        }
    }

    private func replan(towards end: HomePoint) {
        let homing: Bool
        switch driving {
        case .home: homing = true
        case .route: homing = false
        case .free, .turningToDock, .backingIn, .docked: return
        }
        guard let points = route(to: homing ? plan.dockApproach : end) else {
            driving = .free
            return
        }
        driving = homing ? .home(points) : .route(points)
    }

    /// Moves `step` along the heading. If that would hit something, runs
    /// along it while the player is steering freely, and otherwise turns away
    /// from it, then moves along the new heading instead. Returns false when a
    /// bump turned the robot.
    @discardableResult
    private func move(by step: Double) -> Bool {
        let target = robotPosition + HomePoint(angle: heading) * step
        guard let normal = collisionNormal(at: target) else {
            robotPosition = target
            if runningAlong != nil,
               collisionNormal(at: robotPosition, clearance: Self.contactReach) == nil {
                runningAlong = nil
            }
            return true
        }
        bumpCount += 1
        let steered = isSteering && driving == .free
        if !steered || (runningAlong.map { normal.dot($0) <= Self.sameSurfaceLimit } ?? true) {
            freshBumpCount += 1
        }
        runningAlong = nil
        if steered, runAlong(normal, step: step) {
            runningAlong = normal
            return false
        }
        turnAway(from: normal, step: step)
        return false
    }

    /// Below this, the heading counts as meeting a surface head-on: the share
    /// of it that runs along the surface rather than into it.
    private static let headOnLimit = 1e-3

    /// Turns the robot to run along the surface with `normal`, which its step
    /// would have hit, and takes the full step that way. It takes the
    /// way along the surface nearer its heading, or the side the stick leans
    /// toward (the right when straight) when it meets the surface head-on.
    /// In a corner, where that way is blocked too, it takes whichever is nearer
    /// its heading of the other way along the first surface and the way along
    /// the second surface that leaves the first, so it never doubles back when
    /// it need not. Returns false, changing nothing, when every way is blocked.
    private func runAlong(_ normal: HomePoint, step: Double) -> Bool {
        let ahead = HomePoint(angle: heading)
        let along = HomePoint(x: -normal.y, y: normal.x)
        let lean = ahead.dot(along)
        let first: HomePoint
        if abs(lean) > Self.headOnLimit {
            first = lean > 0 ? along : along * -1
        } else {
            // The robot's right, as the Camera view sees it.
            let right = HomePoint(x: -ahead.y, y: ahead.x)
            let toRight = along.dot(right) > 0 ? along : along * -1
            first = turnAmount < 0 ? toRight * -1 : toRight
        }

        var others = [first * -1]
        if let corner = collisionNormal(at: robotPosition + first * step) {
            // Along the second surface, the way that leaves the first.
            let second = HomePoint(x: -corner.y, y: corner.x)
            let leaving = second.dot(normal)
            if abs(leaving) > Self.headOnLimit {
                others.append(leaving > 0 ? second : second * -1)
            }
        }
        others.sort { $0.dot(ahead) > $1.dot(ahead) }

        for direction in [first] + others {
            let next = robotPosition + direction * step
            if !isBlocked(at: next) {
                // Keep the heading's winding so it changes by the turn alone.
                heading += remainder(direction.angle - heading, 2 * Double.pi)
                robotPosition = next
                return true
            }
        }
        return false
    }

    /// Bounces the heading off the surface with `normal`, turned a little
    /// further so the robot wanders, and takes the step along it. If that way
    /// is blocked too, keeps turning until it finds a way that is not.
    private func turnAway(from normal: HomePoint, step: Double) {
        let direction = HomePoint(angle: heading)
        let bounced = direction - normal * (2 * direction.dot(normal))
        let first = bounced.angle + Self.bumpTurnBias
        let turns = 24
        for turn in 0..<turns {
            let candidate = first + Double(turn) * (2 * Double.pi / Double(turns))
            let target = robotPosition + HomePoint(angle: candidate) * step
            if !isBlocked(at: target) {
                heading = candidate
                robotPosition = target
                return
            }
        }
        // Boxed in on every side (never in the standard home): face the
        // bounce and try again next step.
        heading = first
    }

    // MARK: - Cleaning

    private func cleanUnderRobot() {
        let reach = Self.robotRadius
        if !printsUnderRobot.isEmpty {
            let under = messes.filter { $0.position.distance(to: robotPosition) <= reach }
            printsUnderRobot.formIntersection(under.map(\.id))
        }
        let caught = messes.filter(isWithinReach)
        if !caught.isEmpty {
            let ids = Set(caught.map(\.id))
            messes.removeAll { ids.contains($0.id) }
            caughtCount += caught.count
            pickUps += caught.map { PickUp(mess: $0, age: 0) }
        }
        let spillShare = mops ? 1 : Self.spillCleanShare
        for mess in messes where spillAges[mess.id] == nil {
            guard case .spill(let radius) = mess.kind,
                  mess.position.distance(to: robotPosition) <= radius * spillShare else { continue }
            spillAges[mess.id] = 0
        }
        let size = Self.cellSize
        let minColumn = max(0, Int((robotPosition.x - reach) / size))
        let maxColumn = min(columns - 1, Int((robotPosition.x + reach) / size))
        let minRow = max(0, Int((robotPosition.y - reach) / size))
        let maxRow = min(rows - 1, Int((robotPosition.y + reach) / size))
        guard minColumn <= maxColumn, minRow <= maxRow else { return }
        for row in minRow...maxRow {
            for column in minColumn...maxColumn {
                let cell = FloorCell(column: column, row: row)
                if center(of: cell).distance(to: robotPosition) <= reach {
                    markCleaned(cell)
                }
            }
        }
    }

    /// Adds `cell` to the cleaned floor: it lengthens the run beside it, joins
    /// the two it lies between, or starts a run of its own. A cell that is
    /// already clean changes nothing.
    private func markCleaned(_ cell: FloorCell) {
        guard !isCleaned(cell) else { return }
        cleanedCells.insert(cell)

        // Halve the way to the first run that lies after the cell.
        var next = 0
        var end = cleanedRuns.count
        while next < end {
            let middle = (next + end) / 2
            let run = cleanedRuns[middle]
            if (run.row, run.columns.lowerBound) < (cell.row, cell.column) {
                next = middle + 1
            } else {
                end = middle
            }
        }

        func run(at index: Int) -> CleanedRun? {
            guard cleanedRuns.indices.contains(index), cleanedRuns[index].row == cell.row else { return nil }
            return cleanedRuns[index]
        }
        var first = cell.column, last = cell.column
        var touched = next..<next
        if let before = run(at: next - 1), before.columns.upperBound == cell.column - 1 {
            first = before.columns.lowerBound
            touched = next - 1..<next
        }
        if let after = run(at: next), after.columns.lowerBound == cell.column + 1 {
            last = after.columns.upperBound
            touched = touched.lowerBound..<next + 1
        }
        cleanedRuns.replaceSubrange(touched, with: [CleanedRun(row: cell.row, columns: first...last)])
    }

    func isCleaned(_ cell: FloorCell) -> Bool { cleanedCells.contains(cell) }

    /// Whether the robot catches `mess` from where it is now: anything under
    /// it, whatever the direction, and anything its mouth reaches just ahead
    /// with nothing solid in between. Never a spill, nor a print the robot has
    /// only just laid and is still over.
    private func isWithinReach(_ mess: Mess) -> Bool {
        if case .spill = mess.kind { return false }
        if printsUnderRobot.contains(mess.id) { return false }
        let offset = mess.position - robotPosition
        let distance = offset.length
        if distance <= Self.robotRadius { return true }
        guard distance <= Self.catchReach,
              abs(remainder(offset.angle - heading, 2 * Double.pi)) <= Self.catchHalfAngle else { return false }
        return isClearLine(from: robotPosition, to: mess.position)
    }

    /// Whether the straight line from `a` to `b` crosses no wall, closed
    /// door or furniture.
    private func isClearLine(from a: HomePoint, to b: HomePoint) -> Bool {
        if isWallBetween(a, b) { return false }
        for piece in plan.furniture {
            let r = piece.footprint
            if r.contains(a) || r.contains(b) { return false }
            let corners = [HomePoint(x: r.minX, y: r.minY), HomePoint(x: r.maxX, y: r.minY),
                           HomePoint(x: r.maxX, y: r.maxY), HomePoint(x: r.minX, y: r.maxY)]
            for i in 0..<4 where Self.crosses(a, b, corners[i], corners[(i + 1) % 4]) {
                return false
            }
        }
        return true
    }

    /// Whether the straight line from `a` to `b` crosses a wall or a closed
    /// door, whatever furniture it passes over.
    private func isWallBetween(_ a: HomePoint, _ b: HomePoint) -> Bool {
        barriers.contains { Self.crosses(a, b, $0.start, $0.end) }
    }

    /// Whether the segments `p1`–`p2` and `q1`–`q2` touch or cross.
    private static func crosses(_ p1: HomePoint, _ p2: HomePoint, _ q1: HomePoint, _ q2: HomePoint) -> Bool {
        func side(_ a: HomePoint, _ b: HomePoint, _ c: HomePoint) -> Double {
            (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
        }
        func within(_ a: HomePoint, _ b: HomePoint, _ c: HomePoint) -> Bool {
            min(a.x, b.x) <= c.x && c.x <= max(a.x, b.x) && min(a.y, b.y) <= c.y && c.y <= max(a.y, b.y)
        }
        let d1 = side(q1, q2, p1), d2 = side(q1, q2, p2)
        let d3 = side(p1, p2, q1), d4 = side(p1, p2, q2)
        if ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) && ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0)) {
            return true
        }
        return (d1 == 0 && within(q1, q2, p1)) || (d2 == 0 && within(q1, q2, p2))
            || (d3 == 0 && within(p1, p2, q1)) || (d4 == 0 && within(p1, p2, q2))
    }

    // MARK: - Spills and sticky wheels

    /// Shrinks every spill the robot has cleaned or wiped by `dt` more, and
    /// counts those now gone as caught and in the bin.
    private func shrinkSpills(by dt: TimeInterval) {
        guard !spillAges.isEmpty else { return }
        for id in spillAges.keys { spillAges[id, default: 0] += dt }
        let gone = Set(spillAges.filter { $0.value >= Self.spillShrinkDuration }.keys)
        guard !gone.isEmpty else { return }
        for id in gone { spillAges[id] = nil }
        messes.removeAll { gone.contains($0.id) }
        caughtCount += gone.count
        fillBin()
    }

    /// Counts the robot driving into a spill. With no mop that makes the wheels
    /// sticky while the robot's centre is inside the spill and, once it has
    /// left, lays a print every `printSpacing` along the way just driven from
    /// `before` until it is `stickyDistance` on. A spill that shrinks away
    /// under the robot counts as left. With no mess left the clean is finished,
    /// and the wheels are clean at once.
    private func trackWheels(from before: HomePoint) {
        guard !isAllClean else {
            // Set only when it changes, so nothing is redrawn for clean wheels.
            if stickyWheels != nil { stickyWheels = nil }
            return
        }
        let spill = messes.first { mess in
            guard case .spill(let radius) = mess.kind else { return false }
            return mess.position.distance(to: robotPosition) <= radius
        }
        if let spill, spill.id != spillUnderRobot { spillEntryCount += 1 }
        spillUnderRobot = spill?.id
        // The mop wipes the spill up before the wheels reach it.
        guard !mops else { return }
        if let spill {
            stickyWheels = (spillID: spill.id, travelled: 0, nextPrint: Self.printSpacing)
            return
        }
        guard var wheels = stickyWheels else { return }
        let moved = robotPosition.distance(to: before)
        guard moved > 0 else { return }
        wheels.travelled += moved
        while wheels.nextPrint <= min(wheels.travelled, Self.stickyDistance) {
            // Exactly on the spacing, which may be part-way through the step.
            let back = (wheels.travelled - wheels.nextPrint) / moved
            layPrint(at: robotPosition + (before - robotPosition) * back, from: wheels.spillID)
            wheels.nextPrint += Self.printSpacing
        }
        stickyWheels = wheels.travelled < Self.stickyDistance ? wheels : nil
    }

    /// Leaves a wheel print at `position`, facing as the robot does, unless
    /// the spill it comes from has given all it can. None is laid where the
    /// parked robot stands: it would lie hidden under the charging pad and
    /// behind the robot as it drives off, and the clean could not be finished.
    private func layPrint(at position: HomePoint, from spillID: Int) {
        guard position.distance(to: plan.dockPosition) > Self.robotRadius else { return }
        let count = printCounts[spillID, default: 0]
        guard count < Self.maxPrintsPerSpill else { return }
        printCounts[spillID] = count + 1
        printsLaidCount += 1
        // Every mess there has been was either caught or is still here.
        let id = caughtCount + messes.count
        messes.append(Mess(id: id, position: position, kind: .wheelPrint(heading: heading)))
        printsUnderRobot.insert(id)
    }

    // MARK: - Mopping

    /// Dries every wet patch by `dt` more and lets go of those now dry.
    private func dryFloor(by dt: TimeInterval) {
        guard !wetPatches.isEmpty else { return }
        for i in wetPatches.indices { wetPatches[i].age += dt }
        wetPatches.removeAll { $0.age >= Self.wetPatchLifetime }
    }

    /// Lays a wet patch every `wetPatchSpacing` along the way just driven from
    /// `before`, each once the back of the robot has reached it. The spots are
    /// taken from the way the robot's middle went rather than from behind it
    /// now, so a bump that turns it round leaves no gap in the stripe and puts
    /// no patch in the wall. Back on the dock the floor is done with.
    private func mopFloor(from before: HomePoint) {
        guard mops else { return }
        guard !isDocked else {
            wetPatches = []
            mopTrail = MopTrail()
            return
        }
        let moved = robotPosition.distance(to: before)
        guard moved > 0 else { return }
        mopTrail.travelled += moved
        while mopTrail.nextSpot <= mopTrail.travelled {
            // Exactly on the spacing, which may be part-way through the step.
            let back = (mopTrail.travelled - mopTrail.nextSpot) / moved
            mopTrail.spots.append((position: robotPosition + (before - robotPosition) * back,
                                   heading: heading, at: mopTrail.nextSpot))
            mopTrail.nextSpot += Self.wetPatchSpacing
        }
        while let spot = mopTrail.spots.first, mopTrail.travelled - spot.at >= Self.robotRadius {
            mopTrail.spots.removeFirst()
            wetPatches.append(WetPatch(id: wetPatchesLaid, position: spot.position, heading: spot.heading))
            wetPatchesLaid += 1
        }
    }

    // MARK: - Pick-ups in flight

    /// The front of the robot, where caught mess goes in.
    var mouth: HomePoint { robotPosition + HomePoint(angle: heading) * Self.robotRadius }

    /// Every pick-up in flight, where it is now and how big, and every spill
    /// shrinking away.
    var pickUpFlights: [PickUpFlight] {
        let shrinking = messes.compactMap { mess in
            spillAges[mess.id].map { age in
                let progress = min(max(age / Self.spillShrinkDuration, 0), 1)
                return PickUpFlight(mess: mess, position: mess.position, scale: 1 - progress * progress)
            }
        }
        return pickUps.map { Self.flight(of: $0, into: mouth) } + shrinking
    }

    /// Where `pickUp` is on its way from where it lay to `mouth`, and how big:
    /// it starts slowly and rushes at the end, shrinking to nothing as it
    /// arrives after `pickUpDuration`.
    static func flight(of pickUp: PickUp, into mouth: HomePoint) -> PickUpFlight {
        let progress = min(max(pickUp.age / pickUpDuration, 0), 1)
        let eased = progress * progress
        let from = pickUp.mess.position
        return PickUpFlight(mess: pickUp.mess, position: from + (mouth - from) * eased, scale: 1 - eased)
    }

    /// Ages every pick-up in flight by `dt` and lets go of those that have
    /// arrived, which starts the bin's fill rising.
    private func advancePickUps(by dt: TimeInterval) {
        guard !pickUps.isEmpty else { return }
        for i in pickUps.indices { pickUps[i].age += dt }
        let inFlight = pickUps.count
        pickUps.removeAll { $0.age >= Self.pickUpDuration }
        if pickUps.count < inFlight { fillBin() }
    }

    /// Brings the bin's level up to the share of the mess now in it, if that
    /// is more, and starts its fill rising there.
    private func fillBin() {
        let inBin = caughtCount - pickUps.count
        binLevel = max(binLevel, Double(inBin) / Double(caughtCount + messes.count))
        binRise = (start: caughtFill, age: 0)
    }

    /// Moves the bin's fill `dt` further toward its level: quickly at first,
    /// then settling. More mess arriving part-way starts a new rise from
    /// where the fill is, so it never jumps or drops.
    private func raiseBinFill(by dt: TimeInterval) {
        guard var rise = binRise else { return }
        rise.age += dt
        guard rise.age < Self.binRiseDuration else {
            caughtFill = binLevel
            binRise = nil
            return
        }
        let left = 1 - rise.age / Self.binRiseDuration
        caughtFill = rise.start + (binLevel - rise.start) * (1 - left * left)
        binRise = rise
    }

    // MARK: - Collisions

    /// Whether the robot, centred on `point`, would overlap a wall, a closed
    /// door, furniture or a solid parcel, stand in a closed room, or stick
    /// out of the home.
    func isBlocked(at point: HomePoint) -> Bool {
        collisionNormal(at: point) != nil
    }

    /// The direction pointing away from whatever the robot would overlap at
    /// `point`, or nil when it overlaps nothing. The parcel counts when
    /// `parcelIsSolid` says so, or while it is solid if that is left out.
    private func collisionNormal(at point: HomePoint, clearance: Double = 0,
                                 parcelIsSolid: Bool? = nil) -> HomePoint? {
        let r = Self.robotRadius + clearance
        if point.x < r { return HomePoint(x: 1, y: 0) }
        if point.x > plan.size.x - r { return HomePoint(x: -1, y: 0) }
        if point.y < r { return HomePoint(x: 0, y: 1) }
        if point.y > plan.size.y - r { return HomePoint(x: 0, y: -1) }

        for floor in closedFloors where floor.contains(point) {
            return outwardNormal(from: floor, at: point)
        }

        var closest: HomePoint?
        var closestDistance = r
        for wall in barriers {
            let p = wall.closestPoint(to: point)
            let d = p.distance(to: point)
            if d < closestDistance { closest = p; closestDistance = d }
        }
        for footprint in parcelIsSolid ?? isParcelSolid ? furnitureAndParcelFloors : furnitureFloors {
            if footprint.contains(point) {
                return outwardNormal(from: footprint, at: point)
            }
            let p = footprint.closestPoint(to: point)
            let d = p.distance(to: point)
            if d < closestDistance { closest = p; closestDistance = d }
        }
        guard let closest else { return nil }
        let away = point - closest
        return away.length > 0 ? away * (1 / away.length) : HomePoint(angle: heading + .pi)
    }

    /// For a point inside `rect`, the direction to its nearest edge.
    private func outwardNormal(from rect: HomeRect, at point: HomePoint) -> HomePoint {
        let edges: [(Double, HomePoint)] = [
            (point.x - rect.minX, HomePoint(x: -1, y: 0)),
            (rect.maxX - point.x, HomePoint(x: 1, y: 0)),
            (point.y - rect.minY, HomePoint(x: 0, y: -1)),
            (rect.maxY - point.y, HomePoint(x: 0, y: 1)),
        ]
        return edges.min { $0.0 < $1.0 }!.1
    }

    // MARK: - Routes

    func center(of cell: FloorCell) -> HomePoint {
        HomePoint(x: (Double(cell.column) + 0.5) * Self.cellSize, y: (Double(cell.row) + 0.5) * Self.cellSize)
    }

    func cell(containing point: HomePoint) -> FloorCell {
        FloorCell(
            column: min(max(Int(point.x / Self.cellSize), 0), columns - 1),
            row: min(max(Int(point.y / Self.cellSize), 0), rows - 1)
        )
    }

    /// The points the robot would drive through to reach `target` from where
    /// it is now, going around walls, furniture and the waiting parcel on the
    /// floor grid. A target the robot cannot sit on (on the sofa, against a
    /// wall, in a closed room) is moved to the nearest spot it can. Returns
    /// nil when nothing reachable is near.
    func route(to target: HomePoint) -> [HomePoint]? {
        let passable = passableCells()
        guard let start = nearestPassable(to: robotPosition, in: passable),
              let goal = nearestPassable(to: target, in: passable) else { return nil }
        guard let cells = shortestPath(from: start, to: goal, passable: passable) else { return nil }

        var points = simplified(cells.map(center(of:)))
        // The first cell's centre is where the robot already is, give or take
        // half a cell; drop it so the robot does not double back. It stays
        // when going straight to the next point would hit something, such as
        // the corner of the parcel the robot stands beside.
        if points.count > 1, isOpenRun(from: robotPosition, to: points[1]) { points.removeFirst() }
        if !isBlocked(at: target) {
            // Within a cell of the exact spot, the goal cell's centre is only
            // a detour. It stays when going straight to the spot would clip
            // something, such as the corner of a crate.
            let before = points.dropLast().last ?? robotPosition
            if let last = points.last, last.distance(to: target) < Self.cellSize,
               isOpenRun(from: before, to: target) {
                points.removeLast()
            }
            points.append(target)
        }
        return points
    }

    /// Whether a route leads the robot right up to `point`. Its own square of
    /// the floor grid must be one that routes pass: next to a gap too tight
    /// for them, `route(to:)` heads for the nearest square that is, which can
    /// lie on the far side of a wall.
    func canReach(_ point: HomePoint) -> Bool {
        let square = center(of: cell(containing: point))
        return !isBlocked(at: point) && collisionNormal(at: square, clearance: Self.routeClearance) == nil
            && route(to: point) != nil
    }

    /// Whether the robot cannot get to `target` from the square `route(to:)`
    /// heads for on the way there: the nearest one routes pass. For something
    /// standing against a wall that can be in the room behind it. For floor the
    /// robot would fit on, furniture can leave too tight a gap in between.
    private func isCutOffFromItsSquare(_ target: HomePoint) -> Bool {
        guard let square = nearestPassable(to: target, in: passableCells()).map(center(of:)) else { return false }
        return isWallBetween(target, square) || (!isBlocked(at: target) && !isOpenRun(from: square, to: target))
    }

    /// The route to the middle of the square nearest `target` that a route from
    /// the robot reaches, for a target `route(to:)` finds no way to or would
    /// end cut off from. Squares in the target's own room come first, and
    /// any other only when none there can be reached. Nil when the robot cannot
    /// get to the spot in front of its dock either.
    private func routeToReachableFloor(near target: HomePoint) -> [HomePoint]? {
        let passable = passableCells()
        // In a gap too tight for routes, the square nearest the robot can lie
        // on the far side of a wall, and no route from there is the robot's.
        guard let start = nearestPassable(to: robotPosition, in: passable),
              isClearLine(from: robotPosition, to: center(of: start)),
              let dockSquare = nearestPassable(to: plan.dockApproach, in: passable) else { return nil }
        let reachable = cellsJoined(to: start, passable: passable)
        guard reachable[dockSquare.row * columns + dockSquare.column] else { return nil }

        var goal: FloorCell?
        if let room = plan.room(containing: target) {
            var inRoom = reachable
            for row in 0..<rows {
                for column in 0..<columns
                where !room.frame.contains(center(of: FloorCell(column: column, row: row))) {
                    inRoom[row * columns + column] = false
                }
            }
            goal = nearestPassable(to: target, in: inRoom)
        }
        return (goal ?? nearestPassable(to: target, in: reachable)).flatMap { route(to: center(of: $0)) }
    }

    /// Which cells a route starting on `start` can get to. Steps along the
    /// rows and columns are enough to find them all, because a route steps
    /// diagonally only where both squares beside the step are open.
    private func cellsJoined(to start: FloorCell, passable: [Bool]) -> [Bool] {
        var joined = [Bool](repeating: false, count: columns * rows)
        joined[start.row * columns + start.column] = true
        var frontier = [start]
        while let cell = frontier.popLast() {
            for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let next = FloorCell(column: cell.column + dx, row: cell.row + dy)
                guard next.column >= 0, next.column < columns, next.row >= 0, next.row < rows else { continue }
                let index = next.row * columns + next.column
                guard passable[index], !joined[index] else { continue }
                joined[index] = true
                frontier.append(next)
            }
        }
        return joined
    }

    /// Whether the robot could drive the straight line from `a` to `b` without
    /// touching anything, a waiting parcel included.
    private func isOpenRun(from a: HomePoint, to b: HomePoint) -> Bool {
        let parcelWaits = parcelSpot != nil
        let steps = max(1, Int((a.distance(to: b) / Self.maxStep).rounded(.up)))
        return (0...steps).allSatisfy { i in
            collisionNormal(at: a + (b - a) * (Double(i) / Double(steps)), parcelIsSolid: parcelWaits) == nil
        }
    }

    /// Which cells a route may pass. A waiting parcel blocks its cells even
    /// while it is not solid yet, as it will be once the robot is off it.
    private func passableCells() -> [Bool] {
        let parcelWaits = parcelSpot != nil
        var passable = [Bool](repeating: false, count: columns * rows)
        for row in 0..<rows {
            for column in 0..<columns {
                let spot = center(of: FloorCell(column: column, row: row))
                let hit = collisionNormal(at: spot, clearance: Self.routeClearance, parcelIsSolid: parcelWaits)
                passable[row * columns + column] = hit == nil
            }
        }
        return passable
    }

    private func nearestPassable(to point: HomePoint, in passable: [Bool]) -> FloorCell? {
        var best: FloorCell?
        var bestDistance = Double.infinity
        for row in 0..<rows {
            for column in 0..<columns where passable[row * columns + column] {
                let cell = FloorCell(column: column, row: row)
                let d = center(of: cell).distance(to: point)
                if d < bestDistance { best = cell; bestDistance = d }
            }
        }
        return best
    }

    /// A* over the grid, moving in eight directions. A diagonal step is only
    /// taken when both squares beside it are open, so routes never cut a
    /// furniture corner.
    private func shortestPath(from start: FloorCell, to goal: FloorCell, passable: [Bool]) -> [FloorCell]? {
        func index(_ c: FloorCell) -> Int { c.row * columns + c.column }
        func open(_ column: Int, _ row: Int) -> Bool {
            column >= 0 && column < columns && row >= 0 && row < rows && passable[row * columns + column]
        }
        func estimate(_ c: FloorCell) -> Double {
            let dx = Double(abs(c.column - goal.column))
            let dy = Double(abs(c.row - goal.row))
            return max(dx, dy) + (2.0.squareRoot() - 1) * min(dx, dy)
        }

        var cost = [Double](repeating: .infinity, count: columns * rows)
        var cameFrom = [Int](repeating: -1, count: columns * rows)
        var closed = [Bool](repeating: false, count: columns * rows)
        var frontier: [(cell: FloorCell, priority: Double)] = [(start, estimate(start))]
        cost[index(start)] = 0

        while !frontier.isEmpty {
            let bestIndex = frontier.indices.min { frontier[$0].priority < frontier[$1].priority }!
            let current = frontier.remove(at: bestIndex).cell
            let currentIndex = index(current)
            if closed[currentIndex] { continue }
            closed[currentIndex] = true

            if current == goal {
                var path = [goal]
                var i = currentIndex
                while cameFrom[i] >= 0 {
                    i = cameFrom[i]
                    path.append(FloorCell(column: i % columns, row: i / columns))
                }
                return path.reversed()
            }

            for dy in -1...1 {
                for dx in -1...1 where dx != 0 || dy != 0 {
                    let column = current.column + dx
                    let row = current.row + dy
                    guard open(column, row) else { continue }
                    if dx != 0 && dy != 0 && !(open(current.column + dx, current.row) && open(current.column, current.row + dy)) {
                        continue
                    }
                    let next = FloorCell(column: column, row: row)
                    let nextIndex = index(next)
                    let newCost = cost[currentIndex] + (dx != 0 && dy != 0 ? 2.0.squareRoot() : 1)
                    if newCost < cost[nextIndex] {
                        cost[nextIndex] = newCost
                        cameFrom[nextIndex] = currentIndex
                        frontier.append((next, newCost + estimate(next)))
                    }
                }
            }
        }
        return nil
    }

    /// Drops the points in the middle of straight runs, keeping the corners.
    private func simplified(_ points: [HomePoint]) -> [HomePoint] {
        guard points.count > 2 else { return points }
        var kept = [points[0]]
        for i in 1..<(points.count - 1) {
            let before = points[i] - kept[kept.count - 1]
            let after = points[i + 1] - points[i]
            let cross = before.x * after.y - before.y * after.x
            if abs(cross) > 1e-9 { kept.append(points[i]) }
        }
        kept.append(points[points.count - 1])
        return kept
    }
}
