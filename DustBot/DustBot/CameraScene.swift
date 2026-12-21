//
//  CameraScene.swift
//  DustBot
//

import Foundation

/// A point or a size in the Camera view's 3D scene, in home points.
///
/// One home point is one centimetre. Scene x is the map's x, scene z is the
/// map's y, and y points up from the floor at height 0. With y up, this keeps
/// the scene right-handed and unmirrored: looking down on it from above, it
/// lies exactly as the Map view draws it.
struct ScenePoint: Equatable {
    var x: Double
    var y: Double
    var z: Double

    /// The scene point above `point` on the map, `height` above the floor.
    init(_ point: HomePoint, height: Double) {
        self.init(x: point.x, y: height, z: point.y)
    }

    init(x: Double, y: Double, z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }

    /// The map point directly beneath this one.
    var onMap: HomePoint { HomePoint(x: x, y: z) }

    func cross(_ other: ScenePoint) -> ScenePoint {
        ScenePoint(x: y * other.z - z * other.y, y: z * other.x - x * other.z, z: x * other.y - y * other.x)
    }

    static let up = ScenePoint(x: 0, y: 1, z: 0)
}

/// A colour in the scene, each channel from 0 to 1.
struct SceneColour: Hashable {
    let red: Double
    let green: Double
    let blue: Double

    /// A colour written as 0xRRGGBB, as the Map view writes its colours.
    init(hex: UInt32) {
        red = Double((hex >> 16) & 0xFF) / 255
        green = Double((hex >> 8) & 0xFF) / 255
        blue = Double(hex & 0xFF) / 255
    }
}

/// One simple shape in the scene.
struct SceneSolid: Equatable {
    enum Kind: Equatable {
        case floor(RoomKind)
        case rug
        /// A stretch of wall, or the wall above a doorway.
        case wall
        case skirting
        /// The panel of a closed door, filling a doorway.
        case door
        /// The frame around a closed door.
        case doorFrame
        case furniture(FurnitureKind)
        case dock
        case crumb
        /// The reward parcel waiting beside the dock: its box, lid and tape.
        case parcel
        /// The soft teal glow on the floor under the waiting parcel, drawn
        /// see-through.
        case parcelGlow
    }

    enum Shape: Equatable {
        case box
        /// Upright, round across x and z.
        case cylinder
        /// Stretched to fill `size`, so it may be an egg rather than a ball.
        case sphere
    }

    let kind: Kind
    let shape: Shape
    let centre: ScenePoint
    /// The extent along the solid's own x, its height, and its extent along
    /// its own z.
    let size: ScenePoint
    /// The map angle the solid's own x points along, in radians from the
    /// map's +x axis, turning the same way as `HomeWorld.heading`.
    let yaw: Double
    let colour: SceneColour

    var bottom: Double { centre.y - size.y / 2 }
    var top: Double { centre.y + size.y / 2 }

    /// How far `point` on the map is from the rectangle this solid covers on
    /// the floor, 0 when it is on or inside it. Round shapes count as the
    /// rectangle around them.
    func floorDistance(to point: HomePoint) -> Double {
        let offset = point - centre.onMap
        let along = abs(offset.dot(HomePoint(angle: yaw))) - size.x / 2
        let across = abs(offset.dot(HomePoint(angle: yaw + .pi / 2))) - size.z / 2
        return HomePoint(x: max(along, 0), y: max(across, 0)).length
    }

    /// The four corners of the rectangle this solid covers on the floor.
    var floorCorners: [HomePoint] {
        let along = HomePoint(angle: yaw) * (size.x / 2)
        let across = HomePoint(angle: yaw + .pi / 2) * (size.z / 2)
        let c = centre.onMap
        return [c + along + across, c + along - across, c - along - across, c - along + across]
    }
}

/// The crumbs drawn for one piece of mess, removed together once the robot
/// cleans it.
struct CrumbCluster: Equatable {
    let messID: Int
    let crumbs: [SceneSolid]
}

/// How a crumb cluster is moved and shrunk while its mess slides into the
/// robot: every crumb is scaled by `scale` toward the floor at the mess's
/// spot, and that spot is carried to where the pick-up is now.
struct ClusterPlacement: Equatable {
    /// Added after scaling, on the floor.
    let offset: ScenePoint
    let scale: Double

    /// Where a crumb drawn at `point` goes.
    func place(_ point: ScenePoint) -> ScenePoint {
        ScenePoint(x: offset.x + point.x * scale, y: offset.y + point.y * scale, z: offset.z + point.z * scale)
    }
}

