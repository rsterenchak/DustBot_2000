//
//  MapView.swift
//  DustBot
//

import SwiftUI

/// Where the home sits on the screen: the floor plan scaled to fit an area
/// and centred in it, with the conversions between screen and home points.
struct MapLayout: Equatable {
    /// Screen points per home point.
    let scale: Double
    /// Where the home's top-left corner lands on the screen.
    let origin: CGPoint
    let planSize: HomePoint

    /// Fits a plan of `planSize` home points inside `area`, as large as it
    /// goes without stretching, centred in whichever direction has room over.
    init(planSize: HomePoint, fitting area: CGRect) {
        let scale = max(0, min(area.width / planSize.x, area.height / planSize.y))
        self.scale = scale
        self.planSize = planSize
        self.origin = CGPoint(
            x: area.midX - planSize.x * scale / 2,
            y: area.midY - planSize.y * scale / 2
        )
    }

    /// The part of a screen `size` large that the home is fitted into: what
    /// the pause and home buttons on the left and the camera button on the
    /// right leave, so none of them ever covers the home. The room for the
    /// home button is kept even while it is away, so the home never moves.
    static func area(in size: CGSize) -> CGRect {
        let left = CleanButtonsLayout.margin + CleanButtonsLayout.map.size.width + 8
        let right: CGFloat = 176
        let vertical: CGFloat = 16
        return CGRect(x: left, y: vertical, width: max(0, size.width - left - right),
                      height: max(0, size.height - 2 * vertical))
    }

    /// The home's outline on the screen.
    var homeFrame: CGRect {
        CGRect(x: origin.x, y: origin.y, width: planSize.x * scale, height: planSize.y * scale)
    }

    func screenPoint(for point: HomePoint) -> CGPoint {
        CGPoint(x: origin.x + point.x * scale, y: origin.y + point.y * scale)
    }

    func homePoint(for point: CGPoint) -> HomePoint {
        guard scale > 0 else { return .zero }
        return HomePoint(x: (point.x - origin.x) / scale, y: (point.y - origin.y) / scale)
    }

    /// Whether a touch at `point` landed inside the home.
    func isInsideHome(_ point: CGPoint) -> Bool {
        homeFrame.contains(point)
    }
}

/// What a touch on the map does to the robot, kept apart from the drawing so
/// it can be checked without a screen.
enum MapTouch {
    /// Sends the robot along a route to the touched spot. A spot the robot
    /// cannot stand on, such as the middle of the sofa, becomes the nearest
    /// floor it can reach. Returns where the robot is now heading, or nil
    /// when there is no way there and nothing changed. A parked robot leaves
    /// its dock for the spot; one that is off duty stays on it.
    @discardableResult
    static func send(_ world: HomeWorld, to spot: HomePoint) -> HomePoint? {
        guard !world.isOffDuty, world.go(to: spot) else { return nil }
        return destination(in: world)
    }

    /// The spot the teal ring marks: the end of the route the player or auto
    /// clean sent the robot on. Nil once the robot gets there, while it drives freely, and
    /// while it heads home, since the dock itself marks that end.
    static func destination(in world: HomeWorld) -> HomePoint? {
        guard case .route(let points) = world.driving else { return nil }
        return points.last
    }
}

/// The Map view: the whole home from above, drawn from the same `HomeWorld`
/// the Camera view reads. Mess still on the floor shows as brown crumbs and
/// cleaned floor as a pale band, with a sticky spill as a honey puddle and the
/// prints it leaves lying over it, and the robot at the end of it in its own
/// outline, turned the way it is driving, the window of its dust bin on its lid,
/// which empties once the clean ends on its dock. While the
/// hint shows, a teal ring pulses around each crumb left, and once no mess is
/// left the home button glows teal. While the way home is shown, the
/// button's rings and a teal ring around the dock pulse together. Catching the last mess sweeps sparkles
/// across the view, under the controls, and pops the reward parcel in beside
/// the dock, ringed in teal.
///
/// Touching a floor spot rings it in teal and the robot drives a dotted route
/// there. Top left are the pause button and, while the robot is off its dock,
/// the home button, which sends it back there; top right, a small
/// picture of the camera view goes back to steering. No text. While the clean
/// is paused the map takes no touches.
struct MapView: View {
    let world: HomeWorld
    let pause: CleanPause
    let model: RobotModel
    /// The robot's colour, its shell painted as every picture of it is.
    var colour: RobotColour = .white
    let onPause: () -> Void
    let onShowCamera: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            let layout = MapLayout(planSize: world.plan.size, fitting: MapLayout.area(in: geometry.size))

            ZStack(alignment: .top) {
                homeCanvas(layout: layout)
                    .contentShape(Rectangle())
                    .gesture(SpatialTapGesture().onEnded { tap in
                        guard !pause.isPaused, layout.isInsideHome(tap.location) else { return }
                        MapTouch.send(world, to: layout.homePoint(for: tap.location))
                    })
                    .accessibilityElement()
                    .accessibilityLabel("Map of the home")
                    .accessibilityAddTraits(.isImage)

                CelebrationSparkles(elapsed: world.timeSinceAllClean)

                HStack(alignment: .top) {
                    CleanButtons(world: world, layout: .map, onPause: onPause) { homeButton }
                    Spacer()
                    cameraButton
                }
                .padding(CleanButtonsLayout.margin)
            }
        }
        .background {
            LinearGradient(colors: [Color(hex: 0xF2F3F5), Color(hex: 0xD2D5DA)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        }
    }

    // MARK: - The home from above

    private func homeCanvas(layout: MapLayout) -> some View {
        // Everything the drawing needs is read here, in the body, so the map
        // redraws whenever the world changes.
        let hint = world.isHintShowing
        let wayHome = world.isShowingWayHome
        let still = reduceMotion
        let scene = MapScene(
            plan: world.plan,
            robot: world.robotPosition,
            heading: world.heading,
            shape: model.bodyShape,
            messes: world.restingMesses,
            pickUps: world.pickUpFlights,
            cleaned: world.cleanedRuns,
            route: world.plannedRoute,
            destination: MapTouch.destination(in: world),
            parcel: world.parcelSpot,
            parcelScale: world.parcelScale,
            trail: world.trailHome,
            binFill: world.binFill,
            colour: colour
        )
        return TimelineView(.animation(paused: !hint && !(wayHome && !still))) { timeline in
            let pulse = hint ? MessPulse.progress(at: timeline.date) : nil
            let dockPulse = wayHome ? DockPulse.progress(at: timeline.date, still: still) : nil
            Canvas { context, _ in
                context.translateBy(x: layout.origin.x, y: layout.origin.y)
                context.scaleBy(x: layout.scale, y: layout.scale)
                MapArt.draw(scene, pulse: pulse, dockPulse: dockPulse, in: context)
            }
        }
    }

    // MARK: - Controls

    private var homeButton: some View {
        Button {
            HomeButton.press(in: world)
        } label: {
            Image(systemName: "house")
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(Color(hex: 0x1E2227))
                .frame(width: CleanButtonsLayout.map.homeDiameter, height: CleanButtonsLayout.map.homeDiameter)
                .background {
                    Circle()
                        .fill(.ultraThinMaterial)
                        .overlay(Circle().fill(.white.opacity(0.78)))
                        .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1))
                        .shadow(color: .black.opacity(0.28), radius: 14, y: 4)
                }
                .homeHintGlow(world.isAllClean, pulsing: world.isShowingWayHome)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Send the robot home to its dock")
    }

    private var cameraButton: some View {
        Button(action: onShowCamera) {
            Canvas { context, size in
                context.scaleBy(x: size.width / 124, y: size.height / 80)
                CameraThumbnailArt.draw(in: context)
            }
            .frame(width: 124, height: 80)
            .padding(8)
            .background {
                RoundedRectangle(cornerRadius: 18)
                    .fill(.ultraThinMaterial)
                    .overlay(RoundedRectangle(cornerRadius: 18).fill(.white.opacity(0.78)))
                    .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.9), lineWidth: 1))
                    .shadow(color: .black.opacity(0.28), radius: 14, y: 4)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Back to the camera view")
    }
}

