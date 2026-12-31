//
//  CameraScene.swift
//  DustBot
//

import CoreGraphics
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
        /// The yellow line painted on the warehouse floor a little in from
        /// the walls.
        case floorLine
        /// A stretch of wall, or the wall above a doorway.
        case wall
        case skirting
        /// The panel of a closed door, filling a doorway, and the slats of a
        /// roller door.
        case door
        /// The frame around a closed door, or a roller door's side guides and
        /// the box it rolls up into.
        case doorFrame
        case furniture(FurnitureKind)
        /// The self-emptying dock: its charging pad, and the tower behind it
        /// with its opening and legs.
        case dock
        /// The teal light on the front of the dock's tower, lit from within.
        case dockLight
        case crumb
        /// A sticky spill's puddle and the lighter sheen on it, drawn glossy.
        case spill
        /// One of the two bars of a print left by sticky wheels, drawn glossy.
        case wheelPrint
        /// A stretch of floor left wet by a mopping robot, drawn glossy and
        /// see-through.
        case wetShine
        /// The reward parcel waiting beside the dock: its box, lid and tape.
        case parcel
        /// The soft teal glow on the floor under the waiting parcel, drawn
        /// see-through.
        case parcelGlow
        /// The soft teal glow on the floor under the dock while the way home
        /// is shown, drawn see-through.
        case dockGlow
        /// One faint teal dot of the trail home, lying on the floor, drawn
        /// see-through.
        case trailDot
        /// A part of the robot's own body, seen only from behind it.
        case robotBody
        /// The small teal light at the robot's front.
        case robotLight
    }

    enum Shape: Equatable {
        case box
        /// Upright, round across x and z.
        case cylinder
        /// Stretched to fill `size`, so it may be an egg rather than a ball.
        case sphere
        /// A cylinder on its side, with its axle level and across, along the
        /// solid's own z. Its `size` is its diameter, its height, which is the
        /// same, and its width.
        case wheel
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
    /// How strongly a `wetShine` covers what is under it, from 0 to 1. Every
    /// other solid leaves it at 1.
    var opacity = 1.0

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

/// The solids drawn for one piece of mess, removed together once the robot
/// cleans it: a scatter of crumbs, a spill's puddle or a print's two bars.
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

/// Where the camera is and which way it looks.
struct CameraPose: Equatable {
    let position: ScenePoint
    /// Straight ahead: level with the floor from the robot's own eye, and
    /// tilted down toward the robot from anywhere else.
    let forward: ScenePoint
    /// To the robot's right, always level with the floor.
    let right: ScenePoint

    /// The top of the picture, square to the other two.
    var up: ScenePoint { right.cross(forward) }
}

/// The Camera view's 3D home, described without drawing it: the solids built
/// from a `FloorPlan`, the robot's own body, and the camera built from the
/// robot's position and heading: in its eye, following behind it, or watching
/// it from a corner of the room.
/// `CameraView` turns this description into a scene.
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
        pose(robot: robot, heading: heading, back: 0, height: cameraHeight, tilt: 0)
    }

    /// The camera `back` behind the robot at `robot`, `height` above the
    /// floor, looking along `heading` and `tilt` radians down from level.
    private static func pose(robot: HomePoint, heading: Double, back: Double, height: Double, tilt: Double) -> CameraPose {
        let ahead = HomePoint(angle: heading)
        // The map's y points down, so turning clockwise on screen takes
        // (x, y) to (-y, x).
        let right = HomePoint(x: -ahead.y, y: ahead.x)
        return CameraPose(
            position: ScenePoint(robot - ahead * back, height: height),
            forward: ScenePoint(ahead * cos(tilt), height: -sin(tilt)),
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

    // MARK: - The follow camera

    /// How far behind the robot the follow camera sits when nothing is in the
    /// way there.
    static let followDistance = 90.0
    /// How high above the floor the follow camera is at that distance.
    static let followHeight = 84.0
    /// How far below the middle of the picture the robot sits, as an angle:
    /// low enough to leave room for the floor ahead of it.
    static let followAimAbove = 9 * Double.pi / 180
    /// How long the view takes to glide between the robot's eye and the
    /// follow camera.
    static let glideDuration: TimeInterval = 0.5

    /// How far behind the robot the camera may go for each point of room it
    /// has to spare on the way there. Something it only just passes already
    /// brings it in, so it glides in rather than jumping when the view swings
    /// past the end of a wall.
    private static let followEasing = 8.0

    /// How far behind the robot at `robot` the follow camera sits, looking
    /// along `heading`: `followDistance`, or less when a wall, a closed door
    /// or furniture is nearer than that. The whole way back from the robot is
    /// clear, with `nearReach` to spare on every side.
    static func followBack(robot: HomePoint, heading: Double, in plan: FloorPlan) -> Double {
        let walls = plan.walls + plan.closedDoorways.map(\.span)
        let wallReach = wallThickness / 2 + skirtingDepth + nearReach
        let behind = HomePoint(angle: heading) * -1
        var back = 0.0
        var limit = followDistance
        // Each step goes as far as the nearest thing in any direction allows,
        // so it can never pass through one.
        for _ in 0..<100 where back < limit {
            let spot = robot + behind * back
            let toWall = walls.map { $0.closestPoint(to: spot).distance(to: spot) }.min() ?? .infinity
            let toFurniture = plan.furniture.map { $0.footprint.closestPoint(to: spot).distance(to: spot) }.min() ?? .infinity
            let room = min(toWall - wallReach, toFurniture - nearReach)
            guard room > 0.01 else { return back }
            limit = min(limit, back + room * followEasing)
            back += room
        }
        return min(back, limit)
    }

    /// How far apart the ways looked along are when finding the least
    /// `followBack` of a turn.
    private static let turnLookSpacing = 5 * Double.pi / 180

    /// The least `followBack` on the way round from looking along `shown` to
    /// looking along `target`, by the shortest way.
    static func leastFollowBack(robot: HomePoint, turningFrom shown: Double, to target: Double,
                                in plan: FloorPlan) -> Double {
        let gap = remainder(target - shown, 2 * Double.pi)
        let looks = Int((abs(gap) / turnLookSpacing).rounded(.up))
        return (0...looks).map { look in
            let share = looks > 0 ? Double(look) / Double(looks) : 0
            return followBack(robot: robot, heading: shown + gap * share, in: plan)
        }.min() ?? 0
    }

    /// The camera `glide` of the way from the eye of the robot at `robot`, at
    /// 0, to the follow camera behind it, at 1, both looking along `heading`.
    ///
    /// The follow camera keeps its distance from the robot in all: brought in
    /// by something behind it, it rises, and looks down more steeply to keep
    /// the robot in the same place in the picture. `back` is how far behind
    /// the robot it sits, or nil for as far as `followBack` allows.
    static func cameraPose(robot: HomePoint, heading: Double, glide: Double, back: Double? = nil,
                           in plan: FloorPlan) -> CameraPose {
        guard glide > 0 else { return cameraPose(robot: robot, heading: heading) }
        let back = back ?? followBack(robot: robot, heading: heading, in: plan)
        let height = (followDistance * followDistance + followHeight * followHeight - back * back).squareRoot()
        let tilt = atan2(height, back) - followAimAbove
        // Slow at both ends.
        let progress = min(glide, 1)
        let eased = progress * progress * (3 - 2 * progress)
        return pose(robot: robot, heading: heading, back: back * eased,
                    height: cameraHeight + (height - cameraHeight) * eased, tilt: tilt * eased)
    }

    /// How far the view has glided, from 0 in the robot's eye to 1 behind it,
    /// `elapsed` seconds after it was at `glide`: out while `isFollowing` and
    /// back otherwise. With Reduce Motion on it is there at once.
    static func glided(from glide: Double, isFollowing: Bool, elapsed: TimeInterval, reduceMotion: Bool) -> Double {
        let target = isFollowing ? 1.0 : 0.0
        guard !reduceMotion else { return target }
        let reach = max(elapsed, 0) / glideDuration
        return isFollowing ? min(glide + reach, target) : max(glide - reach, target)
    }

    /// Whether the robot's body can be in the picture with the camera
    /// `cameraHeight` above the floor, when the highest point of the body is
    /// at `bodyTop`.
    ///
    /// The robot's eye looks out from inside a tall body, so that one stays
    /// hidden until the camera is `nearReach` clear above it and cannot cut it
    /// open. A body no taller than the sensor of the first three robots is
    /// under the eye already, and shows as soon as the camera leaves it.
    static func isBodyShown(reachingTo bodyTop: Double, cameraHeight: Double) -> Bool {
        bodyTop <= robotSensorTop || cameraHeight - bodyTop >= nearReach
    }

    // MARK: - The corner camera

    /// How high above the floor the corner camera is: near the top of the
    /// walls, so it sees over the furniture.
    static let cornerHeight = 230.0

    /// How far the corner camera stays from the middle of each of the two
    /// walls it sits between: `nearReach` clear of their skirting. A robot
    /// against both walls is still farther out than this, so it is never
    /// right underneath.
    static var cornerInset: Double { wallThickness / 2 + skirtingDepth + nearReach }

    /// The spot for a camera in the corner of `room` farthest from `robot`.
    static func farthestCorner(of room: HomeRoom, from robot: HomePoint) -> HomePoint {
        cornersFarthestFirst(of: room, from: robot)[0]
    }

    /// The spot for a camera in the farthest corner of `room` that sees the
    /// robot at `robot`, and still sees it at each of `points` it goes on to,
    /// or nil when none of the four does.
    static func farthestCornerSeeing(_ robot: HomePoint, goingOnTo points: [HomePoint] = [], in room: HomeRoom,
                                     of plan: FloorPlan) -> HomePoint? {
        cornersFarthestFirst(of: room, from: robot).first { corner in
            ([robot] + points).allSatisfy { isRobotSeen(at: $0, from: corner, in: plan) }
        }
    }

    /// The spots for a camera in the four corners of `room`, from the farthest
    /// from `robot` to the nearest.
    private static func cornersFarthestFirst(of room: HomeRoom, from robot: HomePoint) -> [HomePoint] {
        let frame = room.frame
        let left = frame.minX + cornerInset, right = frame.maxX - cornerInset
        let top = frame.minY + cornerInset, bottom = frame.maxY - cornerInset
        // The two directions are apart, so the farther side of each makes the
        // farthest corner and the nearer side of each the nearest.
        let (farX, nearX) = robot.x - left > right - robot.x ? (left, right) : (right, left)
        let (farY, nearY) = robot.y - top > bottom - robot.y ? (top, bottom) : (bottom, top)
        let between = [HomePoint(x: farX, y: nearY), HomePoint(x: nearX, y: farY)]
            .sorted { $0.distance(to: robot) > $1.distance(to: robot) }
        return [HomePoint(x: farX, y: farY)] + between + [HomePoint(x: nearX, y: nearY)]
    }

    /// Whether the corner camera at `corner` sees the top of a robot at
    /// `robot` over all the furniture in `plan`. Each piece counts as solid
    /// over its whole footprint, up to its `height(of:)`. Walls and doors are
    /// not looked at: a corner and a robot in the same room have none between
    /// them.
    static func isRobotSeen(at robot: HomePoint, from corner: HomePoint, in plan: FloorPlan) -> Bool {
        plan.furniture.allSatisfy { piece in
            // The line of sight only comes down on its way to the robot, so it
            // is lowest over a piece where it leaves it.
            guard let end = lastShare(of: corner, to: robot, over: piece.footprint) else { return true }
            return cornerHeight + (robotSensorTop - cornerHeight) * end >= height(of: piece.kind)
        }
    }

    /// How far along the straight line from `start`, at 0, to `end`, at 1, it
    /// is last over `rect`, or nil when it never is.
    private static func lastShare(of start: HomePoint, to end: HomePoint, over rect: HomeRect) -> Double? {
        let across = end - start
        var first = 0.0, last = 1.0
        for (from, step, low, high) in [(start.x, across.x, rect.minX, rect.maxX),
                                        (start.y, across.y, rect.minY, rect.maxY)] {
            guard step != 0 else {
                // It runs along the rectangle this way: beside it, or level
                // with it all the way.
                if from < low || from > high { return nil }
                continue
            }
            let shares = [(low - from) / step, (high - from) / step]
            first = max(first, min(shares[0], shares[1]))
            last = min(last, max(shares[0], shares[1]))
        }
        return first <= last ? last : nil
    }

    /// The camera high up at `corner`, turned to put the floor under `robot`
    /// in the middle of the picture.
    static func cornerPose(at corner: HomePoint, watching robot: HomePoint) -> CameraPose {
        let across = robot - corner
        return pose(robot: corner, heading: across.angle, back: 0, height: cornerHeight,
                    tilt: atan2(cornerHeight, across.length))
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
    /// How tall a sofa is, to the top of its back.
    static let sofaHeight = 80.0
    static let coffeeTableHeight = 40.0
    static let kitchenTableHeight = 74.0
    /// How tall a plant is, to the tip of its young leaves.
    static let plantHeight = 78.0
    static let kitchenCounterHeight = 90.0
    /// How tall a bed is, to the top of its pillow.
    static let bedHeight = 56.0
    /// How tall a pallet of boxes is, to the top of the taller box.
    static let palletOfBoxesHeight = 64.0
    static let crateStackHeight = 78.0
    static let barrelHeight = 88.0
    /// How tall a shelf unit is, to the top of its uprights.
    static let shelfUnitHeight = 150.0
    /// How tall a forklift is, to the top of its mast.
    static let forkliftHeight = 200.0
    /// How tall a parked car is, to the top of its roof.
    static let carHeight = 110.0
    /// How tall a stack of tyres is.
    static let tyreStackHeight = 70.0
    /// How tall a workbench is, to the top of its vice.
    static let workbenchHeight = 90.0
    /// How tall a workshop stool is.
    static let stoolHeight = 60.0
    /// How tall a tool chest is, to the top of its lid.
    static let toolChestHeight = 110.0
    /// How tall a saw table is, to the top of its blade.
    static let sawTableHeight = 85.0
    /// How tall the larger of the two bikes is, to the top of its handlebars.
    static let bikesHeight = 100.0
    /// How tall a lawnmower is, to the top of its handle.
    static let mowerHeight = 95.0
    /// How tall a stack of paint tins is, to the lid of the top one.
    static let paintTinsHeight = 60.0

    /// How tall a piece of furniture is, to its highest point.
    static func height(of kind: FurnitureKind) -> Double {
        switch kind {
        case .sofa: sofaHeight
        case .coffeeTable: coffeeTableHeight
        case .plant: plantHeight
        case .kitchenCounter: kitchenCounterHeight
        case .kitchenTable: kitchenTableHeight
        case .bed: bedHeight
        case .palletOfBoxes: palletOfBoxesHeight
        case .crateStack: crateStackHeight
        case .barrel: barrelHeight
        case .shelfUnit: shelfUnitHeight
        case .forklift: forkliftHeight
        case .car: carHeight
        case .tyreStack: tyreStackHeight
        case .workbench: workbenchHeight
        case .stool: stoolHeight
        case .toolChest: toolChestHeight
        case .sawTable: sawTableHeight
        case .bikes: bikesHeight
        case .mower: mowerHeight
        case .paintTins: paintTinsHeight
        }
    }

    // MARK: - Colours

    /// The brown of a crumb of mess as 0xRRGGBB, shared with the dust bin the
    /// crumbs end up in.
    static let crumbHex: UInt32 = 0x5B4634
    /// The muted honey of a sticky spill and the prints it leaves as
    /// 0xRRGGBB, and the lighter sheen on the puddle, in every view.
    static let spillHex: UInt32 = 0xBF8C3C
    static let spillSheenHex: UInt32 = 0xD9B26C
    /// The pale blue-white of a wet floor's shine.
    static let wetShineHex: UInt32 = 0xE3F1FA
    /// The dark steel of a shelf unit's uprights and the paler steel of its
    /// boards as 0xRRGGBB, in every view.
    static let shelfUprightHex: UInt32 = 0x566170
    static let shelfBoardHex: UInt32 = 0xA7AFB8
    /// The orange of a forklift's body and the deeper orange of its
    /// counterweight as 0xRRGGBB, then its wheels, its seat, its mast and its
    /// forks, in every view.
    static let forkliftBodyHex: UInt32 = 0xDE8438
    static let forkliftWeightHex: UInt32 = 0xBC6A28
    static let forkliftWheelHex: UInt32 = 0x1F2226
    static let forkliftSeatHex: UInt32 = 0x343A42
    static let forkliftMastHex: UInt32 = 0x5C6570
    static let forkliftForkHex: UInt32 = 0x8D959E
    /// The muted dusty blue of a car's body and roof as 0xRRGGBB, then its
    /// windows and its wheels, in every view.
    static let carBodyHex: UInt32 = 0x7E98AE
    static let carWindowHex: UInt32 = 0x3D4B59
    static let carWheelHex: UInt32 = 0x23262A
    /// The dark rubber of a tyre in a stack and the darker hole in its middle
    /// as 0xRRGGBB, in every view.
    static let tyreHex: UInt32 = 0x33373C
    static let tyreHoleHex: UInt32 = 0x16181B
    /// The dark steel legs of the workshop's furniture as 0xRRGGBB, then the
    /// wood of the workbench's top, its red vice and the dark seat of a stool,
    /// in every view.
    static let workshopSteelHex: UInt32 = 0x4D5661
    static let workbenchTopHex: UInt32 = 0xBE945F
    static let viceHex: UInt32 = 0xB23F38
    static let stoolSeatHex: UInt32 = 0x33383F
    /// The deep red of a tool chest's cabinet and the red of its drawers and
    /// lid as 0xRRGGBB, then their pale handles and its wheels, in every view.
    static let toolChestHex: UInt32 = 0xA2362F
    static let toolChestDrawerHex: UInt32 = 0xC2473E
    static let toolChestHandleHex: UInt32 = 0xE2E6EA
    static let toolChestWheelHex: UInt32 = 0x23262A
    /// The pale steel of a saw table's top as 0xRRGGBB, then the housing under
    /// it, the slot in it and the blade, in every view.
    static let sawTableHex: UInt32 = 0xD8DDE1
    static let sawHousingHex: UInt32 = 0x99A2AB
    static let sawSlotHex: UInt32 = 0x2E343A
    static let sawBladeHex: UInt32 = 0xAAB2BA
    /// The blue frame of the larger bike and the yellow one of the smaller as
    /// 0xRRGGBB, then the wheels and saddles of both and their handlebars, in
    /// every view.
    static let largerBikeHex: UInt32 = 0x3F74B5
    static let smallerBikeHex: UInt32 = 0xE3B83C
    static let bikeWheelHex: UInt32 = 0x282B30
    static let bikeSaddleHex: UInt32 = 0x3A3F46
    static let handlebarsHex: UInt32 = 0x9BA3AB
    /// The green of a lawnmower's body as 0xRRGGBB, then its wheels, its
    /// engine and its steel handle, in every view.
    static let mowerBodyHex: UInt32 = 0x4C8F45
    static let mowerWheelHex: UInt32 = 0x23262A
    static let mowerEngineHex: UInt32 = 0x3B424A
    static let mowerHandleHex: UInt32 = 0xA3ABB3
    /// The pale steel of a paint tin as 0xRRGGBB, then the lid of each tin of
    /// a stack, the top one last, in every view.
    static let paintTinHex: UInt32 = 0xD3D8DC
    static let paintLidHexes: [UInt32] = [0xC2473E, 0x4577B0, 0xE3B83C]
    /// The graphite of the dock's charging pad and of the lid on its tower as
    /// 0xRRGGBB, then the pad's grip lines and its gold contacts, the dark
    /// inside of the opening the robot backs into, the tower's white body and
    /// the pale line where its bin door opens, in every view. Its light is
    /// the accent teal.
    static let dockGraphiteHex: UInt32 = 0x2A2F36
    static let dockGripHex: UInt32 = 0x464D56
    static let dockContactHex: UInt32 = 0xC9A24B
    static let dockOpeningHex: UInt32 = 0x14171B
    static let dockTowerHex: UInt32 = 0xF4F5F7
    static let dockDoorLineHex: UInt32 = 0xC4C9CF
    /// The yellow of the sweeper's body and the bars on its bumper as 0xRRGGBB,
    /// then its brushes, the graphite of their hubs and of the panel on top, the
    /// near-black of its bumper and the beacon's base, its grille, its beacon,
    /// and its wheels and their hubs, in every view. Its housing is in the
    /// robot's picked colour, and its light is the accent teal.
    static let sweeperBodyHex: UInt32 = 0xF2B61F
    static let sweeperBrushHex: UInt32 = 0xE0803C
    static let sweeperGraphiteHex: UInt32 = 0x2A2F36
    static let sweeperBlackHex: UInt32 = 0x1E2227
    static let sweeperGrilleHex: UInt32 = 0x9AA3AD
    static let sweeperBeaconHex: UInt32 = 0xFF9A2E
    static let sweeperWheelHex: UInt32 = 0x23262A
    static let sweeperWheelHubHex: UInt32 = 0xA9B0B8
    /// The graphite of the slim robot's base as 0xRRGGBB, then the near-black of
    /// its camera strip, the camera's lens and the copper button on top, in
    /// every view. Its shell and lid are the two shades of the robot's picked
    /// colour, and its light is the accent teal.
    static let slimBaseHex: UInt32 = 0x2A2F36
    static let slimCameraHex: UInt32 = 0x1E2227
    static let slimLensHex: UInt32 = 0x5F7F9C
    static let slimButtonHex: UInt32 = 0xC58A5A
    /// The blue of the scrubber's body and its filler cap as 0xRRGGBB, then its
    /// pale pad, the graphite of the disc that drives it, the near-black of its
    /// rubber, seam, panel and sensor, the grey bar of its squeegee, its windows
    /// and the water in them, and its wheels and their hubs, in every view. Its
    /// tank is in the robot's picked colour, and its light is the accent teal.
    static let scrubberBodyHex: UInt32 = 0x2F74C0
    static let scrubberPadHex: UInt32 = 0xDFE4EA
    static let scrubberGraphiteHex: UInt32 = 0x2A2F36
    static let scrubberBlackHex: UInt32 = 0x1E2227
    static let scrubberSqueegeeHex: UInt32 = 0x8D959E
    static let scrubberWindowHex: UInt32 = 0x1D4F8A
    static let scrubberWaterHex: UInt32 = 0x8FD0EE
    static let scrubberWheelHex: UInt32 = 0x23262A
    static let scrubberWheelHubHex: UInt32 = 0xA9B0B8
    /// The green of the drum vacuum's drum as 0xRRGGBB, then the near-black of
    /// the rings round it, the graphite of its motor cap and its nozzle, the grey
    /// plate on the nozzle, its hose, the pale clips that hold its lid, and its
    /// wheels and their hubs, in every view. Its lid is in the robot's picked
    /// colour, and its light is the accent teal.
    static let drumVacBodyHex: UInt32 = 0x3F8F63
    static let drumVacBlackHex: UInt32 = 0x1E2227
    static let drumVacGraphiteHex: UInt32 = 0x2A2F36
    static let drumVacPlateHex: UInt32 = 0x8D959E
    static let drumVacHoseHex: UInt32 = 0x4B525B
    static let drumVacClipHex: UInt32 = 0xC9CED5
    static let drumVacWheelHex: UInt32 = 0x23262A
    static let drumVacWheelHubHex: UInt32 = 0xA9B0B8
    /// The grey line round the dock's tower and round the Map view's robot when
    /// they are drawn from above, as 0xRRGGBB, so white shows on a pale floor.
    static let fromAboveOutlineHex: UInt32 = 0x9AA5B1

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
        static let dockGraphite = SceneColour(hex: dockGraphiteHex)
        static let dockGrip = SceneColour(hex: dockGripHex)
        static let dockContact = SceneColour(hex: dockContactHex)
        static let dockOpening = SceneColour(hex: dockOpeningHex)
        static let dockTower = SceneColour(hex: dockTowerHex)
        static let dockDoorLine = SceneColour(hex: dockDoorLineHex)
        static let crumb = SceneColour(hex: crumbHex)
        static let spill = SceneColour(hex: spillHex)
        static let spillSheen = SceneColour(hex: spillSheenHex)
        static let wetShine = SceneColour(hex: wetShineHex)
        static let cardboard = SceneColour(hex: ParcelColours.cardboardTop)
        static let lid = SceneColour(hex: ParcelColours.flapTop)
        static let tape = SceneColour(hex: ParcelColours.tape)
        static let glow = SceneColour(hex: Palette.accentTealHex)
        static let concrete = SceneColour(hex: 0xC9C7C2)
        static let floorLine = SceneColour(hex: 0xD2B04E)
        static let warehouseWall = SceneColour(hex: 0xDCDFE2)
        static let warehouseSkirting = SceneColour(hex: 0xB5BAC0)
        static let rollerDoor = SceneColour(hex: 0xA3A9B0)
        static let rollerSlat = SceneColour(hex: 0x8A9199)
        static let rollerFrame = SceneColour(hex: 0x6E757D)
        static let pallet = SceneColour(hex: 0xC4A574)
        static let boxCardboard = SceneColour(hex: 0xC6A170)
        static let cardboardDark = SceneColour(hex: 0xB38F5E)
        static let crate = SceneColour(hex: 0xBE9A69)
        static let crateTop = SceneColour(hex: 0xAE8A5C)
        static let barrel = SceneColour(hex: 0x6F8494)
        static let barrelRim = SceneColour(hex: 0x56687A)
        static let shelfUpright = SceneColour(hex: shelfUprightHex)
        static let shelfBoard = SceneColour(hex: shelfBoardHex)
        static let forkliftBody = SceneColour(hex: forkliftBodyHex)
        static let forkliftWeight = SceneColour(hex: forkliftWeightHex)
        static let forkliftWheel = SceneColour(hex: forkliftWheelHex)
        static let forkliftSeat = SceneColour(hex: forkliftSeatHex)
        static let forkliftMast = SceneColour(hex: forkliftMastHex)
        static let forkliftFork = SceneColour(hex: forkliftForkHex)
        static let garageFloor = SceneColour(hex: 0xA9ACAF)
        static let garageWall = SceneColour(hex: 0xE9ECEE)
        static let carBody = SceneColour(hex: carBodyHex)
        static let carWindow = SceneColour(hex: carWindowHex)
        static let carWheel = SceneColour(hex: carWheelHex)
        static let tyre = SceneColour(hex: tyreHex)
        static let tyreHole = SceneColour(hex: tyreHoleHex)
        static let workshopSteel = SceneColour(hex: workshopSteelHex)
        static let workbenchTop = SceneColour(hex: workbenchTopHex)
        static let vice = SceneColour(hex: viceHex)
        static let stoolSeat = SceneColour(hex: stoolSeatHex)
        static let toolChest = SceneColour(hex: toolChestHex)
        static let toolChestDrawer = SceneColour(hex: toolChestDrawerHex)
        static let toolChestHandle = SceneColour(hex: toolChestHandleHex)
        static let toolChestWheel = SceneColour(hex: toolChestWheelHex)
        static let sawTable = SceneColour(hex: sawTableHex)
        static let sawHousing = SceneColour(hex: sawHousingHex)
        static let sawSlot = SceneColour(hex: sawSlotHex)
        static let sawBlade = SceneColour(hex: sawBladeHex)
        static let largerBike = SceneColour(hex: largerBikeHex)
        static let smallerBike = SceneColour(hex: smallerBikeHex)
        static let bikeWheel = SceneColour(hex: bikeWheelHex)
        static let bikeSaddle = SceneColour(hex: bikeSaddleHex)
        static let handlebars = SceneColour(hex: handlebarsHex)
        static let mowerBody = SceneColour(hex: mowerBodyHex)
        static let mowerWheel = SceneColour(hex: mowerWheelHex)
        static let mowerEngine = SceneColour(hex: mowerEngineHex)
        static let mowerHandle = SceneColour(hex: mowerHandleHex)
        static let paintTin = SceneColour(hex: paintTinHex)
        static let paintLids = paintLidHexes.map { SceneColour(hex: $0) }
        static let robotBase = SceneColour(hex: 0x2A2F36)
        static let robotSensor = SceneColour(hex: 0xE4E7EB)
        static let sweeperBody = SceneColour(hex: sweeperBodyHex)
        static let sweeperBrush = SceneColour(hex: sweeperBrushHex)
        static let sweeperGraphite = SceneColour(hex: sweeperGraphiteHex)
        static let sweeperBlack = SceneColour(hex: sweeperBlackHex)
        static let sweeperGrille = SceneColour(hex: sweeperGrilleHex)
        static let sweeperBeacon = SceneColour(hex: sweeperBeaconHex)
        static let sweeperWheel = SceneColour(hex: sweeperWheelHex)
        static let sweeperWheelHub = SceneColour(hex: sweeperWheelHubHex)
        static let slimBase = SceneColour(hex: slimBaseHex)
        static let slimCamera = SceneColour(hex: slimCameraHex)
        static let slimLens = SceneColour(hex: slimLensHex)
        static let slimButton = SceneColour(hex: slimButtonHex)
        static let scrubberBody = SceneColour(hex: scrubberBodyHex)
        static let scrubberPad = SceneColour(hex: scrubberPadHex)
        static let scrubberGraphite = SceneColour(hex: scrubberGraphiteHex)
        static let scrubberBlack = SceneColour(hex: scrubberBlackHex)
        static let scrubberSqueegee = SceneColour(hex: scrubberSqueegeeHex)
        static let scrubberWindow = SceneColour(hex: scrubberWindowHex)
        static let scrubberWater = SceneColour(hex: scrubberWaterHex)
        static let scrubberWheel = SceneColour(hex: scrubberWheelHex)
        static let scrubberWheelHub = SceneColour(hex: scrubberWheelHubHex)
        static let drumVacBody = SceneColour(hex: drumVacBodyHex)
        static let drumVacBlack = SceneColour(hex: drumVacBlackHex)
        static let drumVacGraphite = SceneColour(hex: drumVacGraphiteHex)
        static let drumVacPlate = SceneColour(hex: drumVacPlateHex)
        static let drumVacHose = SceneColour(hex: drumVacHoseHex)
        static let drumVacClip = SceneColour(hex: drumVacClipHex)
        static let drumVacWheel = SceneColour(hex: drumVacWheelHex)
        static let drumVacWheelHub = SceneColour(hex: drumVacWheelHubHex)
    }

    // MARK: - The home

    /// Every fixed solid in the home: floors, the rug, walls with their
    /// doorways, the doors of closed rooms, skirting, furniture and the dock.
    static func solids(for plan: FloorPlan) -> [SceneSolid] {
        let doors = plan.closedDoorways.flatMap { doorway in
            plan.place == .warehouse ? rollerDoor(in: doorway.span) : door(in: doorway.span)
        }
        return floors(for: plan) + walls(for: plan) + doors + plan.furniture.flatMap { furniture($0) } + dock(for: plan)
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

    /// One cluster for each piece of mess still on the floor.
    static func crumbClusters(for messes: [Mess]) -> [CrumbCluster] {
        messes.map { mess in
            switch mess.kind {
            case .crumb: break
            case .spill(let radius):
                return CrumbCluster(messID: mess.id, crumbs: puddle(at: mess.position, radius: radius))
            case .wheelPrint(let heading):
                return CrumbCluster(messID: mess.id, crumbs: printBars(at: mess.position, heading: heading))
            }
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

    /// A spill lying flat on the floor: a round puddle out to its `radius`
    /// with a smaller, lighter sheen on it, a little off its middle.
    private static func puddle(at centre: HomePoint, radius: Double) -> [SceneSolid] {
        let sheen = SpillShape.sheen(centre: centre, radius: radius)
        return [
            solid(.spill, .cylinder, centre, width: 2 * radius, depth: 2 * radius, from: 0, to: 0.4, Colours.spill),
            solid(.spill, .cylinder, sheen.centre, width: 2 * sheen.radius, depth: 2 * sheen.radius,
                  from: 0.4, to: 0.5, Colours.spillSheen),
        ]
    }

    /// The two bars of a wheel print lying flat on the floor, along `heading`.
    private static func printBars(at position: HomePoint, heading: Double) -> [SceneSolid] {
        let height = 0.4
        return WheelPrint.barCentres(at: position, heading: heading).map { centre in
            SceneSolid(kind: .wheelPrint, shape: .box, centre: ScenePoint(centre, height: height / 2),
                       size: ScenePoint(x: WheelPrint.barLength, y: height, z: WheelPrint.wheelWidth),
                       yaw: heading, colour: Colours.spill)
        }
    }

    /// How strongly a wet patch shows while it is wettest.
    static let wetShineStrength = 0.35
    /// How high the shine lies on bare floor: over the warehouse's painted
    /// line and under every spill and print.
    private static let wetShineTop = 0.35
    private static let wetShineThickness = 0.04

    /// How many strengths a drying shine is shown at, evenly spaced from dry to
    /// wettest: few enough to share, close enough together to look like a
    /// smooth fade.
    static let wetShineLevels = 24

    /// The level nearest to a shine of `opacity`, from 0 for dry to
    /// `wetShineLevels - 1` for wettest.
    static func wetShineLevel(for opacity: Double) -> Int {
        let wettest = Double(wetShineLevels - 1)
        return Int((min(max(opacity / wetShineStrength, 0), 1) * wettest).rounded())
    }

    /// How strongly a shine at `level` covers what is under it.
    static func wetShineOpacity(atLevel level: Int) -> Double {
        wetShineStrength * Double(level) / Double(wetShineLevels - 1)
    }

    /// One flat shine for each of `patches`, in the same order, fading as its
    /// patch dries.
    static func wetShines(for patches: [WetPatch], in plan: FloorPlan) -> [SceneSolid] {
        let rugs = plan.rooms.filter { $0.kind == .livingRoom }.map { rug(in: $0.frame) }
        let reach = HomePoint(x: HomeWorld.wetPatchLength, y: HomeWorld.wetPatchWidth).length / 2
        return patches.map { patch in
            let isOnRug = rugs.contains { $0.closestPoint(to: patch.position).distance(to: patch.position) < reach }
            // Neighbours lie a hair apart in height, so where they overlap
            // one is plainly on top and they do not flicker.
            let top = wetShineTop + (isOnRug ? rugHeight : 0) + (patch.id.isMultiple(of: 2) ? 0 : 0.01)
            return SceneSolid(
                kind: .wetShine, shape: .box, centre: ScenePoint(patch.position, height: top - wetShineThickness / 2),
                size: ScenePoint(x: HomeWorld.wetPatchLength, y: wetShineThickness, z: HomeWorld.wetPatchWidth),
                yaw: patch.heading, colour: Colours.wetShine, opacity: wetShineStrength * patch.wetness
            )
        }
    }

    /// How to move and shrink the crumbs of the mess in `flight` so they
    /// follow it into the robot, or a spill so it shrinks where it lies.
    static func clusterPlacement(for flight: PickUpFlight) -> ClusterPlacement {
        let from = flight.mess.position
        return ClusterPlacement(offset: ScenePoint(flight.position - from * flight.scale, height: 0), scale: flight.scale)
    }

    // MARK: - The waiting parcel

    /// How wide the waiting parcel is, each way across the floor: as wide as
    /// the one the robot drives around.
    static let parcelSide = FloorPlan.parcelSide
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

    /// How thick the rug is.
    private static let rugHeight = 0.6

    /// How wide the warehouse's yellow floor line is.
    static let floorLineWidth = 4.0
    /// How far in from the walls the warehouse's yellow floor line runs,
    /// measured to its middle, in the Camera view and the Map view alike.
    static let floorLineInset = 12.0

    private static func floors(for plan: FloorPlan) -> [SceneSolid] {
        var solids: [SceneSolid] = []
        for room in plan.rooms {
            let colour: SceneColour
            switch room.kind {
            case .livingRoom: colour = Colours.livingRoomFloor
            case .kitchen: colour = Colours.kitchenFloor
            case .bedroom: colour = Colours.bedroomFloor
            case .loadingBay, .aisles, .racking: colour = Colours.concrete
            case .carBay, .workshop, .storage: colour = Colours.garageFloor
            }
            solids.append(block(.floor(room.kind), room.frame, from: -1, to: 0, colour))
            if room.kind == .livingRoom {
                solids.append(block(.rug, rug(in: room.frame), from: 0, to: rugHeight, Colours.rug))
            }
            if room.kind.place == .warehouse && plan.openRooms.contains(room.kind) {
                solids += floorLine(in: room.frame)
            }
        }
        return solids
    }

    /// The yellow line painted round `frame`, as far in from its edges as the
    /// Map view draws it: four thin strips lying on the floor.
    private static func floorLine(in frame: HomeRect) -> [SceneSolid] {
        let inset = floorLineInset
        let w = floorLineWidth
        let line = HomeRect(x: frame.minX + inset - w / 2, y: frame.minY + inset - w / 2,
                            width: frame.width - 2 * inset + w, height: frame.height - 2 * inset + w)
        let strips = [
            HomeRect(x: line.minX, y: line.minY, width: line.width, height: w),
            HomeRect(x: line.minX, y: line.maxY - w, width: line.width, height: w),
            HomeRect(x: line.minX, y: line.minY + w, width: w, height: line.height - 2 * w),
            HomeRect(x: line.maxX - w, y: line.minY + w, width: w, height: line.height - 2 * w),
        ]
        return strips.map { block(.floorLine, $0, from: 0, to: 0.3, Colours.floorLine) }
    }

    // MARK: Walls

    private static func walls(for plan: FloorPlan) -> [SceneSolid] {
        let wallColour = switch plan.place {
        case .home: Colours.wall
        case .warehouse: Colours.warehouseWall
        case .garage: Colours.garageWall
        }
        let skirtingColour = plan.place == .warehouse ? Colours.warehouseSkirting : Colours.skirting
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
                yaw: direction.angle, colour: wallColour
            ))
            solids.append(SceneSolid(
                kind: .skirting, shape: .box,
                centre: ScenePoint(middle, height: skirtingHeight / 2),
                size: ScenePoint(x: span, y: skirtingHeight, z: wallThickness + 2 * skirtingDepth),
                yaw: direction.angle, colour: skirtingColour
            ))
        }
        for doorway in doorways {
            let middle = (doorway.start + doorway.end) * 0.5
            let height = wallHeight - doorwayHeight
            solids.append(SceneSolid(
                kind: .wall, shape: .box,
                centre: ScenePoint(middle, height: doorwayHeight + height / 2),
                size: ScenePoint(x: doorway.start.distance(to: doorway.end), y: height, z: wallThickness),
                yaw: (doorway.end - doorway.start).angle, colour: wallColour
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

    /// How tall the box a roller door rolls up into is.
    static let rollerHousingHeight = 14.0
    /// How far apart the ridges across a roller door are.
    static let rollerSlatSpacing = 10.0

    /// A warehouse's shut roller door filling `doorway` up to
    /// `doorwayHeight`: a grey panel of slats between two dark side guides,
    /// under the box it rolls up into.
    private static func rollerDoor(in doorway: HomeWall) -> [SceneSolid] {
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

        let guideOffset = width / 2 - doorFrameWidth / 2
        let panelLength = width - 2 * doorFrameWidth
        let panelTop = doorwayHeight - rollerHousingHeight
        var solids = [
            piece(.doorFrame, at: middle - direction * guideOffset, length: doorFrameWidth, depth: frameDepth,
                  from: 0, to: doorwayHeight, Colours.rollerFrame),
            piece(.doorFrame, at: middle + direction * guideOffset, length: doorFrameWidth, depth: frameDepth,
                  from: 0, to: doorwayHeight, Colours.rollerFrame),
            piece(.doorFrame, at: middle, length: width, depth: frameDepth,
                  from: panelTop, to: doorwayHeight, Colours.rollerFrame),
            piece(.door, at: middle, length: panelLength, depth: doorThickness,
                  from: 0, to: panelTop, Colours.rollerDoor),
        ]
        var height = rollerSlatSpacing
        while height < panelTop - 1 {
            solids.append(piece(.door, at: middle, length: panelLength, depth: doorThickness + 1.5,
                                from: height - 0.6, to: height + 0.6, Colours.rollerSlat))
            height += rollerSlatSpacing
        }
        return solids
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
                block(kind, HomeRect(x: f.minX, y: f.minY, width: f.width, height: back), from: 0, to: sofaHeight, Colours.sofaFrame),
                block(kind, HomeRect(x: f.minX, y: f.minY, width: arm, height: f.height), from: 0, to: 58, Colours.sofaFrame),
                block(kind, HomeRect(x: f.maxX - arm, y: f.minY, width: arm, height: f.height), from: 0, to: 58, Colours.sofaFrame),
                block(kind, HomeRect(x: f.minX + arm, y: f.minY + back, width: f.width - 2 * arm, height: f.height - back),
                      from: 0, to: 42, Colours.fabric),
            ]
        case .coffeeTable:
            return table(kind, f, height: coffeeTableHeight, round: false, top: Colours.tableTop, legs: Colours.tableLeg)
        case .kitchenTable:
            return table(kind, f, height: kitchenTableHeight, round: true, top: Colours.tableTop, legs: Colours.tableLeg)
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
                      from: plantHeight - sproutHeight, to: plantHeight, Colours.youngLeaves),
            ]
        case .kitchenCounter:
            return [block(kind, f, from: 0, to: kitchenCounterHeight, Colours.counter)]
        case .bed:
            let mattress = HomeRect(x: f.minX + 2, y: f.minY + 2, width: f.width - 4, height: f.height - 4)
            let pillow = HomeRect(x: f.minX + 20, y: f.minY + 9, width: f.width - 40, height: 26)
            return [
                block(kind, f, from: 0, to: 22, Colours.bedBase),
                block(kind, mattress, from: 22, to: 46, Colours.mattress),
                block(kind, pillow, from: 46, to: bedHeight, Colours.pillow),
            ]
        case .palletOfBoxes:
            // Two boxes side by side on the pallet, as the Map view draws
            // them, one standing a little taller.
            let inner = HomeRect(x: f.minX + 6, y: f.minY + 6, width: f.width - 12, height: f.height - 12)
            let gap = 4.0
            let boxWidth = (inner.width - gap) / 2
            let left = HomeRect(x: inner.minX, y: inner.minY, width: boxWidth, height: inner.height)
            let right = HomeRect(x: inner.minX + boxWidth + gap, y: inner.minY, width: boxWidth, height: inner.height)
            return [
                block(kind, f, from: 0, to: 14, Colours.pallet),
                block(kind, left, from: 14, to: palletOfBoxesHeight, Colours.boxCardboard),
                block(kind, right, from: 14, to: 54, Colours.cardboardDark),
            ]
        case .crateStack:
            let top = HomeRect(x: f.minX + f.width * 0.16, y: f.minY + f.height * 0.16,
                               width: f.width * 0.68, height: f.height * 0.68)
            return [
                block(kind, f, from: 0, to: 44, Colours.crate),
                block(kind, top, from: 44, to: crateStackHeight, Colours.crateTop),
            ]
        case .barrel:
            let side = min(f.width, f.height)
            let body = side * 0.94
            var parts = [solid(kind, .cylinder, f.center, width: body, depth: body, from: 0, to: barrelHeight, Colours.barrel)]
            for rim in [2.0, 30, 58, barrelHeight - 3] {
                parts.append(solid(kind, .cylinder, f.center, width: side, depth: side,
                                   from: rim, to: rim + 3, Colours.barrelRim))
            }
            return parts
        case .shelfUnit:
            let board = ShelfUnitShape.board(in: f)
            var parts = ShelfUnitShape.uprights(in: f).map {
                block(kind, $0, from: 0, to: shelfUnitHeight, Colours.shelfUpright)
            }
            // A low board and one halfway up, each with boxes of a few
            // heights, the tallest just short of what is above it.
            let shelves: [(isUpper: Bool, boardTop: Double, boxHeights: [Double])] = [
                (false, 12, [52, 40, 46, 60]), (true, 84, [44, 56, 38, 50]),
            ]
            for shelf in shelves {
                parts.append(block(kind, board, from: shelf.boardTop - 4, to: shelf.boardTop, Colours.shelfBoard))
                let boxes = ShelfUnitShape.boxes(in: f, isUpper: shelf.isUpper)
                for (index, (box, height)) in zip(boxes, shelf.boxHeights).enumerated() {
                    parts.append(block(kind, box, from: shelf.boardTop, to: shelf.boardTop + height,
                                       index % 2 == 0 ? Colours.boxCardboard : Colours.cardboardDark))
                }
            }
            return parts
        case .forklift:
            let bar = ForkliftShape.mastBar(in: f)
            let seat = ForkliftShape.seat(in: f)
            let bodyTop = 44.0
            // Flattened balls, round from the side as wheels are.
            var parts = ForkliftShape.wheels(in: f).map {
                solid(kind, .sphere, $0.center, width: $0.width, depth: $0.height, from: 0, to: $0.width, Colours.forkliftWheel)
            }
            parts += ForkliftShape.forks(in: f).map { block(kind, $0, from: 0, to: 3, Colours.forkliftFork) }
            parts += ForkliftShape.mastRails(in: f).map {
                block(kind, $0, from: 0, to: forkliftHeight, Colours.forkliftMast)
            }
            // The plate the forks hang from, and two bars further up.
            parts += [(3.0, 30.0), (106, 112), (forkliftHeight - 6, forkliftHeight)].map {
                block(kind, bar, from: $0.0, to: $0.1, Colours.forkliftMast)
            }
            return parts + [
                block(kind, ForkliftShape.body(in: f), from: 8, to: bodyTop, Colours.forkliftBody),
                block(kind, ForkliftShape.counterweight(in: f), from: bodyTop, to: bodyTop + 22, Colours.forkliftWeight),
                block(kind, seat.cushion, from: bodyTop, to: bodyTop + 9, Colours.forkliftSeat),
                block(kind, seat.back, from: bodyTop, to: bodyTop + 40, Colours.forkliftSeat),
            ]
        case .car:
            let bodyTop = 60.0, windowTop = carHeight - 8
            // Flattened balls, round from the side as wheels are.
            let wheels = CarShape.wheels(in: f).map {
                solid(kind, .sphere, $0.center, width: $0.width, depth: $0.height, from: 0, to: $0.height, Colours.carWheel)
            }
            // The body reaches the floor, so there is no driving under it.
            return wheels
                + roundedBlock(kind, CarShape.body(in: f), corner: CarShape.bodyCorner,
                               from: 0, to: bodyTop, Colours.carBody)
                + roundedBlock(kind, CarShape.windows(in: f), corner: CarShape.windowCorner,
                               from: bodyTop, to: windowTop, Colours.carWindow)
                + roundedBlock(kind, CarShape.roof(in: f), corner: CarShape.roofCorner,
                               from: windowTop, to: carHeight, Colours.carBody)
        case .tyreStack:
            let tyre = TyreStackShape.diameter(in: f)
            // The hole is a dark disc, a hair higher than the top tyre.
            let tyresTop = tyreStackHeight - 0.5
            let groove = 2.0
            let count = TyreStackShape.tyreCount
            let each = (tyresTop - Double(count - 1) * groove) / Double(count)
            var parts = (0..<count).map { index in
                let bottom = Double(index) * (each + groove)
                return solid(kind, .cylinder, f.center, width: tyre, depth: tyre, from: bottom, to: bottom + each, Colours.tyre)
            }
            // What shows between one tyre and the next, a little further in.
            parts.append(solid(kind, .cylinder, f.center, width: tyre * 0.84, depth: tyre * 0.84,
                               from: each / 2, to: tyresTop - each / 2, Colours.tyreHole))
            let hole = tyre * TyreStackShape.holeShare
            parts.append(solid(kind, .cylinder, f.center, width: hole, depth: hole,
                               from: tyresTop, to: tyreStackHeight, Colours.tyreHole))
            return parts
        case .workbench:
            let topBottom = 66.0, topTop = 76.0
            let vice = WorkbenchShape.vice(in: f)
            return WorkbenchShape.legs(in: f).map { block(kind, $0, from: 0, to: topBottom, Colours.workshopSteel) }
                + [block(kind, f, from: topBottom, to: topTop, Colours.workbenchTop),
                   block(kind, vice.slide, from: topTop, to: topTop + 7, Colours.vice)]
                + vice.jaws.map { block(kind, $0, from: topTop, to: workbenchHeight, Colours.vice) }
        case .stool:
            return table(kind, f, height: stoolHeight, round: true, top: Colours.stoolSeat, legs: Colours.workshopSteel)
        case .toolChest:
            let wheelHeight = 10.0, lidBottom = toolChestHeight - 4
            // Flattened balls, round from the side as wheels are.
            var parts = ToolChestShape.wheels(in: f).map {
                solid(kind, .sphere, $0.center, width: $0.width, depth: $0.height, from: 0, to: wheelHeight, Colours.toolChestWheel)
            }
            parts += [
                block(kind, ToolChestShape.cabinet(in: f), from: wheelHeight, to: lidBottom, Colours.toolChest),
                block(kind, ToolChestShape.lid(in: f), from: lidBottom, to: toolChestHeight, Colours.toolChestDrawer),
            ]
            // The drawers one above another, with the cabinet showing between
            // them, each with a handle across it.
            let gap = 3.0, count = ToolChestShape.drawerCount
            let each = (lidBottom - wheelHeight - Double(count + 1) * gap) / Double(count)
            for index in 0..<count {
                let bottom = wheelHeight + gap + Double(index) * (each + gap)
                let middle = bottom + each / 2
                parts += [
                    block(kind, ToolChestShape.drawer(in: f), from: bottom, to: bottom + each, Colours.toolChestDrawer),
                    block(kind, ToolChestShape.handle(in: f), from: middle - 1.5, to: middle + 1.5, Colours.toolChestHandle),
                ]
            }
            return parts
        case .sawTable:
            let blade = SawTableShape.blade(in: f)
            // Half of the blade stands above the top.
            let topTop = sawTableHeight - SawTableShape.bladeDiameter / 2
            let topBottom = topTop - 5
            return SawTableShape.legs(in: f).map { block(kind, $0, from: 0, to: topBottom, Colours.workshopSteel) }
                + [
                    block(kind, SawTableShape.housing(in: f), from: 16, to: topBottom, Colours.sawHousing),
                    block(kind, f, from: topBottom, to: topTop, Colours.sawTable),
                    // A dark strip, a hair higher than the top.
                    block(kind, SawTableShape.slot(in: f), from: topTop, to: topTop + 0.5, Colours.sawSlot),
                    // A ball flattened to a thin disc on its edge.
                    solid(kind, .sphere, blade.center, width: blade.width, depth: blade.height,
                          from: sawTableHeight - SawTableShape.bladeDiameter, to: sawTableHeight, Colours.sawBlade),
                ]
        case .bikes:
            return bike(kind, BikesShape.larger(in: f), Colours.largerBike)
                + bike(kind, BikesShape.smaller(in: f), Colours.smallerBike)
        case .mower:
            let bodyTop = 32.0
            // Flattened balls, round from the side as wheels are.
            var parts = MowerShape.wheels(in: f).map {
                solid(kind, .sphere, $0.center, width: $0.width, depth: $0.height, from: 0, to: $0.height, Colours.mowerWheel)
            }
            let engine = MowerShape.engine(in: f)
            parts += [
                block(kind, MowerShape.body(in: f), from: 7, to: bodyTop, Colours.mowerBody),
                solid(kind, .cylinder, engine.center, width: engine.width, depth: engine.height,
                      from: bodyTop, to: bodyTop + 14, Colours.mowerEngine),
            ]
            // Each piece of the handle stands a step higher than the one in
            // front of it, and overlaps it enough to leave no gap.
            let handleBottom = bodyTop - 8
            let rise = (mowerHeight - handleBottom) / Double(MowerShape.handleSteps)
            for side in MowerShape.handleSides(in: f) {
                parts += side.enumerated().map { index, piece in
                    let bottom = handleBottom + Double(index) * rise
                    return block(kind, piece, from: max(bottom - 3, handleBottom), to: bottom + rise, Colours.mowerHandle)
                }
            }
            return parts + [block(kind, MowerShape.grip(in: f), from: mowerHeight - 5, to: mowerHeight, Colours.mowerHandle)]
        case .paintTins:
            let each = paintTinsHeight / 2, lid = 4.0, rim = 1.0
            return zip(PaintTinsShape.tins(in: f), Colours.paintLids).enumerated().flatMap { index, tin -> [SceneSolid] in
                let (spot, colour) = tin
                let bottom = index < 2 ? 0 : each
                return [
                    solid(kind, .cylinder, spot.center, width: spot.width - 2 * rim, depth: spot.height - 2 * rim,
                          from: bottom, to: bottom + each - lid, Colours.paintTin),
                    solid(kind, .cylinder, spot.center, width: spot.width, depth: spot.height,
                          from: bottom + each - lid, to: bottom + each, colour),
                ]
            }
        }
    }

    /// One bike with its frame in `colour`, every height as the larger bike
    /// has it times its scale.
    private static func bike(_ kind: SceneSolid.Kind, _ bike: BikesShape.Bike, _ colour: SceneColour) -> [SceneSolid] {
        func bar(_ rect: HomeRect, from bottom: Double, to top: Double, _ colour: SceneColour) -> SceneSolid {
            block(kind, rect, from: bottom * bike.scale, to: top * bike.scale, colour)
        }
        let axle = BikesShape.wheelDiameter / 2
        let barsBottom = bikesHeight - 4
        // Flattened balls, round from the side as wheels are.
        return bike.wheels.map {
            solid(kind, .sphere, $0.center, width: $0.width, depth: $0.height,
                  from: 0, to: BikesShape.wheelDiameter * bike.scale, Colours.bikeWheel)
        } + [
            bar(bike.fork, from: axle - 2, to: barsBottom, colour),
            bar(bike.seatPost, from: axle - 2, to: 80, colour),
            // Two bars from the fork to the seat post, clear of the front
            // wheel, and one back from there to the middle of the other.
            bar(bike.crossbar, from: 68, to: 73, colour),
            bar(bike.crossbar, from: 53, to: 57, colour),
            bar(bike.stay, from: axle - 2, to: axle + 2, colour),
            bar(bike.saddle, from: 80, to: 85, Colours.bikeSaddle),
            bar(bike.handlebars, from: barsBottom, to: bikesHeight, Colours.handlebars),
        ]
    }

    /// A block filling `rect` with upright round corners of radius `corner`: a
    /// cross of two boxes with a cylinder in each of its four gaps.
    private static func roundedBlock(_ kind: SceneSolid.Kind, _ rect: HomeRect, corner: Double,
                                     from bottom: Double, to top: Double, _ colour: SceneColour) -> [SceneSolid] {
        let across = HomeRect(x: rect.minX, y: rect.minY + corner, width: rect.width, height: rect.height - 2 * corner)
        let along = HomeRect(x: rect.minX + corner, y: rect.minY, width: rect.width - 2 * corner, height: rect.height)
        let corners = [along.minX, along.maxX].flatMap { x in
            [across.minY, across.maxY].map { HomePoint(x: x, y: $0) }
        }
        return [across, along].map { block(kind, $0, from: bottom, to: top, colour) }
            + corners.map { solid(kind, .cylinder, $0, width: 2 * corner, depth: 2 * corner, from: bottom, to: top, colour) }
    }

    /// A top `height` up on four legs, open underneath. A round top keeps its
    /// legs inside its circle.
    private static func table(_ kind: SceneSolid.Kind, _ f: HomeRect, height: Double, round: Bool,
                              top: SceneColour, legs: SceneColour) -> [SceneSolid] {
        let topThickness = 4.0, leg = 4.0
        let reach = round
            ? HomePoint(x: f.width * 0.27, y: f.height * 0.27)
            : HomePoint(x: f.width / 2 - leg / 2 - 3, y: f.height / 2 - leg / 2 - 3)
        var solids = [solid(kind, round ? .cylinder : .box, f.center, width: f.width, depth: f.height,
                            from: height - topThickness, to: height, top)]
        for (sx, sy) in [(-1.0, -1.0), (1, -1), (1, 1), (-1, 1)] {
            let spot = f.center + HomePoint(x: sx * reach.x, y: sy * reach.y)
            solids.append(solid(kind, .box, spot, width: leg, depth: leg, from: 0, to: height - topThickness, legs))
        }
        return solids
    }

    // MARK: The dock

    /// How much wider than the dock the glow under it is.
    static let dockGlowMargin = 14.0
    /// How strongly the dock's glow shows with Reduce Motion on, and the
    /// most it shows at the height of a pulse: as strongly as the parcel's.
    static let dockGlowStillStrength = 0.45
    /// The least the dock's glow shows, at the start and end of a pulse.
    static let dockGlowFaintStrength = 0.12

    /// The soft teal glow lying on the floor under the dock while the way home
    /// is shown: a flat round patch centred on the charging pad and a little
    /// wider than the dock, drawn like the glow under the waiting parcel.
    static func dockGlow(for plan: FloorPlan) -> SceneSolid {
        let diameter = DockShape.towerWidth + dockGlowMargin
        let centre = dockWall(of: plan) + HomePoint(angle: plan.dockHeading) * DockShape.padMiddle
        return solid(.dockGlow, .cylinder, centre, width: diameter, depth: diameter,
                     from: 0.05, to: 0.35, Colours.glow)
    }

    /// How strongly the dock's glow shows at `progress` through its pulse:
    /// faint at the start, swelling to `dockGlowStillStrength` halfway and
    /// fading back by the end, so one pulse runs smoothly into the next.
    static func dockGlowStrength(at progress: Double) -> Double {
        let swell = sin(Double.pi * min(max(progress, 0), 1))
        return dockGlowFaintStrength + (dockGlowStillStrength - dockGlowFaintStrength) * swell
    }

    // MARK: The trail home

    /// How wide each dot of the trail home is.
    static let trailDotDiameter = 6.0
    /// How strongly the trail's dots show: faint, so they never hide the
    /// floor or a mess.
    static let trailDotStrength = 0.35

    /// The dot of the trail home at `point`: a flat teal disc lying just over
    /// the floor, above the dock's glow, the living room's rug and a wet patch
    /// on that rug, so it never fights with any of them.
    static func trailDot(at point: HomePoint) -> SceneSolid {
        solid(.trailDot, .cylinder, point, width: trailDotDiameter, depth: trailDotDiameter,
              from: 0.97, to: 1, Colours.glow)
    }

    /// The middle of the wall behind the dock, which every size in `DockShape`
    /// is measured out from.
    private static func dockWall(of plan: FloorPlan) -> HomePoint {
        plan.dockPosition - HomePoint(angle: plan.dockHeading) * DockShape.parkedOut
    }

    /// The self-emptying dock against the wall behind where the robot parks: a
    /// charging pad on the floor, and a tower standing on two legs over an
    /// opening that the back of the parked robot fits into.
    private static func dock(for plan: FloorPlan) -> [SceneSolid] {
        typealias Shape = DockShape
        let wall = dockWall(of: plan)
        func part(_ piece: OutlinePiece, from bottom: Double, to top: Double, _ colour: SceneColour,
                  kind: SceneSolid.Kind = .dock) -> SceneSolid {
            placed(piece, kind, at: wall, heading: plan.dockHeading, from: bottom, to: top, colour)
        }

        let pad = OutlinePiece.rounded(from: Shape.back, to: Shape.padFront, width: Shape.padWidth,
                                       corner: Shape.padCorner, roundsBack: true).map {
            part($0, from: 0, to: Shape.padHeight, Colours.dockGraphite)
        }
        let grips = Shape.gripsAcross.map { across in
            part(.box(from: Shape.gripBack, to: Shape.gripFront, across: across, width: Shape.gripWidth),
                 from: Shape.padHeight, to: Shape.gripTop, Colours.dockGrip)
        }
        let contacts = Shape.contactsAcross.map { across in
            part(.box(from: Shape.contactBack, to: Shape.contactFront, across: across, width: Shape.contactWidth),
                 from: Shape.padHeight, to: Shape.contactTop, Colours.dockContact)
        }

        let panel = part(.box(from: Shape.back, to: Shape.panelFront, width: 2 * Shape.legInside),
                         from: 0, to: Shape.openingHeight, Colours.dockOpening)
        let legWidth = Shape.towerWidth / 2 - Shape.legInside
        let legs = [-1.0, 1].map { side in
            part(.box(from: Shape.back, to: Shape.legFront, across: side * (Shape.legInside + legWidth / 2), width: legWidth),
                 from: 0, to: Shape.openingHeight, Colours.dockTower)
        }

        let outline = OutlinePiece.rounded(from: Shape.back, to: Shape.towerFront, width: Shape.towerWidth,
                                           corner: Shape.towerCorner, roundsBack: false)
        let body = outline.map { part($0, from: Shape.openingHeight, to: Shape.bodyTop, Colours.dockTower) }
        let lid = outline.map { part($0, from: Shape.bodyTop, to: Shape.lidTop, Colours.dockGraphite) }
        let light = part(.box(from: Shape.towerFront, to: Shape.lightFront, width: Shape.lightWidth),
                         from: Shape.lightBottom, to: Shape.lightTop, Colours.glow, kind: .dockLight)
        let doorLine = part(.box(from: Shape.towerFront, to: Shape.doorLineFront, width: Shape.doorLineWidth),
                            from: Shape.doorLineBottom, to: Shape.doorLineTop, Colours.dockDoorLine)

        return pad + grips + contacts + [panel] + legs + body + lid + [light, doorLine]
    }

    // MARK: - The robot

    /// The heights the round, square and compact robots' bodies are built from. The
    /// base stands just clear of the dock's charging pad when it is parked, and
    /// the sensor stays below the nearest slice drawn from the robot's own eye.
    private static let robotBaseBottom = 1.5
    private static let robotShellBottom = 6.0
    private static let robotShellTop = 9.5
    private static let robotSensorTop = 12.0

    /// The robot itself, standing at `robot` and facing `heading`: a graphite
    /// base in the outline of `shape`, a shell in `colour` set in a little
    /// from its edge, a raised round sensor, and a teal light in a dark strip
    /// at the front. The sweeper is built from `SweeperShape` instead, the slim
    /// robot from `SlimShape`, the scrubber from `ScrubberShape` and the drum
    /// vacuum from `DrumVacShape`.
    static func robot(_ shape: BodyShape, colour: RobotColour, at robot: HomePoint, heading: Double) -> [SceneSolid] {
        func part(_ kind: SceneSolid.Kind, _ piece: OutlinePiece, from bottom: Double, to top: Double,
                  _ colour: SceneColour) -> SceneSolid {
            placed(piece, kind, at: robot, heading: heading, from: bottom, to: top, colour)
        }
        let shell = SceneColour(hex: colour.shellHex.light)
        switch shape {
        case .round, .squareFront, .compact: break
        case .sweeper: return sweeper(housing: shell, at: robot, heading: heading)
        case .slim: return slim(shell: shell, lid: SceneColour(hex: colour.shellHex.dark), at: robot, heading: heading)
        case .scrubber: return scrubber(tank: shell, at: robot, heading: heading)
        case .drumVac: return drumVac(lid: shell, at: robot, heading: heading)
        }
        let sensor = OutlinePiece.round(ahead: 0.5, radius: 4.2)
        let strip = OutlinePiece.box(ahead: 9.2, length: 2.6, width: 8)
        let light = OutlinePiece.box(ahead: 9.2, length: 1.6, width: 6)
        return robotOutline(shape, inset: 0).map {
            part(.robotBody, $0, from: robotBaseBottom, to: robotShellBottom, Colours.robotBase)
        } + robotOutline(shape, inset: 1.5).map {
            part(.robotBody, $0, from: robotShellBottom, to: robotShellTop, shell)
        } + [
            part(.robotBody, sensor, from: robotShellTop, to: robotSensorTop, Colours.robotSensor),
            part(.robotBody, strip, from: robotShellTop, to: robotShellTop + 0.4, Colours.robotBase),
            part(.robotLight, light, from: robotShellTop + 0.4, to: robotShellTop + 0.8, Colours.glow),
        ]
    }

    /// The sweeper standing at `robot` and facing `heading`, with its rear
    /// housing in the colour `housing` and every other part in its own.
    private static func sweeper(housing: SceneColour, at robot: HomePoint, heading: Double) -> [SceneSolid] {
        typealias Shape = SweeperShape
        func part(_ piece: OutlinePiece, from bottom: Double, to top: Double, _ colour: SceneColour,
                  kind: SceneSolid.Kind = .robotBody) -> SceneSolid {
            placed(piece, kind, at: robot, heading: heading, from: bottom, to: top, colour)
        }

        let brushes = [-1.0, 1].flatMap { side in
            let across = side * Shape.brushAcross
            return [
                part(.round(ahead: Shape.brushAhead, across: across, radius: Shape.brushDiameter / 2),
                     from: Shape.brushBottom, to: Shape.brushTop, Colours.sweeperBrush),
                part(.round(ahead: Shape.brushAhead, across: across, radius: Shape.brushHubDiameter / 2),
                     from: Shape.brushTop, to: Shape.brushHubTop, Colours.sweeperGraphite),
            ]
        }
        let body = robotOutline(.sweeper, inset: 0).map {
            part($0, from: Shape.bodyBottom, to: Shape.bodyTop, Colours.sweeperBody)
        }
        let bumper = part(.box(from: Shape.front, to: Shape.bumperFront, width: Shape.bumperWidth),
                          from: Shape.bodyBottom, to: Shape.bumperTop, Colours.sweeperBlack)
        let bars = Shape.barsAcross.map { across in
            part(.box(from: Shape.bumperFront, to: Shape.barFront, across: across, width: Shape.barWidth),
                 from: Shape.bodyBottom, to: Shape.bumperTop, Colours.sweeperBody)
        }
        let rear = OutlinePiece.rounded(from: Shape.back, to: Shape.housingFront, width: Shape.width,
                                        corner: Shape.corner, roundsBack: true, roundsFront: false).map {
            part($0, from: Shape.bodyTop, to: Shape.housingTop, housing)
        }
        let grille = part(.box(from: Shape.housingFront, to: Shape.grilleFront, width: Shape.grilleWidth),
                          from: Shape.grilleBottom, to: Shape.grilleTop, Colours.sweeperGrille)
        let beaconBase = part(.round(ahead: Shape.beaconAhead, radius: Shape.beaconBaseDiameter / 2),
                              from: Shape.housingTop, to: Shape.beaconBaseTop, Colours.sweeperBlack)
        let beacon = part(.round(ahead: Shape.beaconAhead, radius: Shape.beaconDiameter / 2),
                          from: Shape.beaconBaseTop, to: Shape.beaconTop, Colours.sweeperBeacon)
        let panel = part(.box(from: Shape.panelBack, to: Shape.panelFront, width: Shape.panelWidth),
                         from: Shape.bodyTop, to: Shape.panelTop, Colours.sweeperGraphite)
        let light = part(.box(from: Shape.lightBack, to: Shape.lightFront, width: Shape.lightWidth),
                         from: Shape.panelTop, to: Shape.lightTop, Colours.glow, kind: .robotLight)
        let wheels = [-1.0, 1].flatMap { side in
            let axle = Shape.wheelBottom + Shape.wheelDiameter / 2
            return [
                part(.wheel(ahead: Shape.wheelAhead, across: side * Shape.wheelAcross,
                            diameter: Shape.wheelDiameter, width: Shape.wheelWidth),
                     from: Shape.wheelBottom, to: Shape.wheelBottom + Shape.wheelDiameter, Colours.sweeperWheel),
                part(.wheel(ahead: Shape.wheelAhead, across: side * Shape.wheelHubAcross,
                            diameter: Shape.wheelHubDiameter, width: Shape.wheelHubDepth),
                     from: axle - Shape.wheelHubDiameter / 2, to: axle + Shape.wheelHubDiameter / 2,
                     Colours.sweeperWheelHub),
            ]
        }

        return brushes + body + [bumper] + bars + rear + [grille, beaconBase, beacon, panel, light] + wheels
    }

    /// The slim robot standing at `robot` and facing `heading`, with its shell
    /// and its lid in the colours given and every other part in its own.
    private static func slim(shell shellColour: SceneColour, lid lidColour: SceneColour, at robot: HomePoint,
                             heading: Double) -> [SceneSolid] {
        typealias Shape = SlimShape
        func part(_ piece: OutlinePiece, from bottom: Double, to top: Double, _ colour: SceneColour,
                  kind: SceneSolid.Kind = .robotBody) -> SceneSolid {
            placed(piece, kind, at: robot, heading: heading, from: bottom, to: top, colour)
        }

        let outline = robotOutline(.slim, inset: 0)
        let base = outline.map { part($0, from: Shape.baseBottom, to: Shape.baseTop, Colours.slimBase) }
        let shell = outline.map { part($0, from: Shape.baseTop, to: Shape.shellTop, shellColour) }
        let lid = OutlinePiece.rounded(from: Shape.lidBack, to: Shape.lidFront, width: Shape.lidWidth,
                                       corner: Shape.lidCorner, roundsBack: true).map {
            part($0, from: Shape.shellTop, to: Shape.lidTop, lidColour)
        }
        let camera = part(.box(from: Shape.cameraBack, to: Shape.cameraFront, width: Shape.cameraWidth),
                          from: Shape.cameraBottom, to: Shape.cameraTop, Colours.slimCamera)
        let lens = part(.box(from: Shape.cameraFront, to: Shape.lensFront, width: Shape.lensWidth),
                        from: Shape.lensBottom, to: Shape.lensTop, Colours.slimLens)
        let light = part(.box(from: Shape.lightBack, to: Shape.lightFront, width: Shape.lightWidth),
                         from: Shape.shellTop, to: Shape.lightTop, Colours.glow, kind: .robotLight)
        let button = part(.round(ahead: Shape.buttonAhead, radius: Shape.buttonDiameter / 2),
                          from: Shape.lidTop, to: Shape.buttonTop, Colours.slimButton)

        return base + shell + lid + [camera, lens, light, button]
    }

    /// The scrubber standing at `robot` and facing `heading`, with its water
    /// tank in the colour `tankColour` and every other part in its own.
    private static func scrubber(tank tankColour: SceneColour, at robot: HomePoint, heading: Double) -> [SceneSolid] {
        typealias Shape = ScrubberShape
        func part(_ piece: OutlinePiece, from bottom: Double, to top: Double, _ colour: SceneColour,
                  kind: SceneSolid.Kind = .robotBody) -> SceneSolid {
            placed(piece, kind, at: robot, heading: heading, from: bottom, to: top, colour)
        }

        let pad = part(.round(ahead: Shape.padAhead, radius: Shape.padDiameter / 2),
                       from: Shape.padBottom, to: Shape.padTop, Colours.scrubberPad)
        let padDrive = part(.round(ahead: Shape.padAhead, radius: Shape.padDriveDiameter / 2),
                            from: Shape.padTop, to: Shape.padDriveTop, Colours.scrubberGraphite)
        let rubber = part(.box(from: Shape.rubberBack, to: Shape.squeegeeFront, width: Shape.rubberWidth),
                          from: Shape.rubberBottom, to: Shape.rubberTop, Colours.scrubberBlack)
        let squeegee = part(.box(from: Shape.squeegeeBack, to: Shape.squeegeeFront, width: Shape.squeegeeWidth),
                            from: Shape.rubberTop, to: Shape.squeegeeTop, Colours.scrubberSqueegee)

        let outline = robotOutline(.scrubber, inset: 0)
        let body = outline.map { part($0, from: Shape.bodyBottom, to: Shape.bodyTop, Colours.scrubberBody) }
        let seam = Shape.seamInsets.map { inset in
            part(.box(from: Shape.back + inset.ends, to: Shape.front - inset.ends, width: Shape.width - 2 * inset.sides),
                 from: Shape.bodyTop, to: Shape.seamTop, Colours.scrubberBlack)
        }
        let tank = outline.map { part($0, from: Shape.seamTop, to: Shape.tankTop, tankColour) }
        let cap = part(.round(ahead: Shape.capAhead, radius: Shape.capDiameter / 2),
                       from: Shape.tankTop, to: Shape.capTop, Colours.scrubberBody)
        let panel = part(.box(from: Shape.panelBack, to: Shape.panelFront, width: Shape.panelWidth),
                         from: Shape.tankTop, to: Shape.panelTop, Colours.scrubberBlack)
        let light = part(.box(from: Shape.lightBack, to: Shape.lightFront, width: Shape.lightWidth),
                         from: Shape.panelTop, to: Shape.lightTop, Colours.glow, kind: .robotLight)
        let sensor = part(.box(from: Shape.front, to: Shape.sensorFront, width: Shape.sensorWidth),
                          from: Shape.sensorBottom, to: Shape.sensorTop, Colours.scrubberBlack)
        // Each of these reaches right through the body and shows at both sides
        // of it, as the window and as its water.
        let windows = part(.box(from: Shape.windowBack, to: Shape.windowFront, width: Shape.windowWidth),
                           from: Shape.windowBottom, to: Shape.windowTop, Colours.scrubberWindow)
        let water = part(.box(from: Shape.waterBack, to: Shape.waterFront, width: Shape.waterWidth),
                         from: Shape.waterBottom, to: Shape.waterTop, Colours.scrubberWater)
        let wheels = [-1.0, 1].flatMap { side in
            let axle = Shape.wheelBottom + Shape.wheelDiameter / 2
            return [
                part(.wheel(ahead: Shape.wheelAhead, across: side * Shape.wheelAcross,
                            diameter: Shape.wheelDiameter, width: Shape.wheelWidth),
                     from: Shape.wheelBottom, to: Shape.wheelBottom + Shape.wheelDiameter, Colours.scrubberWheel),
                part(.wheel(ahead: Shape.wheelAhead, across: side * Shape.wheelHubAcross,
                            diameter: Shape.wheelHubDiameter, width: Shape.wheelHubDepth),
                     from: axle - Shape.wheelHubDiameter / 2, to: axle + Shape.wheelHubDiameter / 2,
                     Colours.scrubberWheelHub),
            ]
        }

        return [pad, padDrive, rubber, squeegee] + body + seam + tank
            + [cap, panel, light, sensor, windows, water] + wheels
    }

    /// The drum vacuum standing at `robot` and facing `heading`, with its lid in
    /// the colour `lidColour` and every other part in its own.
    private static func drumVac(lid lidColour: SceneColour, at robot: HomePoint, heading: Double) -> [SceneSolid] {
        typealias Shape = DrumVacShape
        func part(_ piece: OutlinePiece, from bottom: Double, to top: Double, _ colour: SceneColour,
                  kind: SceneSolid.Kind = .robotBody) -> SceneSolid {
            placed(piece, kind, at: robot, heading: heading, from: bottom, to: top, colour)
        }

        let ring = OutlinePiece.round(ahead: 0, radius: Shape.ringDiameter / 2)
        let lowerRing = part(ring, from: Shape.lowerRingBottom, to: Shape.lowerRingTop, Colours.drumVacBlack)
        let drum = robotOutline(.drumVac, inset: 0).map {
            part($0, from: Shape.lowerRingTop, to: Shape.drumTop, Colours.drumVacBody)
        }
        let upperRing = part(ring, from: Shape.drumTop, to: Shape.upperRingTop, Colours.drumVacBlack)
        let lid = part(.round(ahead: 0, radius: Shape.lidDiameter / 2),
                       from: Shape.upperRingTop, to: Shape.lidTop, lidColour)
        let cap = part(.round(ahead: Shape.capAhead, radius: Shape.capDiameter / 2),
                       from: Shape.lidTop, to: Shape.capTop, Colours.drumVacGraphite)
        let light = part(.box(from: Shape.lightBack, to: Shape.lightFront, width: Shape.lightWidth),
                         from: Shape.lidTop, to: Shape.lightTop, Colours.glow, kind: .robotLight)
        let nozzle = part(.box(from: Shape.nozzleBack, to: Shape.nozzleFront, width: Shape.nozzleWidth),
                          from: Shape.nozzleBottom, to: Shape.nozzleTop, Colours.drumVacGraphite)
        let plate = part(.box(from: Shape.plateBack, to: Shape.plateFront, width: Shape.plateWidth),
                         from: Shape.nozzleTop, to: Shape.plateTop, Colours.drumVacPlate)
        let hose = Shape.hoseBalls.map { ball in
            part(.ball(ahead: ball.ahead, across: ball.across, diameter: Shape.hoseDiameter),
                 from: ball.height - Shape.hoseDiameter / 2, to: ball.height + Shape.hoseDiameter / 2,
                 Colours.drumVacHose)
        }
        let clips = [-1.0, 1].map { side in
            part(.box(from: Shape.clipBack, to: Shape.clipFront, across: side * Shape.clipAcross, width: Shape.clipWidth),
                 from: Shape.clipBottom, to: Shape.clipTop, Colours.drumVacClip)
        }
        let wheels = [-1.0, 1].flatMap { side in
            let axle = Shape.wheelBottom + Shape.wheelDiameter / 2
            return [
                part(.wheel(ahead: Shape.wheelAhead, across: side * Shape.wheelAcross,
                            diameter: Shape.wheelDiameter, width: Shape.wheelWidth),
                     from: Shape.wheelBottom, to: Shape.wheelBottom + Shape.wheelDiameter, Colours.drumVacWheel),
                part(.wheel(ahead: Shape.wheelAhead, across: side * Shape.wheelHubAcross,
                            diameter: Shape.wheelHubDiameter, width: Shape.wheelHubDepth),
                     from: axle - Shape.wheelHubDiameter / 2, to: axle + Shape.wheelHubDiameter / 2,
                     Colours.drumVacWheelHub),
            ]
        }

        return [lowerRing] + drum + [upperRing, lid, cap, light, nozzle, plate] + hose + clips + wheels
    }

    /// The solid standing on `piece` between two heights, with `piece` placed
    /// from `origin` and turned to `heading`.
    private static func placed(_ piece: OutlinePiece, _ kind: SceneSolid.Kind, at origin: HomePoint, heading: Double,
                               from bottom: Double, to top: Double, _ colour: SceneColour) -> SceneSolid {
        let spot = origin + HomePoint(angle: heading) * piece.ahead + HomePoint(angle: heading + .pi / 2) * piece.across
        return SceneSolid(kind: kind, shape: piece.shape, centre: ScenePoint(spot, height: (bottom + top) / 2),
                          size: ScenePoint(x: piece.length, y: top - bottom, z: piece.width), yaw: heading, colour: colour)
    }

    /// One box, cylinder, ball or wheel of an outline on the floor, the robot's or
    /// the dock's, placed by how far its middle is ahead of the point the outline
    /// is measured from and to the right of it.
    private struct OutlinePiece {
        let shape: SceneSolid.Shape
        let ahead: Double
        let across: Double
        let length: Double
        let width: Double

        static func box(ahead: Double, across: Double = 0, length: Double, width: Double) -> OutlinePiece {
            OutlinePiece(shape: .box, ahead: ahead, across: across, length: length, width: width)
        }

        /// A box reaching from `back` to `front` ahead.
        static func box(from back: Double, to front: Double, across: Double = 0, width: Double) -> OutlinePiece {
            .box(ahead: (back + front) / 2, across: across, length: front - back, width: width)
        }

        static func round(ahead: Double, across: Double = 0, radius: Double) -> OutlinePiece {
            OutlinePiece(shape: .cylinder, ahead: ahead, across: across, length: 2 * radius, width: 2 * radius)
        }

        static func ball(ahead: Double, across: Double, diameter: Double) -> OutlinePiece {
            OutlinePiece(shape: .sphere, ahead: ahead, across: across, length: diameter, width: diameter)
        }

        /// A wheel standing on its edge, which rolls the way the outline faces.
        static func wheel(ahead: Double, across: Double, diameter: Double, width: Double) -> OutlinePiece {
            OutlinePiece(shape: .wheel, ahead: ahead, across: across, length: diameter, width: width)
        }

        /// The pieces that fill a rectangle reaching from `back` to `front`,
        /// `width` across, with its corners rounded to a radius of `corner`:
        /// its back ones when `roundsBack` is set and its front ones when
        /// `roundsFront` is.
        static func rounded(from back: Double, to front: Double, width: Double, corner: Double,
                            roundsBack: Bool, roundsFront: Bool = true) -> [OutlinePiece] {
            let side = width / 2 - corner
            let fullFrom = roundsBack ? back + corner : back, fullTo = roundsFront ? front - corner : front
            return [
                .box(from: back, to: front, width: 2 * side),
                .box(from: fullFrom, to: fullTo, width: width),
            ] + ((roundsBack ? [fullFrom] : []) + (roundsFront ? [fullTo] : [])).flatMap { ahead in
                [-side, side].map { .round(ahead: ahead, across: $0, radius: corner) }
            }
        }
    }

    /// The boxes and cylinders that together fill the outline of `shape`,
    /// pulled in by `inset` on every side: the outlines `RobotTopArt` draws,
    /// each as large as fits inside `HomeWorld.robotRadius`. The sweeper's is
    /// its body alone, without the brushes and wheels that stand out past it, the
    /// scrubber's is its body without its pad, squeegee and wheels, and the drum
    /// vacuum's is its drum alone.
    private static func robotOutline(_ shape: BodyShape, inset: Double) -> [OutlinePiece] {
        switch shape {
        case .round:
            return [.round(ahead: 0, radius: 15.5 - inset)]
        case .squareFront:
            // A half circle behind, straight sides, and a flat front with
            // small round corners.
            let half = 11.8 - inset, front = 12.2 - inset, corner = 2.5 - inset
            let middle = -1.0
            let shoulder = front - corner
            return [
                .round(ahead: middle, radius: half),
                .box(ahead: (middle + shoulder) / 2, length: shoulder - middle, width: 2 * half),
                .box(ahead: front - corner / 2, length: corner, width: 2 * (half - corner)),
                .round(ahead: shoulder, across: -(half - corner), radius: corner),
                .round(ahead: shoulder, across: half - corner, radius: corner),
            ]
        case .compact:
            // A cross of two boxes with a round corner in each of its four
            // gaps.
            let half = 13.0 - inset, corner = 5.9 - inset
            let straight = half - corner
            return [
                .box(ahead: 0, length: 2 * half, width: 2 * straight),
                .box(ahead: 0, length: 2 * straight, width: 2 * half),
            ] + [(-1.0, -1.0), (1, -1), (1, 1), (-1, 1)].map { ahead, across in
                .round(ahead: ahead * straight, across: across * straight, radius: corner)
            }
        case .sweeper:
            return OutlinePiece.rounded(from: SweeperShape.back + inset, to: SweeperShape.front - inset,
                                        width: SweeperShape.width - 2 * inset, corner: SweeperShape.corner - inset,
                                        roundsBack: true)
        case .slim:
            return OutlinePiece.rounded(from: SlimShape.back + inset, to: SlimShape.front - inset,
                                        width: SlimShape.width - 2 * inset, corner: SlimShape.corner - inset,
                                        roundsBack: true)
        case .scrubber:
            return OutlinePiece.rounded(from: ScrubberShape.back + inset, to: ScrubberShape.front - inset,
                                        width: ScrubberShape.width - 2 * inset, corner: ScrubberShape.corner - inset,
                                        roundsBack: true)
        case .drumVac:
            return [.round(ahead: 0, radius: DrumVacShape.drumDiameter / 2 - inset)]
        }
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

/// The self-emptying dock's sizes in home points: how far out from the middle of
/// the wall behind it each part reaches, how wide it is across, and how high.
/// The Camera view builds the dock from these, and `DockFromAbove` places the
/// parts seen from above by them.
enum DockShape {
    /// How far out the parked robot's centre is.
    static let parkedOut = 24.0
    /// Where everything starts: against the skirting board.
    static let back = 5.5

    // The charging pad. All of it is lower than the underside of the robot.
    static let padFront = 32.5
    static let padWidth = 42.0
    static let padHeight = 1.2
    static let padCorner = 4.0
    static var padMiddle: Double { (back + padFront) / 2 }
    /// The thin raised lines on the pad, two on each side.
    static let gripsAcross = [-16.0, -11, 11, 16]
    static let gripBack = 15.0
    static let gripFront = 29.0
    static let gripWidth = 1.0
    static let gripTop = 1.3
    /// The two gold contacts, side by side under the middle of the parked
    /// robot.
    static let contactsAcross = [-3.0, 3]
    static let contactLength = 9.0
    static let contactWidth = 3.0
    static let contactTop = 1.4
    static var contactBack: Double { parkedOut - contactLength / 2 }
    static var contactFront: Double { parkedOut + contactLength / 2 }

    // The opening under the tower, between its two legs.
    static let openingHeight = 21.0
    static let panelFront = 7.5
    static let legFront = 10.0
    /// How far across each leg starts. It ends at the tower's side.
    static let legInside = 19.0

    // The tower over it.
    static let towerFront = 14.0
    static let towerWidth = 46.0
    static let towerCorner = 4.0
    static let bodyTop = 46.0
    static let lidTop = 49.0
    static let lightWidth = 14.0
    static let lightBottom = 28.0
    static let lightTop = 30.5
    static let lightFront = 14.4
    static let doorLineWidth = 34.0
    static let doorLineBottom = 37.0
    static let doorLineTop = 37.6
    static let doorLineFront = 14.2
}

/// The sweeper's sizes in home points: how far ahead of its middle each part
/// reaches, less than 0 behind it, how far to each side of its middle and how
/// wide it is, and how high. The Camera view builds its body from these, and
/// `RobotTopArt` draws it from above by them.
enum SweeperShape {
    // The two brushes at the front, each with its hub.
    static let brushAhead = 8.2
    static let brushAcross = 7.9
    static let brushDiameter = 9.2
    static let brushBottom = 1.5
    static let brushTop = 2.4
    static let brushHubDiameter = 3.6
    static let brushHubTop = 2.8

    // The body.
    static let back = -12.5
    static let front = 9.0
    static let width = 17.0
    static let corner = 2.0
    static let bodyBottom = 2.8
    static let bodyTop = 11.0

    // The bumper on the body's front, as low as the body, and the bars that
    // stand out from it.
    static let bumperFront = 10.6
    static let bumperWidth = 15.0
    static let bumperTop = 5.8
    static let barsAcross = [-4.8, 0, 4.8]
    static let barWidth = 1.8
    static let barFront = 10.8

    // The housing on the back of the body, as wide as it is, and its grille.
    static let housingFront = -2.0
    static let housingTop = 16.5
    static let grilleFront = -1.7
    static let grilleWidth = 13.0
    static let grilleBottom = 12.0
    static let grilleTop = 15.5

    // The beacon on the housing.
    static let beaconAhead = -7.5
    static let beaconBaseDiameter = 4.0
    static let beaconBaseTop = 17.2
    static let beaconDiameter = 3.4
    static let beaconTop = 19.6

    // The panel on top of the body's front half, and the light on it.
    static let panelBack = 3.0
    static let panelFront = 8.8
    static let panelWidth = 11.0
    static let panelTop = 11.4
    static let lightBack = 7.7
    static let lightFront = 8.7
    static let lightWidth = 8.0
    static let lightTop = 11.8

    // The two wheels against the body's sides, and the hub on the outside of
    // each.
    static let wheelAhead = -6.0
    static let wheelAcross = 9.55
    static let wheelDiameter = 8.6
    static let wheelWidth = 2.1
    static let wheelBottom = 1.5
    static let wheelHubDiameter = 4.2
    static let wheelHubDepth = 0.2
    static var wheelHubAcross: Double { wheelAcross + (wheelWidth + wheelHubDepth) / 2 }
}

/// The slim robot's sizes in home points, measured the way `SweeperShape`'s
/// are, with every part centred across. The Camera view builds its body from
/// these, and `RobotTopArt` draws it from above by them.
enum SlimShape {
    // The base, and the shell on it in the same outline.
    static let back = -14.0
    static let front = 14.0
    static let width = 23.0
    static let corner = 6.0
    static let baseBottom = 1.5
    static let baseTop = 2.8
    static let shellTop = 6.4

    // The lid on the shell.
    static let lidBack = -12.5
    static let lidFront = 6.5
    static let lidWidth = 20.0
    static let lidCorner = 5.0
    static let lidTop = 6.8

    // The camera strip set into the shell's front, and the lens that stands out
    // from it.
    static let cameraBack = 13.8
    static let cameraFront = 14.2
    static let cameraWidth = 10.0
    static let cameraBottom = 3.1
    static let cameraTop = 5.6
    static let lensFront = 14.4
    static let lensWidth = 2.4
    static let lensBottom = 3.8
    static let lensTop = 5.0

    // The light, on the shell in front of the lid.
    static let lightBack = 8.4
    static let lightFront = 9.4
    static let lightWidth = 12.0
    static let lightTop = 6.8

    // The button on the lid, higher than everything else.
    static let buttonAhead = -8.0
    static let buttonDiameter = 4.8
    static let buttonTop = 7.2
}

/// The scrubber's sizes in home points, measured the way `SweeperShape`'s are,
/// with every part but the wheels centred across. The Camera view builds its
/// body from these, and `RobotTopArt` draws it from above by them.
enum ScrubberShape {
    // The pad under the front, and the smaller disc on it that drives it.
    static let padAhead = 6.6
    static let padDiameter = 18.4
    static let padBottom = 1.5
    static let padTop = 2.2
    static let padDriveDiameter = 17.2
    static let padDriveTop = 4.6

    // The squeegee behind the body: a rubber edge on the floor and the bar on
    // it, level with each other at the front.
    static let squeegeeFront = -11.4
    static let rubberBack = -12.8
    static let rubberWidth = 18.8
    static let rubberBottom = 1.5
    static let rubberTop = 2.7
    static let squeegeeBack = -12.4
    static let squeegeeWidth = 18.0
    static let squeegeeTop = 3.6

    // The body, the dark seam on it, and the water tank on that in the body's
    // outline again.
    static let back = -11.0
    static let front = 9.0
    static let width = 16.0
    static let corner = 3.5
    static let bodyBottom = 3.0
    static let bodyTop = 11.5
    static let seamTop = 12.0
    static let tankTop = 17.4

    /// How far in from the body's ends and sides each box of the seam is. The
    /// seam is a slit so low that three boxes stepping round the corners show
    /// as the body's outline set in by 0.5.
    static let seamInsets: [(ends: Double, sides: Double)] = [(0.5, 1.9), (1.1, 1.1), (1.9, 0.5)]

    // The filler cap on the tank, higher than everything else.
    static let capAhead = -5.5
    static let capDiameter = 6.4
    static let capTop = 18.6

    // The panel on the tank's front half, and the light on it.
    static let panelBack = 2.2
    static let panelFront = 8.8
    static let panelWidth = 8.0
    static let panelTop = 17.8
    static let lightBack = 7.7
    static let lightFront = 8.7
    static let lightWidth = 6.0
    static let lightTop = 18.2

    // The sensor on the body's front.
    static let sensorFront = 9.2
    static let sensorWidth = 6.0
    static let sensorBottom = 6.0
    static let sensorTop = 9.0

    // The window in each side of the body and the water in it, both as wide as
    // from one side's to the other's.
    static let windowBack = -2.2
    static let windowFront = 5.2
    static let windowWidth = 16.4
    static let windowBottom = 5.2
    static let windowTop = 10.6
    static let waterBack = -1.7
    static let waterFront = 4.7
    static let waterWidth = 16.8
    static let waterBottom = 5.7
    static let waterTop = 9.0

    // The two wheels against the body's sides, and the hub on the outside of
    // each.
    static let wheelAhead = -6.5
    static let wheelAcross = 9.1
    static let wheelDiameter = 7.4
    static let wheelWidth = 2.2
    static let wheelBottom = 1.5
    static let wheelHubDiameter = 3.6
    static let wheelHubDepth = 0.2
    static var wheelHubAcross: Double { wheelAcross + (wheelWidth + wheelHubDepth) / 2 }
}

/// The drum vacuum's sizes in home points, measured the way `SweeperShape`'s
/// are, with every part centred across unless it says how far to the side it is.
/// The Camera view builds its body from these, and `RobotTopArt` draws it from
/// above by them.
enum DrumVacShape {
    // The drum on the robot's middle, standing on one ring and under another.
    static let ringDiameter = 19.8
    static let lowerRingBottom = 2.5
    static let lowerRingTop = 4.5
    static let drumDiameter = 19.0
    static let drumTop = 13.2
    static let upperRingTop = 14.2

    // The lid on the upper ring, and the motor cap on it, higher than
    // everything else.
    static let lidDiameter = 18.4
    static let lidTop = 16.6
    static let capAhead = -1.0
    static let capDiameter = 9.0
    static let capTop = 18.6

    // The light, on the front of the lid.
    static let lightBack = 7.7
    static let lightFront = 8.7
    static let lightWidth = 4.0
    static let lightTop = 17.0

    // The nozzle in front of the drum, and the plate on it.
    static let nozzleBack = 9.4
    static let nozzleFront = 13.5
    static let nozzleWidth = 17.0
    static let nozzleBottom = 1.5
    static let nozzleTop = 4.2
    static let plateBack = 10.2
    static let plateFront = 12.8
    static let plateWidth = 15.0
    static let plateTop = 4.6

    /// The hose, as balls that overlap so it looks ribbed: how far ahead and to
    /// the right the middle of each is, and how high, from the drum down to the
    /// nozzle.
    static let hoseBalls: [(ahead: Double, across: Double, height: Double)] = [
        (9.7, 2.4, 10.8), (11.4, 2.2, 10.4), (12.4, 1.7, 8.8), (12.6, 1, 7), (12.3, 0.4, 5.6),
    ]
    static let hoseDiameter = 3.4

    // The clip that holds the lid to the drum on each side.
    static let clipBack = -1.5
    static let clipFront = 1.5
    static let clipAcross = 9.5
    static let clipWidth = 1.4
    static let clipBottom = 11.4
    static let clipTop = 15.2

    // The two big wheels at the drum's sides, and the hub on the outside of
    // each.
    static let wheelAhead = -6.5
    static let wheelAcross = 9.8
    static let wheelDiameter = 10.0
    static let wheelWidth = 2.4
    static let wheelBottom = 1.5
    static let wheelHubDiameter = 5.0
    static let wheelHubDepth = 0.2
    static var wheelHubAcross: Double { wheelAcross + (wheelWidth + wheelHubDepth) / 2 }
}

/// Where each part of the dock is in a picture of it from above, with the wall
/// along the picture's left edge. The tower is drawn deeper than it is, so it
/// and the pad both show at any size.
struct DockFromAbove: Equatable {
    /// The top of the tower, from the wall out.
    let tower: CGRect
    /// The teal light, at the tower's front edge.
    let light: CGRect
    /// The part of the charging pad in front of the tower.
    let pad: CGRect
    let contacts: [CGRect]

    /// How much of the picture's depth the tower takes, and how much its
    /// light does.
    private static let towerShare = 0.4
    private static let lightShare = 0.12

    init(in frame: CGRect) {
        let front = frame.minX + frame.width * Self.towerShare
        let acrossScale = frame.height / DockShape.towerWidth
        let padScale = (frame.maxX - front) / (DockShape.padFront - DockShape.towerFront)

        /// The rectangle from `left` to `right`, `width` home points across
        /// and `across` of them off the dock's middle.
        func strip(from left: Double, to right: Double, across: Double = 0, width: Double) -> CGRect {
            CGRect(x: left, y: frame.midY + (across - width / 2) * acrossScale,
                   width: right - left, height: width * acrossScale)
        }

        tower = strip(from: frame.minX, to: front, width: DockShape.towerWidth)
        light = strip(from: front - frame.width * Self.lightShare, to: front, width: DockShape.lightWidth)
        pad = strip(from: front, to: frame.maxX, width: DockShape.padWidth)
        contacts = DockShape.contactsAcross.map { across in
            strip(from: front + (DockShape.contactBack - DockShape.towerFront) * padScale,
                  to: front + (DockShape.contactFront - DockShape.towerFront) * padScale,
                  across: across, width: DockShape.contactWidth)
        }
    }
}

/// The shots the Camera view cuts between while auto clean runs, like a little
/// film, and how far it has glided between the robot's eye and the follow
/// camera.
///
/// The view glides out to the follow camera as auto clean starts. From there
/// the shots go round in order, follow, corner, eye and follow again, each for
/// its own while and each an instant cut from the last. Three things cut in
/// with a fresh follow shot: the robot leaving the room a corner shot is of,
/// the robot staying out of that corner's sight behind furniture, and the trip
/// home, which keeps that shot until the robot is docked. The corner shot is
/// left out where no corner sees the robot, and in the aisles, whose shelves
/// would soon hide it. Once auto clean ends the view belongs in the robot's
/// eye: it glides back there from the follow camera and cuts from the other
/// shots.
///
/// Told the robot's planned route, it cuts to a corner only when that will see
/// the robot for the next `lookAhead` too, so a corner shot is never over as
/// soon as it began. The follow shot goes on for up to `longestWait` until one
/// does.
///
/// It holds no clock of its own. The time it goes by is how long the robot has
/// driven on auto clean, which stands still while the clean is paused.
struct AutoCleanFilm: Equatable {
    enum Shot: Equatable {
        /// From behind and above the robot.
        case follow
        /// From high up at `spot`, in the corner of `room` that was the
        /// farthest from the robot of those fit to film it when the shot began.
        case corner(room: RoomKind, spot: HomePoint)
        /// From the robot's own eye.
        case eye

        /// How long the shot shows before the next.
        var duration: TimeInterval {
            switch self {
            case .follow: 6
            case .corner: 5
            case .eye: 4
            }
        }
    }

    /// The shot now showing, or nil while auto clean is off.
    private(set) var shot: Shot?
    /// How far the view has glided, as `CameraScene.glided` says. Unset until
    /// the first frame, which starts where the view belongs with no glide.
    private var glide: Double?
    /// The time auto clean had been running when the shot began.
    private var shotStart: TimeInterval = 0

    /// When the corner shot now showing lost sight of the robot, or nil while
    /// it sees it.
    private var hiddenSince: TimeInterval?

    /// How long the robot may be out of a corner shot's sight before the film
    /// cuts away.
    static let longestHidden: TimeInterval = 0.5

    /// How much of the robot's way ahead a corner must see before the film
    /// cuts to it.
    static let lookAhead: TimeInterval = 1.5

    /// How much longer than its own while a follow shot goes on for want of a
    /// corner that sees enough of the way ahead.
    static let longestWait: TimeInterval = 4

    /// The farthest apart two points looked at on the way ahead are.
    private static let lookSpacing = 8.0

    /// Whether a camera in the corner of `room` sees the robot well enough for
    /// a corner shot: everywhere but in the aisles, where the shelf units
    /// would hide it.
    static func hasCornerShot(in room: RoomKind) -> Bool { room != .aisles }

    /// Whether the camera is behind the robot, at the follow camera or gliding
    /// to it or back.
    var isBehindRobot: Bool { (glide ?? 0) > 0 }

    /// Whether the robot's body is in the picture: whenever the view is not
    /// from its eye.
    var isRobotShowing: Bool {
        if case .corner = shot { return true }
        return isBehindRobot
    }

    /// Moves the film on to where auto clean has been running for `time`
    /// seconds, or is off when that is nil, with the robot at `robot`.
    /// `elapsed` is how long the last frame showed, for the glide. With
    /// Reduce Motion on the glide is a cut too. `route` is the points the robot
    /// is still to pass, or nil to choose a corner only by where it is now.
    mutating func advance(to time: TimeInterval?, robot: HomePoint, route: [HomePoint]? = nil, isOnTripHome: Bool,
                          elapsed: TimeInterval, reduceMotion: Bool, in plan: FloorPlan) {
        let before = shot
        chooseShot(at: time, robot: robot, route: route, isOnTripHome: isOnTripHome, in: plan)
        let isFollowing = shot == .follow
        switch (before, shot) {
        case (_, .corner), (_, .eye):
            glide = 0
        case (.corner, .follow), (.eye, .follow):
            glide = 1
        default:
            glide = CameraScene.glided(from: glide ?? (isFollowing ? 1 : 0), isFollowing: isFollowing,
                                       elapsed: elapsed, reduceMotion: reduceMotion)
        }
    }

    private mutating func chooseShot(at time: TimeInterval?, robot: HomePoint, route: [HomePoint]?, isOnTripHome: Bool,
                                     in plan: FloorPlan) {
        guard let time else {
            shot = nil
            return
        }
        let room = plan.room(containing: robot)
        var hasLostRobot = false
        if case .corner(let filmed, let spot) = shot {
            hiddenSince = CameraScene.isRobotSeen(at: robot, from: spot, in: plan) ? nil : hiddenSince ?? time
            let hidden = hiddenSince.map { time - $0 } ?? 0
            hasLostRobot = filmed != room?.kind || hidden >= Self.longestHidden
        } else {
            hiddenSince = nil
        }
        // A time before the shot began is that of a new auto clean.
        guard var current = shot, !isOnTripHome, !hasLostRobot, time >= shotStart else {
            shot = .follow
            shotStart = time
            return
        }
        round: while time - shotStart >= current.duration {
            var end = shotStart + current.duration
            switch current {
            case .follow:
                // Going by the way ahead from here, the next shot begins here.
                if route != nil { end = time }
                if let room, Self.hasCornerShot(in: room.kind),
                   let farthest = CameraScene.farthestCornerSeeing(robot, in: room, of: plan) {
                    var spot: HomePoint? = farthest
                    if let route { spot = Self.corner(toFilm: robot, along: route, in: room, of: plan) }
                    if let spot {
                        current = .corner(room: room.kind, spot: spot)
                    } else if time - shotStart < current.duration + Self.longestWait {
                        // Looks again on the next frame.
                        break round
                    } else {
                        current = .eye
                    }
                } else {
                    // No corner to film from.
                    current = .eye
                }
            case .corner: current = .eye
            case .eye: current = .follow
            }
            shotStart = end
        }
        shot = current
    }

    /// The farthest corner of `room` that sees the robot at `robot` and all
    /// along the next `lookAhead` of its `route`, or nil when none does.
    private static func corner(toFilm robot: HomePoint, along route: [HomePoint], in room: HomeRoom,
                               of plan: FloorPlan) -> HomePoint? {
        guard let ahead = wayAhead(of: robot, along: route, in: room, of: plan) else { return nil }
        return CameraScene.farthestCornerSeeing(robot, goingOnTo: ahead, in: room, of: plan)
    }

    /// The points a robot at `robot` passes in the next `lookAhead` along
    /// `route`, close together and each of the route's own among them, or nil
    /// when the route is over sooner or leads out of `room`.
    private static func wayAhead(of robot: HomePoint, along route: [HomePoint], in room: HomeRoom,
                                 of plan: FloorPlan) -> [HomePoint]? {
        var points: [HomePoint] = []
        var from = robot
        var left = lookAhead * HomeWorld.driveSpeed
        for stop in route where left > 0 {
            let leg = stop - from
            let length = leg.length
            guard length > 0 else { continue }
            let driven = min(length, left)
            let looks = Int((driven / lookSpacing).rounded(.up))
            for look in 1...looks {
                let point = from + leg * (driven / length * Double(look) / Double(looks))
                guard plan.room(containing: point)?.kind == room.kind else { return nil }
                points.append(point)
            }
            left -= driven
            from = stop
        }
        return left > 0 ? nil : points
    }

    /// Where the camera is for the shot now showing, with the robot at `robot`
    /// and the view swung round to `heading`. From behind, it sits `back` from
    /// the robot, or as far as it can when that is nil.
    func pose(robot: HomePoint, heading: Double, back: Double? = nil, in plan: FloorPlan) -> CameraPose {
        if case .corner(_, let spot) = shot {
            return CameraScene.cornerPose(at: spot, watching: robot)
        }
        return CameraScene.cameraPose(robot: robot, heading: heading, glide: glide ?? 0, back: back, in: plan)
    }
}

/// The pull of a critically damped spring: it sets off gently, settles gently,
/// and from a standstill never goes past where it is headed. It keeps its speed
/// from one frame to the next, so a change of target bends the movement rather
/// than starting it afresh.
struct SettlingSpring: Equatable {
    /// How fast it is moving, in units a second.
    private(set) var speed = 0.0

    /// How far it moves in `elapsed` seconds toward a target `gap` away. The
    /// greater `quickness`, the sooner it gets there. The movement is worked
    /// out exactly, so it is the same at any frame rate.
    mutating func move(across gap: Double, quickness: Double, elapsed: TimeInterval) -> Double {
        guard elapsed > 0 else { return 0 }
        let decay = exp(-quickness * elapsed)
        let push = (speed - quickness * gap) * elapsed
        speed = (speed - quickness * push) * decay
        return gap + (push - gap) * decay
    }

    /// Brings it to a stop where it is.
    mutating func stop() { speed = 0 }

    /// Takes away any speed in the positive direction.
    mutating func stopGoingUp() { speed = min(speed, 0) }
}

/// A heading that eases after another by the shortest way round, up to a top
/// speed, and comes to rest exactly on it.
struct EasedTurn: Equatable {
    /// How soon it gets round, as `SettlingSpring` says.
    let quickness: Double
    /// The fastest it turns, in radians a second.
    let topSpeed: Double
    /// The way it points now, in radians.
    private(set) var heading: Double
    private var spring = SettlingSpring()

    /// Close enough to the target, and slow enough, to come to rest on it
    /// without the step being seen, in radians and radians a second.
    private static let restingGap = 1e-4
    private static let restingSpeed = 1e-3

    init(heading: Double, quickness: Double, topSpeed: Double) {
        self.heading = heading
        self.quickness = quickness
        self.topSpeed = topSpeed
    }

    /// The robot's own body, turning at up to 500° a second.
    static func body(heading: Double) -> EasedTurn {
        EasedTurn(heading: heading, quickness: 12, topSpeed: 500 * .pi / 180)
    }

    /// The view while auto clean drives, softer than the body and turning at
    /// up to 180° a second.
    static func view(heading: Double) -> EasedTurn {
        EasedTurn(heading: heading, quickness: 6, topSpeed: .pi)
    }

    /// How fast it is turning, in radians a second.
    var speed: Double { spring.speed }

    /// Turns toward `target` for `elapsed` seconds, carrying on from the speed
    /// it already has.
    mutating func turn(toward target: Double, elapsed: TimeInterval) {
        guard elapsed > 0 else { return }
        let gap = remainder(target - heading, 2 * Double.pi)
        // Pulled from no farther off than this, the spring never gets past its
        // top speed.
        let pull = 2 * topSpeed / quickness
        heading += spring.move(across: min(max(gap, -pull), pull), quickness: quickness, elapsed: elapsed)
        if abs(remainder(target - heading, 2 * Double.pi)) < Self.restingGap, abs(speed) < Self.restingSpeed {
            point(at: target)
        }
    }

    /// Points it at `heading` at once and at rest.
    mutating func point(at heading: Double) {
        self.heading = heading
        spring.stop()
    }
}

/// What the Camera view eases between the robot's real moves: the way its body
/// is drawn, the way the view looks, and how far behind the robot the follow
/// camera sits. The robot itself turns a corner of its route all at once; none
/// of this changes where it drives.
///
/// While the player steers, the view swings after the robot at
/// `CameraScene.swingRate` instead of easing. Either way of turning goes on
/// from where the other left the view.
struct EasedMotion: Equatable {
    private var body: EasedTurn
    private var view: EasedTurn
    /// How far behind the robot the follow camera sits, or nil while the view
    /// is not from there.
    private(set) var followBack: Double?
    private var backSpring = SettlingSpring()

    /// How soon the follow camera comes in, and how much more gently it moves
    /// back out. Coming in is quicker than the view turns, so it is mostly in
    /// by the time the view meets what is in the way.
    private static let comingInQuickness = 12.0
    private static let movingOutQuickness = 4.0

    /// Everything at rest, facing `heading`.
    init(heading: Double) {
        body = .body(heading: heading)
        view = .view(heading: heading)
    }

    /// The way the robot's body is drawn facing.
    var bodyHeading: Double { body.heading }
    /// The way the view looks.
    var viewHeading: Double { view.heading }

    /// Moves everything on by `elapsed` seconds, with the robot now at `robot`
    /// facing `heading`. `isBehindRobot` says whether the view is from the
    /// follow camera, or gliding to it or back; a cut to it starts it where it
    /// belongs.
    mutating func advance(robot: HomePoint, heading: Double, isAutoCleaning: Bool, isBehindRobot: Bool,
                          elapsed: TimeInterval, in plan: FloorPlan) {
        body.turn(toward: heading, elapsed: elapsed)
        if isAutoCleaning {
            view.turn(toward: heading, elapsed: elapsed)
        } else {
            view.point(at: CameraScene.swung(from: view.heading, toward: heading, elapsed: elapsed))
        }
        guard isBehindRobot else {
            followBack = nil
            backSpring.stop()
            return
        }
        moveFollowCamera(robot: robot, heading: heading, elapsed: elapsed, in: plan)
    }

    /// Eases the follow camera toward the least room it has on the way round
    /// to `heading`, and never lets it be farther back than it may be now.
    private mutating func moveFollowCamera(robot: HomePoint, heading: Double, elapsed: TimeInterval, in plan: FloorPlan) {
        let target = CameraScene.leastFollowBack(robot: robot, turningFrom: view.heading, to: heading, in: plan)
        guard let back = followBack else {
            followBack = target
            return
        }
        let gap = target - back
        let moved = max(back + backSpring.move(across: gap, quickness: gap < 0 ? Self.comingInQuickness : Self.movingOutQuickness,
                                               elapsed: elapsed), 0)
        let limit = CameraScene.followBack(robot: robot, heading: view.heading, in: plan)
        if moved > limit { backSpring.stopGoingUp() }
        followBack = min(moved, limit)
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