/// Where the robot's camera is and which way it looks.
struct CameraPose: Equatable {
    let position: ScenePoint
    /// Straight ahead, level with the floor.
    let forward: ScenePoint
    /// To the robot's right, level with the floor.
    let right: ScenePoint
}

/// The Camera view's 3D home, described without drawing it: the solids built
/// from a `FloorPlan` and the camera built from the robot's position and
/// heading. `CameraView` turns this description into a scene.
enum CameraScene {

    // MARK: - The camera

    /// How high the camera sits above the floor.
    static let cameraHeight = 15.0
    /// How wide the view is, side to side, in degrees.
    static let horizontalFieldOfView = 78.0
    /// Nothing closer than this is drawn. The robot's centre gets within
    /// `HomeWorld.robotRadius` of a wall, so this stays well inside that.
    static let nearDistance = 3.0
    /// Nothing farther than this is drawn: more than the length of the home.
    static let farDistance = 2000.0

    /// How far the corners of the nearest drawn slice reach from the camera
    /// on a screen at most twice as wide as it is tall. Anything closer than
    /// this could be cut open on screen.
    static var nearReach: Double {
        let spread = tan(horizontalFieldOfView * .pi / 360)
        return nearDistance * (1 + 2 * spread * spread).squareRoot()
    }

    /// The camera on the robot at `robot`, facing `heading`.
    static func cameraPose(robot: HomePoint, heading: Double) -> CameraPose {
        let ahead = HomePoint(angle: heading)
        // The map's y points down, so turning clockwise on screen takes
        // (x, y) to (-y, x).
        let right = HomePoint(x: -ahead.y, y: ahead.x)
        return CameraPose(
            position: ScenePoint(robot, height: cameraHeight),
            forward: ScenePoint(ahead, height: 0),
            right: ScenePoint(right, height: 0)
        )
    }

    /// The fastest the camera swings to follow the robot's heading, in
    /// radians per second: about 300° a second.
    static let swingRate = 300 * Double.pi / 180

    /// The way the camera looks after `elapsed` seconds of swinging from
    /// `shown` toward `target`, both in radians: by the shortest way round,
    /// never faster than `swingRate`, and exactly `target` once it is reached.
    static func swung(from shown: Double, toward target: Double, elapsed: Double) -> Double {
        let gap = remainder(target - shown, 2 * Double.pi)
        let reach = swingRate * max(elapsed, 0)
        guard abs(gap) > reach else { return target }
        return shown + (gap > 0 ? reach : -reach)
    }

    /// The top-to-bottom field of view, in degrees, that gives the set width
    /// of view on a screen `aspect` times as wide as it is tall.
    static func verticalFieldOfView(aspect: Double) -> Double {
        guard aspect > 0 else { return horizontalFieldOfView }
        let halfWidth = tan(horizontalFieldOfView * .pi / 360)
        return 2 * atan(halfWidth / aspect) * 180 / .pi
    }

    // MARK: - Sizes

    static let wallHeight = 250.0
    static let wallThickness = 9.0
    /// Where the wall continues above a doorway.
    static let doorwayHeight = 200.0
    static let skirtingHeight = 8.0
    /// How wide the frame around a closed door is, at the sides and the top.
    static let doorFrameWidth = 6.0
    /// How thick a closed door's panel is.
    static let doorThickness = 4.0
    /// How far the skirting board stands out from the wall.
    static let skirtingDepth = 1.0

    // MARK: - Colours

    private enum Colours {
        static let wall = SceneColour(hex: 0xE6E3DE)
        static let skirting = SceneColour(hex: 0xF7F6F3)
        static let livingRoomFloor = SceneColour(hex: 0xCDAA7D)
        static let kitchenFloor = SceneColour(hex: 0xECEBE8)
        static let bedroomFloor = SceneColour(hex: 0xD8D4CC)
        static let rug = SceneColour(hex: 0xBFB5A7)
        static let sofaFrame = SceneColour(hex: 0x7B828A)
        static let fabric = SceneColour(hex: 0x9AA1A9)
        static let tableTop = SceneColour(hex: 0xC8A67A)
        static let tableLeg = SceneColour(hex: 0xB8946A)
        static let pot = SceneColour(hex: 0xCECAC2)
        static let leaves = SceneColour(hex: 0x3F7D52)
        static let youngLeaves = SceneColour(hex: 0x52976A)
        static let counter = SceneColour(hex: 0xE9EBEE)
        static let bedBase = SceneColour(hex: 0x868D95)
        static let mattress = SceneColour(hex: 0xFAFBFC)
        static let pillow = SceneColour(hex: 0xF1F5F8)
        static let door = SceneColour(hex: 0xD9BC8C)
        static let doorFrame = SceneColour(hex: 0x9A7651)
        static let dock = SceneColour(hex: 0x1E2227)
        static let dockTop = SceneColour(hex: 0xFFFFFF)
        static let crumb = SceneColour(hex: 0x5B4634)
        static let cardboard = SceneColour(hex: ParcelColours.cardboardTop)
        static let lid = SceneColour(hex: ParcelColours.flapTop)
        static let tape = SceneColour(hex: ParcelColours.tape)
        static let glow = SceneColour(hex: Palette.accentTealHex)
    }