// MARK: - Drawing

/// The teal ring that pulses around the dock in the Map view and the mini map
/// while the way home is shown, in time with the home button's rings. It
/// grows from just outside the dock and fades as it goes, as the hint ring
/// does around leftover mess. With Reduce Motion on it holds still at its
/// start, fully seen.
enum DockPulse {
    /// The dock's size as the Map view draws it, in home points.
    static let mapDockSize = HomePoint(x: 22, y: 46)
    /// How far the Map view's ring grows over one pulse, in home points: as
    /// far as the hint ring round a crumb.
    static let mapGrowth = 18.0
    /// How far the mini map's ring grows over one pulse, in screen points.
    static let miniMapGrowth = 7.0
    /// The mini map's ring at the start of a pulse, in screen points: just
    /// outside its small dock square.
    static let miniMapStartRadius = 7.0

    /// How far through its pulse the ring is at `time`, keeping time with
    /// the home button; always 0 when `still`.
    static func progress(at time: Date, still: Bool) -> Double {
        still ? 0 : MessPulse.progress(at: time)
    }

    /// The middle of the dock as the Map view draws it, in home points.
    static func mapCentre(of plan: FloorPlan) -> HomePoint {
        HomePoint(x: plan.dockPosition.x - 16 + mapDockSize.x / 2, y: plan.dockPosition.y)
    }

    /// The Map view's ring at the start of a pulse, in home points: just
    /// clear of the dock's corners.
    static var mapStartRadius: Double { mapDockSize.length / 2 + 3 }

    /// The Map view's ring at `progress` through its pulse, in home points.
    static func mapRadius(at progress: Double) -> Double {
        mapStartRadius + mapGrowth * progress
    }

    /// The mini map's ring at `progress` through its pulse, in screen points.
    static func miniMapRadius(at progress: Double) -> Double {
        miniMapStartRadius + miniMapGrowth * progress
    }

    /// How strongly the ring shows at `progress` through its pulse.
    static func opacity(at progress: Double) -> Double {
        1 - progress
    }
}

/// The trail of teal dots leading to the dock while the way home is shown,
/// as the Map view and the mini map draw it. The dots hold still; only the
/// home button and the dock pulse.
enum TrailDots {
    /// Each dot's radius in the Map view, in home points.
    static let mapRadius = 4.0
    /// Each dot's radius on the mini map, in screen points, so the dots stay
    /// visible however small the home is drawn there.
    static let miniMapRadius = 1.25
    /// How strongly the dots show.
    static let opacity = 0.5

    /// One dot of `radius` around each point of `trail`, already placed on
    /// the screen.
    static func path(for trail: [CGPoint], radius: Double) -> Path {
        var dots = Path()
        for centre in trail {
            dots.addEllipse(in: CGRect(x: centre.x - radius, y: centre.y - radius, width: 2 * radius, height: 2 * radius))
        }
        return dots
    }
}

/// The teal ring that pulses around each mess left while the hint shows. It
/// starts just outside a crumb or a wheel print, and at the edge of a spill,
/// so a spill's ring is as wide as the spill, and grows and fades as it goes.
enum HintRing {
    /// The Map view's ring at `progress` through its pulse, in home points.
    static func mapRadius(around mess: Mess, at progress: Double) -> Double {
        startRadius(around: mess, small: 8, scale: 1) + 18 * progress
    }

    /// The mini map's ring at `progress` through its pulse, in screen points,
    /// with the home drawn at `scale` screen points to a home point.
    static func miniMapRadius(around mess: Mess, at progress: Double, scale: Double) -> Double {
        startRadius(around: mess, small: 3, scale: scale) + 7 * progress
    }

    private static func startRadius(around mess: Mess, small: Double, scale: Double) -> Double {
        guard case .spill(let radius) = mess.kind else { return small }
        return max(small, radius * scale)
    }
}

/// Draws a sticky spill and the wheel prints it leaves, seen from above, for
/// the Map view and the mini map.
enum SpillArt {
    static let colour = Color(hex: CameraScene.spillHex)
    static let sheenColour = Color(hex: CameraScene.spillSheenHex)

    /// The puddle's outline where `layout` puts it, `size` of its full size.
    static func puddle(centre: HomePoint, radius: Double, size: Double = 1, in layout: MapLayout) -> Path {
        circle(layout.screenPoint(for: centre), radius * size * layout.scale)
    }

    /// The two bars of a print where `layout` puts them, turned to `heading`
    /// and `size` of their full size.
    static func printBars(at position: HomePoint, heading: Double, size: Double = 1, in layout: MapLayout) -> Path {
        let along = HomePoint(angle: heading) * (WheelPrint.barLength / 2)
        let across = HomePoint(angle: heading + .pi / 2) * (WheelPrint.wheelWidth / 2)
        var path = Path()
        for middle in WheelPrint.barCentres(at: position, heading: heading) {
            let corners = [middle + along + across, middle + along - across,
                           middle - along - across, middle - along + across]
            path.addLines(corners.map { layout.screenPoint(for: position + ($0 - position) * size) })
            path.closeSubpath()
        }
        return path
    }

    /// Draws the puddle with its sheen, `size` of its full size.
    static func drawPuddle(centre: HomePoint, radius: Double, size: Double = 1, layout: MapLayout,
                           in context: GraphicsContext) {
        context.fill(puddle(centre: centre, radius: radius, size: size, in: layout), with: .color(colour))
        let sheen = SpillShape.sheen(centre: centre, radius: radius * size)
        context.fill(puddle(centre: sheen.centre, radius: sheen.radius, in: layout), with: .color(sheenColour))
    }

    private static func circle(_ centre: CGPoint, _ radius: Double) -> Path {
        Path(ellipseIn: CGRect(x: centre.x - radius, y: centre.y - radius, width: 2 * radius, height: 2 * radius))
    }
}

/// One frame's worth of the world, as the map draws it.
private struct MapScene {
    let plan: FloorPlan
    let robot: HomePoint
    let heading: Double
    let shape: BodyShape
    let messes: [Mess]
    let pickUps: [PickUpFlight]
    let cleaned: [CleanedRun]
    let route: [HomePoint]
    let destination: HomePoint?
    /// Where the reward parcel waits, or nil while mess remains.
    let parcel: HomePoint?
    /// How far the parcel has popped in, from 0 to 1.
    let parcelScale: Double
    /// The dots leading to the dock, empty unless the way home is shown.
    let trail: [HomePoint]
    /// How full the robot's dust bin looks, from 0 to 1.
    let binFill: Double
    let colour: RobotColour
}