    // MARK: - The home

    /// Every fixed solid in the home: floors, the rug, walls with their
    /// doorways, the doors of closed rooms, skirting, furniture and the dock.
    static func solids(for plan: FloorPlan) -> [SceneSolid] {
        floors(for: plan) + walls(for: plan) + plan.closedDoorways.flatMap { door(in: $0.span) }
            + plan.furniture.flatMap { furniture($0) } + dock(for: plan)
    }

    /// The gaps in the walls, each as the stretch of wall line left open.
    /// A doorway is a gap between two walls on the same straight line.
    static func doorways(in plan: FloorPlan) -> [HomeWall] {
        var lines: [WallLine: [(from: Double, to: Double)]] = [:]
        for wall in plan.walls {
            guard let line = WallLine(wall) else { continue }
            let a = line.position(of: wall.start)
            let b = line.position(of: wall.end)
            lines[line, default: []].append((min(a, b), max(a, b)))
        }
        var gaps: [HomeWall] = []
        for (line, spans) in lines {
            let sorted = spans.sorted { $0.from < $1.from }
            var reached = sorted[0].to
            for span in sorted.dropFirst() {
                if span.from > reached + 1e-6 {
                    gaps.append(HomeWall(start: line.point(at: reached), end: line.point(at: span.from)))
                }
                reached = max(reached, span.to)
            }
        }
        return gaps.sorted { ($0.start.x, $0.start.y) < ($1.start.x, $1.start.y) }
    }

    /// One crumb cluster for each piece of mess still on the floor.
    static func crumbClusters(for messes: [Mess]) -> [CrumbCluster] {
        messes.map { mess in
            // A small scatter, turned and sized a little differently for each
            // piece so no two clusters look stamped out.
            let turn = Double(mess.id) * 1.3
            let scale = 1 + Double(mess.id % 3) * 0.2
            let pattern: [(x: Double, y: Double, radius: Double)] = [
                (0, 0, 1.8), (3.4, 1.2, 1.4), (-2.6, 2.4, 1.2), (1.2, -3.2, 1.5), (-3.0, -1.6, 1.0),
            ]
            let crumbs = pattern.map { spot -> SceneSolid in
                let offset = HomePoint(x: spot.x * cos(turn) - spot.y * sin(turn),
                                       y: spot.x * sin(turn) + spot.y * cos(turn)) * scale
                let diameter = 2 * spot.radius * scale
                return SceneSolid(
                    kind: .crumb, shape: .sphere,
                    centre: ScenePoint(mess.position + offset, height: diameter * 0.3),
                    size: ScenePoint(x: diameter, y: diameter * 0.6, z: diameter),
                    yaw: 0, colour: Colours.crumb
                )
            }
            return CrumbCluster(messID: mess.id, crumbs: crumbs)
        }
    }

    /// How to move and shrink the crumbs of the mess in `flight` so they
    /// follow it into the robot.
    static func clusterPlacement(for flight: PickUpFlight) -> ClusterPlacement {
        let from = flight.mess.position
        return ClusterPlacement(offset: ScenePoint(flight.position - from * flight.scale, height: 0), scale: flight.scale)
    }

    // MARK: - The waiting parcel

    /// How wide the waiting parcel is, each way across the floor.
    static let parcelSide = 30.0
    /// How tall its box is, lid included.
    static let parcelHeight = 24.0
    /// How wide the teal glow under it is.
    static let parcelGlowDiameter = 54.0