/// Draws the home from above in home points, as in docs/mockups/map-view.html:
/// floors, the rug, mess, the cleaned band, furniture, walls, the trail home,
/// the dock's charging pad, the waiting parcel, the route and its ring, the robot,
/// and the dock's tower over the back of a parked one. Closed rooms are drawn as
/// `ClosedRoomArt` describes. Home again borrows it to draw one room on its
/// own, and the whole home with a room joining it.
enum MapArt {
    /// Draws one frame. `pulse` is how far through its pulse the hint ring
    /// around leftover mess is, or nil when the hint is not showing, and
    /// `dockPulse` the same for the ring around the dock while the way home
    /// is shown.
    fileprivate static func draw(_ scene: MapScene, pulse: Double?, dockPulse: Double?, in context: GraphicsContext) {
        drawFloors(scene.plan, in: context)
        let crumbs = scene.messes.filter { $0.kind == .crumb }
        // A spill and its prints lie on floor the robot has been over, so
        // they are drawn over the cleaned band, or it would fade them.
        let sticky = scene.messes.filter { $0.kind != .crumb }
        drawMess(crumbs, in: context)
        if let pulse {
            drawPulse(around: crumbs, progress: pulse, in: context)
        }
        drawCleaned(scene.cleaned, in: context)
        drawMess(sticky, in: context)
        if let pulse {
            drawPulse(around: sticky, progress: pulse, in: context)
        }
        drawPickUps(scene.pickUps, in: context)
        for piece in scene.plan.furniture where !ClosedRoomArt.isHidden(piece, in: scene.plan) {
            drawFurniture(piece, in: context)
        }
        drawWalls(scene.plan, in: context)
        for doorway in scene.plan.closedDoorways {
            ClosedRoomArt.drawDoor(from: point(doorway.span.start), to: point(doorway.span.end), width: 6,
                                   of: scene.plan.place, in: context)
        }
        context.fill(TrailDots.path(for: scene.trail.map { point($0) }, radius: TrailDots.mapRadius),
                     with: .color(Color.accentTeal.opacity(TrailDots.opacity)))
        let dock = dockFrame(at: scene.plan.dockPosition)
        DockTopArt.drawPad(in: dock, in: context)
        if let dockPulse {
            let radius = DockPulse.mapRadius(at: dockPulse)
            context.stroke(circle(DockPulse.mapCentre(of: scene.plan), radius),
                           with: .color(Color.accentTeal.opacity(DockPulse.opacity(at: dockPulse))), lineWidth: 3)
        }
        if let parcel = scene.parcel {
            ParcelMarkArt.draw(at: point(parcel), side: CameraScene.parcelSide * scene.parcelScale,
                               lineWidth: 3, in: context)
        }
        drawRoute(from: scene.robot, through: scene.route, in: context)
        if let destination = scene.destination {
            drawRing(at: destination, in: context)
        }
        drawRobot(MapRobot(scene.shape, at: scene.robot, heading: scene.heading), colour: scene.colour,
                  binFill: scene.binFill, in: context)
        DockTopArt.drawTower(in: dock, in: context)
    }

    /// Draws one room of `plan` by itself, open, with its furniture and a
    /// wall all round, with the room's top-left corner at the origin. Draws
    /// nothing if the plan has no such room.
    static func drawRoom(_ kind: RoomKind, of plan: FloorPlan, in context: GraphicsContext) {
        guard let room = plan.rooms.first(where: { $0.kind == kind }) else { return }
        var context = context
        context.translateBy(x: -room.frame.x, y: -room.frame.y)
        let frame = rect(room.frame)
        context.clip(to: Path(frame))
        drawFloor(of: room, in: context)
        for piece in plan.furniture where plan.room(containing: piece.footprint.center)?.kind == kind {
            drawFurniture(piece, in: context)
        }
        context.stroke(Path(frame), with: .color(wallInk(of: plan.place)), lineWidth: 18)
    }

    /// Draws the whole home with nothing in it but its rooms, furniture, walls,
    /// closed doors and dock, as Home again's small plan shows it. `joining`
    /// is a closed room that is opening: `progress` from 0 to 1 brings in its
    /// floor and furniture over the grey and opens its door, swinging it into
    /// the room when `swingsDoor` is set and fading it otherwise. A roller
    /// door never swings; it fades. `flash`
    /// from 0 to 1 is how strongly the joining room's edge glows teal.
    static func drawHome(_ plan: FloorPlan, joining: RoomKind?, progress: Double, swingsDoor: Bool,
                         flash: Double, in context: GraphicsContext) {
        drawFloors(plan, in: context)
        for piece in plan.furniture where !ClosedRoomArt.isHidden(piece, in: plan) {
            drawFurniture(piece, in: context)
        }
        let room = joining.flatMap { kind in plan.rooms.first { $0.kind == kind } }
        if let room, progress > 0 {
            var layer = context
            layer.opacity = min(1, progress)
            layer.clip(to: Path(rect(room.frame)))
            drawFloor(of: room, in: layer)
            for piece in plan.furniture where plan.room(containing: piece.footprint.center)?.kind == room.kind {
                drawFurniture(piece, in: layer)
            }
        }
        drawWalls(plan, in: context)
        for doorway in plan.closedDoorways {
            let start = point(doorway.span.start)
            let end = point(doorway.span.end)
            guard let room, doorway.room == room.kind else {
                ClosedRoomArt.drawDoor(from: start, to: end, width: 6, of: plan.place, in: context)
                continue
            }
            var door = context
            if swingsDoor && plan.place != .warehouse {
                // The door turns on its hinge at `start` until it stands a
                // quarter turn into the room, then fades.
                door.opacity = 1 - max(0, (progress - 0.6) / 0.4)
                let swung = ClosedRoomArt.swing(from: start, to: end, by: .pi / 2 * min(1, progress),
                                                toward: point(room.frame.center))
                ClosedRoomArt.drawDoor(from: start, to: swung, width: 6, in: door)
            } else {
                door.opacity = 1 - min(1, progress)
                ClosedRoomArt.drawDoor(from: start, to: end, width: 6, of: plan.place, in: door)
            }
        }
        DockTopArt.draw(in: dockFrame(at: plan.dockPosition), in: context)
        if let room, flash > 0 {
            context.stroke(Path(rect(room.frame).insetBy(dx: 5, dy: 5)),
                           with: .color(Color.accentTeal.opacity(min(1, flash))), lineWidth: 10)
        }
    }

    // MARK: Floors

    private static func drawFloors(_ plan: FloorPlan, in context: GraphicsContext) {
        for room in plan.rooms {
            guard plan.openRooms.contains(room.kind) else {
                context.fill(Path(rect(room.frame)), with: .color(ClosedRoomArt.floor))
                continue
            }
            drawFloor(of: room, in: context)
        }
    }

    /// The floor of an open room: boards and the rug in the living room,
    /// tiles in the kitchen, carpet in the bedroom, and in the warehouse pale
    /// concrete slabs with a yellow line painted a little in from the walls.
    /// The garage's is a smooth mid grey.
    private static func drawFloor(of room: HomeRoom, in context: GraphicsContext) {
        let frame = rect(room.frame)
        switch room.kind {
        case .livingRoom:
            context.fill(Path(frame), with: .linearGradient(
                Gradient(colors: [Color(hex: 0xD9B98C), Color(hex: 0xBF9A69)]),
                startPoint: CGPoint(x: frame.midX, y: frame.minY),
                endPoint: CGPoint(x: frame.midX, y: frame.maxY)
            ))
            // Floorboards running across the room.
            var boards = Path()
            var y = frame.minY + 28
            while y < frame.maxY {
                boards.move(to: CGPoint(x: frame.minX, y: y))
                boards.addLine(to: CGPoint(x: frame.maxX, y: y))
                y += 28
            }
            context.stroke(boards, with: .color(Color(hex: 0xA3835A).opacity(0.7)), lineWidth: 1.5)
            // The rug in front of the sofa.
            let rug = CGRect(x: frame.minX + 36, y: frame.minY + 90, width: 180, height: 104)
            context.fill(Path(roundedRect: rug, cornerRadius: 16), with: .color(Color(hex: 0xBFB5A7)))
            context.stroke(Path(roundedRect: rug.insetBy(dx: 10, dy: 10), cornerRadius: 10),
                           with: .color(Color(hex: 0xD8D0C4)), lineWidth: 4)
        case .kitchen:
            context.fill(Path(frame), with: .color(Color(hex: 0xECEBE8)))
            var tiles = Path()
            var x = frame.minX + 26
            while x < frame.maxX {
                tiles.move(to: CGPoint(x: x, y: frame.minY))
                tiles.addLine(to: CGPoint(x: x, y: frame.maxY))
                x += 26
            }
            var y = frame.minY + 26
            while y < frame.maxY {
                tiles.move(to: CGPoint(x: frame.minX, y: y))
                tiles.addLine(to: CGPoint(x: frame.maxX, y: y))
                y += 26
            }
            context.stroke(tiles, with: .color(Color(hex: 0xD6D3CD)), lineWidth: 1.5)
        case .bedroom:
            context.fill(Path(frame), with: .color(Color(hex: 0xD8D4CC)))
        case .loadingBay, .aisles, .racking:
            context.fill(Path(frame), with: .color(Color(hex: 0xD6D4CF)))
            var joints = Path()
            var x = frame.minX + 100
            while x < frame.maxX {
                joints.move(to: CGPoint(x: x, y: frame.minY))
                joints.addLine(to: CGPoint(x: x, y: frame.maxY))
                x += 100
            }
            var y = frame.minY + 100
            while y < frame.maxY {
                joints.move(to: CGPoint(x: frame.minX, y: y))
                joints.addLine(to: CGPoint(x: frame.maxX, y: y))
                y += 100
            }
            context.stroke(joints, with: .color(Color(hex: 0xC4C2BC)), lineWidth: 1.5)
            let inset = CameraScene.floorLineInset
            context.stroke(Path(frame.insetBy(dx: inset, dy: inset)),
                           with: .color(Color(hex: 0xD2B04E)), lineWidth: CameraScene.floorLineWidth)
        case .carBay, .workshop, .storage:
            context.fill(Path(frame), with: .color(Color(hex: 0xB9BCBF)))
        }
    }