    /// The reward parcel waiting at `spot`, or nothing when `spot` is nil
    /// because mess remains: Home again's cardboard box with a paler lid and
    /// a strip of tape over the top and down two sides, standing on a soft
    /// teal glow. Every solid is placed relative to `spot` on the floor, so
    /// the whole parcel can pop in by scaling about that point.
    static func parcel(at spot: HomePoint?) -> [SceneSolid] {
        guard let spot else { return [] }
        let side = parcelSide
        let lid = 2.0
        let body = parcelHeight - lid
        let tapeWidth = side * 0.15
        let tapeThickness = 0.4
        let tapeDrop = body * 0.45
        func part(_ kind: SceneSolid.Kind, _ shape: SceneSolid.Shape, offset: HomePoint, width: Double, depth: Double,
                  from bottom: Double, to top: Double, _ colour: SceneColour) -> SceneSolid {
            solid(kind, shape, spot + offset, width: width, depth: depth, from: bottom, to: top, colour)
        }
        let edge = side / 2 + tapeThickness / 2
        return [
            part(.parcelGlow, .cylinder, offset: .zero, width: parcelGlowDiameter, depth: parcelGlowDiameter,
                 from: 0.05, to: 0.35, Colours.glow),
            part(.parcel, .box, offset: .zero, width: side, depth: side, from: 0, to: body, Colours.cardboard),
            part(.parcel, .box, offset: .zero, width: side + 1, depth: side + 1, from: body, to: parcelHeight, Colours.lid),
            // The tape across the lid and down the two sides it runs to.
            part(.parcel, .box, offset: .zero, width: side + 1 + 2 * tapeThickness, depth: tapeWidth,
                 from: parcelHeight, to: parcelHeight + tapeThickness, Colours.tape),
            part(.parcel, .box, offset: HomePoint(x: -edge - 0.5, y: 0), width: tapeThickness, depth: tapeWidth,
                 from: body - tapeDrop, to: parcelHeight, Colours.tape),
            part(.parcel, .box, offset: HomePoint(x: edge + 0.5, y: 0), width: tapeThickness, depth: tapeWidth,
                 from: body - tapeDrop, to: parcelHeight, Colours.tape),
        ]
    }

    // MARK: Floors

    /// The rug in front of the sofa, where the Map view draws it.
    private static func rug(in livingRoom: HomeRect) -> HomeRect {
        HomeRect(x: livingRoom.minX + 36, y: livingRoom.minY + 90, width: 180, height: 104)
    }

    private static func floors(for plan: FloorPlan) -> [SceneSolid] {
        var solids: [SceneSolid] = []
        for room in plan.rooms {
            let colour: SceneColour
            switch room.kind {
            case .livingRoom: colour = Colours.livingRoomFloor
            case .kitchen: colour = Colours.kitchenFloor
            case .bedroom: colour = Colours.bedroomFloor
            }
            solids.append(block(.floor(room.kind), room.frame, from: -1, to: 0, colour))
            if room.kind == .livingRoom {
                solids.append(block(.rug, rug(in: room.frame), from: 0, to: 0.6, Colours.rug))
            }
        }
        return solids
    }

    // MARK: Walls

    private static func walls(for plan: FloorPlan) -> [SceneSolid] {
        let doorways = doorways(in: plan)
        let doorEnds = doorways.flatMap { [$0.start, $0.end] }
        func isDoorEnd(_ point: HomePoint) -> Bool {
            doorEnds.contains { $0.distance(to: point) < 1e-6 }
        }

        var solids: [SceneSolid] = []
        for wall in plan.walls {
            let along = wall.end - wall.start
            let length = along.length
            guard length > 0 else { continue }
            let direction = along * (1 / length)
            // Ends that meet another wall reach to its middle so corners close
            // up; ends at a doorway stop exactly at the opening.
            let start = isDoorEnd(wall.start) ? wall.start : wall.start - direction * (wallThickness / 2)
            let end = isDoorEnd(wall.end) ? wall.end : wall.end + direction * (wallThickness / 2)
            let middle = (start + end) * 0.5
            let span = end.distance(to: start)
            solids.append(SceneSolid(
                kind: .wall, shape: .box,
                centre: ScenePoint(middle, height: wallHeight / 2),
                size: ScenePoint(x: span, y: wallHeight, z: wallThickness),
                yaw: direction.angle, colour: Colours.wall
            ))
            solids.append(SceneSolid(
                kind: .skirting, shape: .box,
                centre: ScenePoint(middle, height: skirtingHeight / 2),
                size: ScenePoint(x: span, y: skirtingHeight, z: wallThickness + 2 * skirtingDepth),
                yaw: direction.angle, colour: Colours.skirting
            ))
        }
        for doorway in doorways {
            let middle = (doorway.start + doorway.end) * 0.5
            let height = wallHeight - doorwayHeight
            solids.append(SceneSolid(
                kind: .wall, shape: .box,
                centre: ScenePoint(middle, height: doorwayHeight + height / 2),
                size: ScenePoint(x: doorway.start.distance(to: doorway.end), y: height, z: wallThickness),
                yaw: (doorway.end - doorway.start).angle, colour: Colours.wall
            ))
        }
        return solids
    }

    // MARK: Doors

    /// A closed door filling `doorway` up to `doorwayHeight`: a light oak
    /// panel inside a darker frame, the frame standing a little proud of the
    /// wall on both sides.
    private static func door(in doorway: HomeWall) -> [SceneSolid] {
        let along = doorway.end - doorway.start
        let width = along.length
        guard width > 2 * doorFrameWidth else { return [] }
        let direction = along * (1 / width)
        let yaw = direction.angle
        let frameDepth = wallThickness + 2
        let middle = (doorway.start + doorway.end) * 0.5

        func piece(_ kind: SceneSolid.Kind, at centre: HomePoint, length: Double, depth: Double,
                   from bottom: Double, to top: Double, _ colour: SceneColour) -> SceneSolid {
            SceneSolid(kind: kind, shape: .box, centre: ScenePoint(centre, height: (bottom + top) / 2),
                       size: ScenePoint(x: length, y: top - bottom, z: depth), yaw: yaw, colour: colour)
        }

        let jambOffset = width / 2 - doorFrameWidth / 2
        return [
            piece(.doorFrame, at: middle - direction * jambOffset, length: doorFrameWidth, depth: frameDepth,
                  from: 0, to: doorwayHeight, Colours.doorFrame),
            piece(.doorFrame, at: middle + direction * jambOffset, length: doorFrameWidth, depth: frameDepth,
                  from: 0, to: doorwayHeight, Colours.doorFrame),
            piece(.doorFrame, at: middle, length: width, depth: frameDepth,
                  from: doorwayHeight - doorFrameWidth, to: doorwayHeight, Colours.doorFrame),
            piece(.door, at: middle, length: width - 2 * doorFrameWidth, depth: doorThickness,
                  from: 0, to: doorwayHeight - doorFrameWidth, Colours.door),
        ]
    }

    // MARK: Furniture

    /// A few simple solids for `piece`, all inside its footprint. Pieces with
    /// a back or a head have it on the footprint's top edge on the map, as
    /// the Map view draws them.
    private static func furniture(_ piece: Furniture) -> [SceneSolid] {
        let f = piece.footprint
        let kind = SceneSolid.Kind.furniture(piece.kind)
        switch piece.kind {
        case .sofa:
            let arm = 14.0, back = 16.0
            return [
                block(kind, HomeRect(x: f.minX, y: f.minY, width: f.width, height: back), from: 0, to: 80, Colours.sofaFrame),
                block(kind, HomeRect(x: f.minX, y: f.minY, width: arm, height: f.height), from: 0, to: 58, Colours.sofaFrame),
                block(kind, HomeRect(x: f.maxX - arm, y: f.minY, width: arm, height: f.height), from: 0, to: 58, Colours.sofaFrame),
                block(kind, HomeRect(x: f.minX + arm, y: f.minY + back, width: f.width - 2 * arm, height: f.height - back),
                      from: 0, to: 42, Colours.fabric),
            ]
        case .coffeeTable:
            return table(kind, f, height: 40, round: false)
        case .kitchenTable:
            return table(kind, f, height: 74, round: true)
        case .plant:
            let side = min(f.width, f.height)
            let pot = side * 0.7, potHeight = 28.0
            let leaves = side, leavesHeight = 40.0
            let sprout = side * 0.6, sproutHeight = 28.0
            return [
                solid(kind, .cylinder, f.center, width: pot, depth: pot, from: 0, to: potHeight, Colours.pot),
                solid(kind, .sphere, f.center, width: leaves, depth: leaves,
                      from: potHeight - 6, to: potHeight - 6 + leavesHeight, Colours.leaves),
                solid(kind, .sphere, f.center, width: sprout, depth: sprout,
                      from: potHeight + 22, to: potHeight + 22 + sproutHeight, Colours.youngLeaves),
            ]
        case .kitchenCounter:
            return [block(kind, f, from: 0, to: 90, Colours.counter)]
        case .bed:
            let mattress = HomeRect(x: f.minX + 2, y: f.minY + 2, width: f.width - 4, height: f.height - 4)
            let pillow = HomeRect(x: f.minX + 20, y: f.minY + 9, width: f.width - 40, height: 26)
            return [
                block(kind, f, from: 0, to: 22, Colours.bedBase),
                block(kind, mattress, from: 22, to: 46, Colours.mattress),
                block(kind, pillow, from: 46, to: 56, Colours.pillow),
            ]
        }
    }