    // MARK: Mess and the cleaned floor

    private static func drawMess(_ messes: [Mess], in context: GraphicsContext) {
        for mess in messes {
            drawMess(mess, at: mess.position, size: 1, in: context)
        }
    }

    /// The canvas is already in home points, so shapes made for a layout are
    /// placed as they are.
    private static let homeLayout = MapLayout(planSize: HomePoint(x: 1, y: 1), fitting: CGRect(x: 0, y: 0, width: 1, height: 1))

    /// One mess at `position`, `size` of its full size.
    private static func drawMess(_ mess: Mess, at position: HomePoint, size: Double, in context: GraphicsContext) {
        switch mess.kind {
        case .crumb:
            context.fill(circle(position, messRadius(mess) * size), with: .color(Color(hex: 0x7A5A3A)))
        case .spill(let radius):
            SpillArt.drawPuddle(centre: position, radius: radius, size: size, layout: homeLayout, in: context)
        case .wheelPrint(let heading):
            context.fill(SpillArt.printBars(at: position, heading: heading, size: size, in: homeLayout),
                         with: .color(SpillArt.colour))
        }
    }

    private static func messRadius(_ mess: Mess) -> Double { 4 + Double(mess.id % 3) }

    /// Each caught mess where it is on its way into the robot, shrunk as far
    /// as it has gone, and a cleaned spill shrinking where it lies. Drawn over the cleaned band so it does not fade.
    private static func drawPickUps(_ pickUps: [PickUpFlight], in context: GraphicsContext) {
        for pickUp in pickUps where pickUp.scale > 0 {
            drawMess(pickUp.mess, at: pickUp.position, size: pickUp.scale, in: context)
        }
    }

    /// The hint ring around each mess left, grown and faded by `progress`.
    private static func drawPulse(around messes: [Mess], progress: Double, in context: GraphicsContext) {
        var rings = Path()
        for mess in messes {
            rings.addPath(circle(mess.position, HintRing.mapRadius(around: mess, at: progress)))
        }
        context.stroke(rings, with: .color(Color.accentTeal.opacity(1 - progress)), lineWidth: 3)
    }

    /// The pale band of floor the robot has been over, with a sparkle here
    /// and there. The runs never overlap, so one fill keeps the band even.
    private static func drawCleaned(_ runs: [CleanedRun], in context: GraphicsContext) {
        let size = HomeWorld.cellSize
        var band = Path()
        var sparkles = Path()
        for run in runs {
            band.addRect(rect(run.frame))
            for column in sparkleColumns(in: run) {
                sparkles.addPath(sparkle(at: CGPoint(x: (Double(column) + 0.5) * size, y: (Double(run.row) + 0.5) * size)))
            }
        }
        context.fill(band, with: .color(.white.opacity(0.5)))
        context.fill(sparkles, with: .color(.white))
    }

    /// The columns of `run` whose cells sparkle: those where
    /// `column * 31 + row * 17` is a multiple of 41. That holds for one column
    /// in every 41, the one that leaves the same remainder as `row * 14`, so
    /// they are stepped to rather than looked for cell by cell.
    static func sparkleColumns(in run: CleanedRun) -> StrideThrough<Int> {
        let start = run.columns.lowerBound
        // Both are at least 0, and `start * 40` is `-start` in remainders of 41.
        let first = start + (run.row * 14 + start * 40) % 41
        return stride(from: first, through: run.columns.upperBound, by: 41)
    }

    private static func sparkle(at centre: CGPoint) -> Path {
        var path = Path()
        let long = 7.0, short = 2.0
        path.move(to: CGPoint(x: centre.x, y: centre.y - long))
        path.addLine(to: CGPoint(x: centre.x + short, y: centre.y - short))
        path.addLine(to: CGPoint(x: centre.x + long, y: centre.y))
        path.addLine(to: CGPoint(x: centre.x + short, y: centre.y + short))
        path.addLine(to: CGPoint(x: centre.x, y: centre.y + long))
        path.addLine(to: CGPoint(x: centre.x - short, y: centre.y + short))
        path.addLine(to: CGPoint(x: centre.x - long, y: centre.y))
        path.addLine(to: CGPoint(x: centre.x - short, y: centre.y - short))
        path.closeSubpath()
        return path
    }

    // MARK: Furniture

    private static let shadow = Color(red: 32 / 255, green: 38 / 255, blue: 46 / 255).opacity(0.16)
    private static let wood = Gradient(colors: [Color(hex: 0xDDBF95), Color(hex: 0xB8946A)])
    private static let fabric = Gradient(colors: [Color(hex: 0xABB2BA), Color(hex: 0x868D95)])

    /// Each piece as it looks in the Camera view, seen from above, with a
    /// soft shadow beneath it.
    private static func drawFurniture(_ piece: Furniture, in context: GraphicsContext) {
        let frame = rect(piece.footprint)
        switch piece.kind {
        case .sofa:
            context.fill(Path(roundedRect: frame.offsetBy(dx: 4, dy: 6), cornerRadius: 14), with: .color(shadow))
            context.fill(Path(roundedRect: frame, cornerRadius: 14),
                         with: vertical(Gradient(colors: [Color(hex: 0x8F969E), Color(hex: 0x6C737B)]), frame))
            let cushionWidth = (frame.width - 26) / 2
            for index in 0..<2 {
                let cushion = CGRect(x: frame.minX + 10 + Double(index) * (cushionWidth + 6), y: frame.minY + 18,
                                     width: cushionWidth, height: frame.height - 24)
                context.fill(Path(roundedRect: cushion, cornerRadius: 8), with: vertical(fabric, cushion))
            }
        case .coffeeTable:
            context.fill(Path(roundedRect: frame.offsetBy(dx: 4, dy: 6), cornerRadius: 10), with: .color(shadow))
            context.fill(Path(roundedRect: frame, cornerRadius: 10), with: vertical(wood, frame))
            context.fill(Path(roundedRect: CGRect(x: frame.minX + 8, y: frame.minY + 6, width: frame.width - 16, height: 5),
                              cornerRadius: 2.5), with: .color(.white.opacity(0.3)))
        case .plant:
            let centre = CGPoint(x: frame.midX, y: frame.midY)
            let radius = min(frame.width, frame.height) / 2
            context.fill(circle(CGPoint(x: centre.x + 3, y: centre.y + 5), radius), with: .color(shadow))
            context.fill(circle(centre, radius), with: .linearGradient(
                Gradient(colors: [Color(hex: 0xE4E0D9), Color(hex: 0xB9B4AB)]),
                startPoint: CGPoint(x: frame.minX, y: centre.y), endPoint: CGPoint(x: frame.maxX, y: centre.y)
            ))
            context.fill(circle(centre, radius - 4), with: .color(Color(hex: 0x3F7D52)))
            context.fill(circle(CGPoint(x: centre.x - 4, y: centre.y - 4), radius * 0.4), with: .color(Color(hex: 0x52976A)))
        case .kitchenCounter:
            let top = Path(roundedRect: frame, cornerRadius: 6)
            context.fill(top, with: vertical(Gradient(colors: [Color(hex: 0xFCFCFD), Color(hex: 0xD6DAE0)]), frame))
            context.stroke(top, with: .color(Color(hex: 0xC3C9D2)), lineWidth: 2)
            // Two hob rings and the sink.
            for offset in [38.0, 70.0] {
                context.fill(circle(CGPoint(x: frame.minX + offset, y: frame.midY), 11), with: .color(Color(hex: 0x2B333E)))
            }
            context.fill(Path(roundedRect: CGRect(x: frame.minX + 154, y: frame.minY + 8, width: 52, height: frame.height - 16),
                              cornerRadius: 6), with: .color(Color(hex: 0xB4C2CC)))
        case .kitchenTable:
            let centre = CGPoint(x: frame.midX, y: frame.midY)
            let radius = min(frame.width, frame.height) / 2
            context.fill(circle(CGPoint(x: centre.x + 3, y: centre.y + 5), radius), with: .color(shadow))
            context.fill(circle(centre, radius), with: vertical(wood, frame))
        case .bed:
            context.fill(Path(roundedRect: frame.offsetBy(dx: 4, dy: 6), cornerRadius: 12), with: .color(shadow))
            let mattress = Path(roundedRect: frame, cornerRadius: 12)
            context.fill(mattress, with: .color(.white))
            context.stroke(mattress, with: .color(Color(hex: 0xC9D3DB)), lineWidth: 2)
            let blanket = CGRect(x: frame.minX, y: frame.minY + 44, width: frame.width, height: frame.height - 44)
            context.fill(Path(roundedRect: blanket, cornerRadius: 12), with: vertical(fabric, blanket))
            let pillow = Path(roundedRect: CGRect(x: frame.minX + 20, y: frame.minY + 9, width: frame.width - 40, height: 26),
                              cornerRadius: 10)
            context.fill(pillow, with: .color(Color(hex: 0xF1F5F8)))
            context.stroke(pillow, with: .color(Color(hex: 0xD5DCE3)), lineWidth: 2)
        case .palletOfBoxes:
            context.fill(Path(roundedRect: frame.offsetBy(dx: 4, dy: 6), cornerRadius: 3), with: .color(shadow))
            context.fill(Path(roundedRect: frame, cornerRadius: 3), with: .color(Color(hex: 0xC4A574)))
            // The pallet's boards show round the edge of the boxes.
            var boards = Path()
            var x = frame.minX + 12
            while x < frame.maxX - 4 {
                boards.move(to: CGPoint(x: x, y: frame.minY))
                boards.addLine(to: CGPoint(x: x, y: frame.maxY))
                x += 16
            }
            context.stroke(boards, with: .color(Color(hex: 0xA6875A)), lineWidth: 1.5)
            for box in boxes(on: frame) { drawBox(box, in: context) }
        case .crateStack:
            context.fill(Path(frame.offsetBy(dx: 4, dy: 6)), with: .color(shadow))
            context.fill(Path(frame), with: vertical(crateWood, frame))
            context.stroke(Path(frame.insetBy(dx: 2, dy: 2)), with: .color(Color(hex: 0x8A6A44)), lineWidth: 3)
            // The smaller crate on top, with its cross brace.
            let top = frame.insetBy(dx: frame.width * 0.16, dy: frame.height * 0.16)
            context.fill(Path(top), with: vertical(crateWood, top))
            context.stroke(Path(top.insetBy(dx: 1.5, dy: 1.5)), with: .color(Color(hex: 0x8A6A44)), lineWidth: 3)
            var brace = Path()
            brace.move(to: CGPoint(x: top.minX + 3, y: top.minY + 3))
            brace.addLine(to: CGPoint(x: top.maxX - 3, y: top.maxY - 3))
            brace.move(to: CGPoint(x: top.maxX - 3, y: top.minY + 3))
            brace.addLine(to: CGPoint(x: top.minX + 3, y: top.maxY - 3))
            context.stroke(brace, with: .color(Color(hex: 0x9A7850)), lineWidth: 3)
        case .barrel:
            let centre = CGPoint(x: frame.midX, y: frame.midY)
            let radius = min(frame.width, frame.height) / 2
            context.fill(circle(CGPoint(x: centre.x + 3, y: centre.y + 5), radius), with: .color(shadow))
            context.fill(circle(centre, radius), with: .linearGradient(
                Gradient(colors: [Color(hex: 0x8497A4), Color(hex: 0x5F7280)]),
                startPoint: CGPoint(x: frame.minX, y: frame.minY), endPoint: CGPoint(x: frame.maxX, y: frame.maxY)
            ))
            context.stroke(circle(centre, radius - 4), with: .color(Color(hex: 0x52626E)), lineWidth: 2)
            context.fill(circle(CGPoint(x: centre.x + radius * 0.4, y: centre.y - radius * 0.3), 3),
                         with: .color(Color(hex: 0x46535D)))
        case .shelfUnit:
            context.fill(Path(frame.offsetBy(dx: 4, dy: 6)), with: .color(shadow))
            // The upper board with its boxes, between the tops of the uprights.
            context.fill(Path(rect(ShelfUnitShape.board(in: piece.footprint))),
                         with: .color(Color(hex: CameraScene.shelfBoardHex)))
            for box in ShelfUnitShape.boxes(in: piece.footprint, isUpper: true) {
                drawBox(rect(box), isTapeAcross: ShelfUnitShape.runsAcross(piece.footprint), in: context)
            }
            for upright in ShelfUnitShape.uprights(in: piece.footprint) {
                context.fill(Path(rect(upright)), with: .color(Color(hex: CameraScene.shelfUprightHex)))
            }
        case .forklift:
            let body = rect(ForkliftShape.body(in: piece.footprint))
            context.fill(Path(roundedRect: body.offsetBy(dx: 4, dy: 6), cornerRadius: 6), with: .color(shadow))
            func fill(_ parts: [HomeRect], radius: Double, _ hex: UInt32) {
                for part in parts {
                    context.fill(Path(roundedRect: rect(part), cornerRadius: radius), with: .color(Color(hex: hex)))
                }
            }
            let seat = ForkliftShape.seat(in: piece.footprint)
            fill(ForkliftShape.forks(in: piece.footprint), radius: 2, CameraScene.forkliftForkHex)
            fill(ForkliftShape.wheels(in: piece.footprint), radius: 3, CameraScene.forkliftWheelHex)
            fill([ForkliftShape.body(in: piece.footprint)], radius: 6, CameraScene.forkliftBodyHex)
            fill([ForkliftShape.counterweight(in: piece.footprint)], radius: 5, CameraScene.forkliftWeightHex)
            fill([seat.cushion, seat.back], radius: 2, CameraScene.forkliftSeatHex)
            fill([ForkliftShape.mastBar(in: piece.footprint)] + ForkliftShape.mastRails(in: piece.footprint),
                 radius: 1, CameraScene.forkliftMastHex)
        case .car:
            let body = rect(CarShape.body(in: piece.footprint))
            context.fill(Path(roundedRect: body.offsetBy(dx: 4, dy: 6), cornerRadius: CarShape.bodyCorner),
                         with: .color(shadow))
            for wheel in CarShape.wheels(in: piece.footprint) {
                context.fill(Path(roundedRect: rect(wheel), cornerRadius: 4),
                             with: .color(Color(hex: CameraScene.carWheelHex)))
            }
            let parts: [(frame: HomeRect, corner: Double, hex: UInt32)] = [
                (CarShape.body(in: piece.footprint), CarShape.bodyCorner, CameraScene.carBodyHex),
                (CarShape.windows(in: piece.footprint), CarShape.windowCorner, CameraScene.carWindowHex),
                (CarShape.roof(in: piece.footprint), CarShape.roofCorner, CameraScene.carBodyHex),
            ]
            for part in parts {
                context.fill(Path(roundedRect: rect(part.frame), cornerRadius: part.corner),
                             with: .color(Color(hex: part.hex)))
            }
        case .tyreStack:
            let centre = CGPoint(x: frame.midX, y: frame.midY)
            let radius = TyreStackShape.diameter(in: piece.footprint) / 2
            let hole = radius * TyreStackShape.holeShare
            context.fill(circle(CGPoint(x: centre.x + 3, y: centre.y + 5), radius), with: .color(shadow))
            context.fill(circle(centre, radius), with: .color(Color(hex: CameraScene.tyreHex)))
            context.stroke(circle(centre, (radius + hole) / 2), with: .color(.white.opacity(0.14)), lineWidth: 2)
            context.fill(circle(centre, hole), with: .color(Color(hex: CameraScene.tyreHoleHex)))
        case .workbench:
            context.fill(Path(roundedRect: frame.offsetBy(dx: 4, dy: 6), cornerRadius: 3), with: .color(shadow))
            context.fill(Path(roundedRect: frame, cornerRadius: 3), with: .color(Color(hex: CameraScene.workbenchTopHex)))
            // The seams between the planks along it.
            var seams = Path()
            for share in [1.0 / 3, 2.0 / 3] {
                seams.move(to: CGPoint(x: frame.minX, y: frame.minY + frame.height * share))
                seams.addLine(to: CGPoint(x: frame.maxX, y: frame.minY + frame.height * share))
            }
            context.stroke(seams, with: .color(.black.opacity(0.16)), lineWidth: 1.5)
            let vice = WorkbenchShape.vice(in: piece.footprint)
            for part in [vice.slide] + vice.jaws {
                context.fill(Path(roundedRect: rect(part), cornerRadius: 1.5), with: .color(Color(hex: CameraScene.viceHex)))
            }
        case .stool:
            let centre = CGPoint(x: frame.midX, y: frame.midY)
            let radius = min(frame.width, frame.height) / 2
            context.fill(circle(CGPoint(x: centre.x + 3, y: centre.y + 5), radius), with: .color(shadow))
            context.fill(circle(centre, radius), with: .color(Color(hex: CameraScene.stoolSeatHex)))
            context.stroke(circle(centre, radius * 0.7), with: .color(.white.opacity(0.16)), lineWidth: 2)
        case .toolChest:
            let parts: [(frame: HomeRect, corner: Double, hex: UInt32)] = [
                (ToolChestShape.handle(in: piece.footprint), 1, CameraScene.toolChestHandleHex),
                (ToolChestShape.drawer(in: piece.footprint), 0, CameraScene.toolChestDrawerHex),
                (ToolChestShape.cabinet(in: piece.footprint), 3, CameraScene.toolChestHex),
                (ToolChestShape.lid(in: piece.footprint), 3, CameraScene.toolChestDrawerHex),
            ]
            context.fill(Path(roundedRect: frame.offsetBy(dx: 4, dy: 6), cornerRadius: 3), with: .color(shadow))
            for part in parts {
                context.fill(Path(roundedRect: rect(part.frame), cornerRadius: part.corner),
                             with: .color(Color(hex: part.hex)))
            }
        case .sawTable:
            let parts: [(frame: HomeRect, corner: Double, hex: UInt32)] = [
                (piece.footprint, 4, CameraScene.sawTableHex),
                (SawTableShape.slot(in: piece.footprint), 2, CameraScene.sawSlotHex),
                (SawTableShape.blade(in: piece.footprint), 1.5, CameraScene.sawBladeHex),
            ]
            context.fill(Path(roundedRect: frame.offsetBy(dx: 4, dy: 6), cornerRadius: 4), with: .color(shadow))
            for part in parts {
                context.fill(Path(roundedRect: rect(part.frame), cornerRadius: part.corner),
                             with: .color(Color(hex: part.hex)))
            }
        case .bikes:
            drawBike(BikesShape.larger(in: piece.footprint), hex: CameraScene.largerBikeHex, in: context)
            drawBike(BikesShape.smaller(in: piece.footprint), hex: CameraScene.smallerBikeHex, in: context)
        case .mower:
            let body = rect(MowerShape.body(in: piece.footprint))
            let engine = rect(MowerShape.engine(in: piece.footprint))
            context.fill(Path(roundedRect: body.offsetBy(dx: 4, dy: 6), cornerRadius: 7), with: .color(shadow))
            for wheel in MowerShape.wheels(in: piece.footprint) {
                context.fill(Path(roundedRect: rect(wheel), cornerRadius: 3),
                             with: .color(Color(hex: CameraScene.mowerWheelHex)))
            }
            context.fill(Path(roundedRect: body, cornerRadius: 7), with: .color(Color(hex: CameraScene.mowerBodyHex)))
            context.fill(Path(ellipseIn: engine), with: .color(Color(hex: CameraScene.mowerEngineHex)))
            // One path, so its pieces run into each other without a seam.
            var handle = Path()
            for part in MowerShape.handleSides(in: piece.footprint).joined() { handle.addRect(rect(part)) }
            handle.addRect(rect(MowerShape.grip(in: piece.footprint)))
            context.fill(handle, with: .color(Color(hex: CameraScene.mowerHandleHex)))
        case .paintTins:
            let tins = PaintTinsShape.tins(in: piece.footprint).map(rect)
            for tin in tins {
                context.fill(Path(ellipseIn: tin.offsetBy(dx: 3, dy: 5)), with: .color(shadow))
            }
            // The steel rim of each tin round its lid, the top one last.
            for (tin, lid) in zip(tins, CameraScene.paintLidHexes) {
                context.fill(Path(ellipseIn: tin), with: .color(Color(hex: CameraScene.paintTinHex)))
                context.fill(Path(ellipseIn: tin.insetBy(dx: 2, dy: 2)), with: .color(Color(hex: lid)))
            }
        }
    }