    /// A top `height` up on four legs, open underneath. A round top keeps its
    /// legs inside its circle.
    private static func table(_ kind: SceneSolid.Kind, _ f: HomeRect, height: Double, round: Bool) -> [SceneSolid] {
        let topThickness = 4.0, leg = 4.0
        let reach = round
            ? HomePoint(x: f.width * 0.27, y: f.height * 0.27)
            : HomePoint(x: f.width / 2 - leg / 2 - 3, y: f.height / 2 - leg / 2 - 3)
        var solids = [solid(kind, round ? .cylinder : .box, f.center, width: f.width, depth: f.height,
                            from: height - topThickness, to: height, Colours.tableTop)]
        for (sx, sy) in [(-1.0, -1.0), (1, -1), (1, 1), (-1, 1)] {
            let spot = f.center + HomePoint(x: sx * reach.x, y: sy * reach.y)
            solids.append(solid(kind, .box, spot, width: leg, depth: leg, from: 0, to: height - topThickness, Colours.tableLeg))
        }
        return solids
    }

    // MARK: The dock

    /// A low graphite block with a white top, set just behind where the robot
    /// parks as the Map view draws it, so the robot sits over its front.
    private static func dock(for plan: FloorPlan) -> [SceneSolid] {
        let centre = plan.dockPosition - HomePoint(angle: plan.dockHeading) * 5
        let length = 22.0, width = 46.0, body = 8.0, top = 1.0
        return [
            SceneSolid(kind: .dock, shape: .box, centre: ScenePoint(centre, height: body / 2),
                       size: ScenePoint(x: length, y: body, z: width), yaw: plan.dockHeading, colour: Colours.dock),
            SceneSolid(kind: .dock, shape: .box, centre: ScenePoint(centre, height: body + top / 2),
                       size: ScenePoint(x: length, y: top, z: width), yaw: plan.dockHeading, colour: Colours.dockTop),
        ]
    }

    // MARK: Helpers

    /// An upright box filling `rect` on the floor between two heights.
    private static func block(_ kind: SceneSolid.Kind, _ rect: HomeRect, from bottom: Double, to top: Double,
                              _ colour: SceneColour) -> SceneSolid {
        solid(kind, .box, rect.center, width: rect.width, depth: rect.height, from: bottom, to: top, colour)
    }

    private static func solid(_ kind: SceneSolid.Kind, _ shape: SceneSolid.Shape, _ centre: HomePoint,
                              width: Double, depth: Double, from bottom: Double, to top: Double,
                              _ colour: SceneColour) -> SceneSolid {
        SceneSolid(kind: kind, shape: shape, centre: ScenePoint(centre, height: (bottom + top) / 2),
                   size: ScenePoint(x: width, y: top - bottom, z: depth), yaw: 0, colour: colour)
    }
}

/// The infinite straight line a wall lies on, so walls on the same line can
/// be found together.
private struct WallLine: Hashable {
    /// The line's direction, rounded so walls drawn either way round match.
    private let directionX: Double
    private let directionY: Double
    /// How far the line passes from the origin, rounded.
    private let offset: Double

    init?(_ wall: HomeWall) {
        let along = wall.end - wall.start
        let length = along.length
        guard length > 0 else { return nil }
        var direction = along * (1 / length)
        if direction.x < -1e-9 || (abs(direction.x) <= 1e-9 && direction.y < 0) {
            direction = direction * -1
        }
        directionX = (direction.x * 1e6).rounded() / 1e6
        directionY = (direction.y * 1e6).rounded() / 1e6
        offset = ((direction.x * wall.start.y - direction.y * wall.start.x) * 1e3).rounded() / 1e3
    }

    private var direction: HomePoint { HomePoint(x: directionX, y: directionY) }
    private var normal: HomePoint { HomePoint(x: -directionY, y: directionX) }

    /// How far along the line `point` lies.
    func position(of point: HomePoint) -> Double { point.dot(direction) }

    /// The point `position` along the line.
    func point(at position: Double) -> HomePoint { direction * position + normal * offset }
}