    /// One bike from above, its frame in the colour written as 0xRRGGBB.
    private static func drawBike(_ bike: BikesShape.Bike, hex: UInt32, in context: GraphicsContext) {
        let parts: [(frame: HomeRect, hex: UInt32)] = bike.wheels.map { ($0, CameraScene.bikeWheelHex) } + [
            (bike.stay, hex), (bike.crossbar, hex), (bike.seatPost, hex), (bike.fork, hex),
            (bike.saddle, CameraScene.bikeSaddleHex), (bike.handlebars, CameraScene.handlebarsHex),
        ]
        for wheel in bike.wheels {
            context.fill(Path(roundedRect: rect(wheel).offsetBy(dx: 3, dy: 5), cornerRadius: 2), with: .color(shadow))
        }
        for part in parts {
            context.fill(Path(roundedRect: rect(part.frame), cornerRadius: 1.5), with: .color(Color(hex: part.hex)))
        }
    }

    /// One closed cardboard box from above, a strip of tape down its middle, or
    /// from side to side when `isTapeAcross` is set.
    private static func drawBox(_ box: CGRect, isTapeAcross: Bool = false, in context: GraphicsContext) {
        context.fill(Path(roundedRect: box, cornerRadius: 2), with: vertical(cardboard, box))
        context.stroke(Path(roundedRect: box, cornerRadius: 2), with: .color(Color(hex: 0x9C7C52)), lineWidth: 1)
        let tape = isTapeAcross
            ? CGRect(x: box.minX, y: box.midY - 2.5, width: box.width, height: 5)
            : CGRect(x: box.midX - 2.5, y: box.minY, width: 5, height: box.height)
        context.fill(Path(tape), with: .color(Color(hex: 0xE3D3B4)))
    }

    private static let cardboard = Gradient(colors: [Color(hex: 0xCFAE7E), Color(hex: 0xB8945F)])
    private static let crateWood = Gradient(colors: [Color(hex: 0xC9A574), Color(hex: 0xAE8A5C)])

    /// The cardboard boxes stacked on a pallet filling `frame`: two side by
    /// side, set in from the pallet's edge.
    private static func boxes(on frame: CGRect) -> [CGRect] {
        let inner = frame.insetBy(dx: 6, dy: 6)
        let gap = 4.0
        let width = (inner.width - gap) / 2
        return [CGRect(x: inner.minX, y: inner.minY, width: width, height: inner.height),
                CGRect(x: inner.minX + width + gap, y: inner.minY, width: width, height: inner.height)]
    }

    // MARK: Walls and the dock

    private static func drawWalls(_ plan: FloorPlan, in context: GraphicsContext) {
        var walls = Path()
        for wall in plan.walls {
            walls.move(to: CGPoint(x: wall.start.x, y: wall.start.y))
            walls.addLine(to: CGPoint(x: wall.end.x, y: wall.end.y))
        }
        context.stroke(walls, with: .color(wallInk(of: plan.place)),
                       style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
    }

    /// The colour walls are drawn in from above: dark in the home, a pale
    /// grey in the warehouse, and in the garage a grey that shows against its
    /// darker floor.
    private static func wallInk(of place: Place) -> Color {
        switch place {
        case .home: Color(hex: 0x2A2F36)
        case .warehouse: Color(hex: 0x9EA5AD)
        case .garage: Color(hex: 0x858D96)
        }
    }

    /// Where the dock is drawn, in home points: against the wall behind
    /// `position`, where the robot parks.
    static func dockFrame(at position: HomePoint) -> CGRect {
        CGRect(x: position.x - 16, y: position.y - 23, width: DockPulse.mapDockSize.x, height: DockPulse.mapDockSize.y)
    }

    // MARK: The route and the robot

    private static func drawRoute(from robot: HomePoint, through route: [HomePoint], in context: GraphicsContext) {
        guard !route.isEmpty else { return }
        var path = Path()
        path.move(to: point(robot))
        for stop in route {
            path.addLine(to: point(stop))
        }
        context.stroke(path, with: .color(.accentTeal),
                       style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round, dash: [2, 14]))
    }

    private static func drawRing(at spot: HomePoint, in context: GraphicsContext) {
        let centre = point(spot)
        context.stroke(circle(centre, 34), with: .color(Color.accentTeal.opacity(0.6)), lineWidth: 3)
        let inner = circle(centre, 22)
        context.fill(inner, with: .color(Color.accentTeal.opacity(0.3)))
        context.stroke(inner, with: .color(.accentTeal), lineWidth: 5)
    }

    /// How far the round robot's body is drawn from its centre, in home
    /// points. The other robots are drawn to the same scale.
    static let bodyRadius = 19.0
    /// The size of the dust bin's window on the robot's lid, in home points.
    static let binWindowSize = HomePoint(x: 16, y: 12)
    /// How far the robot's bumper is drawn from its centre, and how thick.
    static let bumperRadius = 13.0
    static let bumperWidth = 4.0

    /// The robot from above in its colour, with its bumper and the window of
    /// its dust bin where `robot` puts them.
    private static func drawRobot(_ robot: MapRobot, colour: RobotColour, binFill: Double,
                                  in context: GraphicsContext) {
        context.fill(robot.shadow, with: .color(Color(red: 32 / 255, green: 38 / 255, blue: 46 / 255).opacity(0.25)))
        context.fill(robot.body, with: .linearGradient(
            Gradient(colors: [colour.shell.light, colour.shell.dark]),
            startPoint: CGPoint(x: robot.centre.x, y: robot.centre.y - bodyRadius),
            endPoint: CGPoint(x: robot.centre.x, y: robot.centre.y + bodyRadius)
        ))
        context.stroke(robot.body, with: .color(Color(hex: CameraScene.fromAboveOutlineHex)), lineWidth: 2.5)
        context.stroke(robot.bumper, with: .color(Color(hex: 0x7C8A9C)),
                       style: StrokeStyle(lineWidth: bumperWidth, lineCap: .round))
        DustBinArt.draw(fill: binFill, in: robot.binWindow, cornerRadius: 3, edgeWidth: 1.5, in: context)
    }

    // MARK: Helpers

    private static func point(_ p: HomePoint) -> CGPoint { CGPoint(x: p.x, y: p.y) }

    private static func rect(_ r: HomeRect) -> CGRect { CGRect(x: r.x, y: r.y, width: r.width, height: r.height) }

    private static func circle(_ centre: HomePoint, _ radius: Double) -> Path {
        circle(point(centre), radius)
    }

    private static func circle(_ centre: CGPoint, _ radius: Double) -> Path {
        Path(ellipseIn: CGRect(x: centre.x - radius, y: centre.y - radius, width: 2 * radius, height: 2 * radius))
    }

    private static func vertical(_ gradient: Gradient, _ frame: CGRect) -> GraphicsContext.Shading {
        .linearGradient(gradient, startPoint: CGPoint(x: frame.midX, y: frame.minY),
                        endPoint: CGPoint(x: frame.midX, y: frame.maxY))
    }
}

/// Where each part of the robot is on the Map, in home points: its own outline
/// from above, turned so its front points the way it is driving, with the
/// bumper on that side. The window of its dust bin sits in the middle and stays
/// upright whichever way the robot faces, so its crumbs always lie at the
/// bottom.
struct MapRobot {
    let centre: CGPoint
    let body: Path
    /// The body's outline again, a little larger and lower.
    let shadow: Path
    /// The middle of the bumper's line.
    let bumper: Path
    let binWindow: CGRect

    /// How far the round robot's shadow reaches from its own middle, and how
    /// far below the robot a shadow lies.
    private static let shadowRadius = 20.0
    private static let shadowDrop = 4.0

    init(_ shape: BodyShape, at position: HomePoint, heading: Double) {
        let centre = CGPoint(x: position.x, y: position.y)
        let window = MapArt.binWindowSize
        self.centre = centre
        body = Self.outline(shape, at: centre, heading: heading, roundRadius: MapArt.bodyRadius)
        shadow = Self.outline(shape, at: CGPoint(x: centre.x, y: centre.y + Self.shadowDrop), heading: heading,
                              roundRadius: Self.shadowRadius)
        var arc = Path()
        arc.addArc(center: centre, radius: MapArt.bumperRadius,
                   startAngle: .radians(heading - 0.95), endAngle: .radians(heading + 0.95), clockwise: false)
        bumper = arc
        binWindow = CGRect(x: centre.x - window.x / 2, y: centre.y - window.y / 2, width: window.x, height: window.y)
    }

    /// The outline of `shape` around `centre`, at the scale that makes the
    /// round robot `roundRadius` from its middle to its edge.
    private static func outline(_ shape: BodyShape, at centre: CGPoint, heading: Double, roundRadius: Double) -> Path {
        let scale = roundRadius / pictureRoundRadius
        // The picture's front is at its top, a quarter turn back from a
        // heading of 0, and its middle is at (150, 150).
        let placing = CGAffineTransform(translationX: centre.x, y: centre.y)
            .rotated(by: heading + .pi / 2)
            .scaledBy(x: scale, y: scale)
            .translatedBy(x: -150, y: -150)
        return (pictureOutlines[shape] ?? Path()).applying(placing)
    }

    /// Every shape's outline in its 300-point picture, worked out once: the
    /// Map redraws on every frame, and some outlines are several paths joined.
    private static let pictureOutlines: [BodyShape: Path] = Dictionary(
        uniqueKeysWithValues: BodyShape.allCases.map { ($0, RobotTopArt.outline($0, inset: 0)) }
    )
    private static let pictureRoundRadius = RobotTopArt.outline(.round, inset: 0).boundingRect.width / 2
}

/// How the Map view and the mini map draw the reward parcel waiting beside the
/// dock: a small square of Home again's cardboard with its pale tape strip,
/// inside a teal ring.
enum ParcelMarkArt {
    /// Draws the parcel centred on `centre`, `side` across, with lines
    /// `lineWidth` thick. Draws nothing at no size.
    static func draw(at centre: CGPoint, side: Double, lineWidth: Double, in context: GraphicsContext) {
        guard side > 0 else { return }
        let box = CGRect(x: centre.x - side / 2, y: centre.y - side / 2, width: side, height: side)
        let ringRadius = side * 0.8
        let ring = Path(ellipseIn: CGRect(x: centre.x - ringRadius, y: centre.y - ringRadius,
                                          width: 2 * ringRadius, height: 2 * ringRadius))
        context.fill(ring, with: .color(Color.accentTeal.opacity(0.2)))
        context.stroke(ring, with: .color(.accentTeal), lineWidth: lineWidth)
        let corner = side * 0.12
        context.fill(Path(roundedRect: box, cornerRadius: corner), with: .linearGradient(
            Gradient(colors: [Color(hex: ParcelColours.cardboardTop), Color(hex: ParcelColours.cardboardBottom)]),
            startPoint: CGPoint(x: box.midX, y: box.minY), endPoint: CGPoint(x: box.midX, y: box.maxY)
        ))
        context.fill(Path(CGRect(x: box.midX - side * 0.08, y: box.minY, width: side * 0.16, height: side)),
                     with: .color(Color(hex: ParcelColours.tape)))
        context.stroke(Path(roundedRect: box, cornerRadius: corner),
                       with: .color(Color(hex: ParcelColours.edge)), lineWidth: lineWidth * 0.5)
    }
}

/// How the Map view and the mini map draw a room that is not open yet: a flat
/// pale grey floor with no furniture and no mess, and across each of its
/// doorways a short oak bar for the closed door of the home and the garage, or
/// a grey slatted bar for the warehouse's roller door.
enum ClosedRoomArt {
    static let floor = Color(hex: 0xDDE0E4)
    static let door = Color(hex: 0xB98E5E)
    static let rollerDoor = Color(hex: 0x9AA0A7)
    static let rollerSlat = Color(hex: 0x737A82)

    /// Whether `piece` stands in a room the plan has closed, so it is not drawn.
    static func isHidden(_ piece: Furniture, in plan: FloorPlan) -> Bool {
        plan.room(containing: piece.footprint.center).map { !plan.openRooms.contains($0.kind) } ?? false
    }

    /// One closed door of `place`, as a bar `width` thick from `start` to
    /// `end`. A roller door has thin dark slats across it.
    static func drawDoor(from start: CGPoint, to end: CGPoint, width: Double, of place: Place = .home,
                         in context: GraphicsContext) {
        var bar = Path()
        bar.move(to: start)
        bar.addLine(to: end)
        let colour = place == .warehouse ? rollerDoor : door
        context.stroke(bar, with: .color(colour), style: StrokeStyle(lineWidth: width, lineCap: .butt))
        guard place == .warehouse else { return }
        let length = hypot(end.x - start.x, end.y - start.y)
        guard length > 0 else { return }
        let along = CGPoint(x: (end.x - start.x) / length, y: (end.y - start.y) / length)
        let across = CGPoint(x: -along.y * width / 2, y: along.x * width / 2)
        var slats = Path()
        let spacing = max(width, 2)
        var distance = spacing / 2
        while distance < length {
            let middle = CGPoint(x: start.x + along.x * distance, y: start.y + along.y * distance)
            slats.move(to: CGPoint(x: middle.x - across.x, y: middle.y - across.y))
            slats.addLine(to: CGPoint(x: middle.x + across.x, y: middle.y + across.y))
            distance += spacing
        }
        context.stroke(slats, with: .color(rollerSlat), lineWidth: max(0.5, width * 0.15))
    }

    /// Where the free end of a door hinged at `hinge`, shut with its end at
    /// `end`, is once it has turned `angle` radians, turning whichever way
    /// brings it toward `inside`.
    static func swing(from hinge: CGPoint, to end: CGPoint, by angle: Double, toward inside: CGPoint) -> CGPoint {
        func turned(_ angle: Double) -> CGPoint {
            let dx = end.x - hinge.x, dy = end.y - hinge.y
            return CGPoint(x: hinge.x + dx * cos(angle) - dy * sin(angle),
                           y: hinge.y + dx * sin(angle) + dy * cos(angle))
        }
        let distance = { (p: CGPoint) in hypot(p.x - inside.x, p.y - inside.y) }
        // Which way is toward the room is told by a full quarter turn.
        let clockwise = distance(turned(.pi / 2)) < distance(turned(-.pi / 2))
        return turned(clockwise ? angle : -angle)
    }
}

/// A small picture of the Camera view in a 124 × 80 frame: the wall and the
/// wooden floor ahead, the sofa and a table, and the robot's white nose at
/// the bottom.
private enum CameraThumbnailArt {
    static func draw(in context: GraphicsContext) {
        let screen = CGRect(x: 4, y: 4, width: 116, height: 72)
        let frame = Path(roundedRect: screen, cornerRadius: 6)
        context.fill(frame, with: .color(Color(hex: 0xE6E3DE)))
        context.fill(Path(roundedRect: CGRect(x: 4, y: 42, width: 116, height: 34),
                          cornerSize: CGSize(width: 6, height: 6)), with: .color(Color(hex: 0xCDAA7D)))
        context.fill(Path(CGRect(x: 4, y: 42, width: 116, height: 8)), with: .color(Color(hex: 0xCDAA7D)))
        context.fill(Path(roundedRect: CGRect(x: 16, y: 20, width: 46, height: 22), cornerRadius: 6),
                     with: .color(Color(hex: 0x7B828A)))
        context.fill(Path(roundedRect: CGRect(x: 12, y: 32, width: 54, height: 13), cornerRadius: 5),
                     with: .color(Color(hex: 0x9AA1A9)))
        context.fill(Path(roundedRect: CGRect(x: 84, y: 30, width: 26, height: 4), cornerRadius: 2),
                     with: .color(Color(hex: 0xC8A67A)))
        context.fill(Path(CGRect(x: 86, y: 34, width: 3, height: 14)), with: .color(Color(hex: 0xB8946A)))
        context.fill(Path(CGRect(x: 105, y: 34, width: 3, height: 14)), with: .color(Color(hex: 0xB8946A)))
        var nose = Path()
        nose.move(to: CGPoint(x: 26, y: 76))
        nose.addQuadCurve(to: CGPoint(x: 98, y: 76), control: CGPoint(x: 62, y: 56))
        nose.closeSubpath()
        context.fill(nose, with: .color(.white))
        context.stroke(frame, with: .color(Color(hex: 0x1E2227)), lineWidth: 3)
    }
}

#Preview(traits: .landscapeLeft) {
    let world = HomeWorld()
    world.place(at: HomePoint(x: 266, y: 220), heading: -.pi / 2)
    world.go(to: HomePoint(x: 420, y: 100))
    return MapView(world: world, pause: CleanPause(), model: RobotCatalog.round, onPause: {}, onShowCamera: {})
}
