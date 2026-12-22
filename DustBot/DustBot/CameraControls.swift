//
//  CameraControls.swift
//  DustBot
//

import SwiftUI

/// The maths of the Camera view's thumb stick, kept apart from the drawing so
/// it can be checked without a screen.
///
/// The stick steers like a steering wheel. Only its direction counts: straight
/// up drives straight on, left and right are full turns, a diagonal turns more
/// gently, and a stick pointing backward is a full turn toward the side it
/// leans. How far it is pushed never matters beyond the dead zone.
enum ThumbStick {
    /// The width of the frosted ring.
    static let ringDiameter: CGFloat = 128
    /// The width of the knob that rides inside it.
    static let knobDiameter: CGFloat = 64
    /// How far the knob's centre can travel from the ring's centre.
    static var travel: CGFloat { (ringDiameter - knobDiameter) / 2 }

    /// The turn for a knob at `offset` from the ring's centre, in screen
    /// points with y down: −1 full left through 0 straight on to +1 full
    /// right. A knob within the dead zone of the centre gives 0.
    static func turn(for offset: CGSize, travel: CGFloat = travel) -> Double {
        let x = Double(offset.width)
        let y = Double(offset.height)
        guard travel > 0, (x * x + y * y).squareRoot() > HomeWorld.stickDeadZone * Double(travel) else { return 0 }
        // The stick's angle from straight up, positive to the right.
        let fromUp = atan2(x, -y)
        return min(max(fromUp / (Double.pi / 2), -1), 1)
    }

    /// Where the knob sits for a finger at `touch` from the ring's centre:
    /// toward the finger, held inside the ring.
    static func knobOffset(for touch: CGSize, travel: CGFloat = travel) -> CGSize {
        let length = (touch.width * touch.width + touch.height * touch.height).squareRoot()
        guard length > travel, length > 0 else { return touch }
        let scale = travel / length
        return CGSize(width: touch.width * scale, height: touch.height * scale)
    }
}

/// The controls laid over the Camera view, as in docs/mockups/camera-view.html:
/// the home button top left, the mini map top right, the thumb stick bottom
/// left and the robot's own bumper along the bottom edge. No text; each
/// control has a spoken label only. Once no mess is left the home button
/// glows teal as a hint.
struct CameraControls: View {
    let world: HomeWorld
    let colour: RobotColour
    let onShowMap: () -> Void

    var body: some View {
        ZStack {
            CameraBumper(colour: colour)
                .ignoresSafeArea()

            VStack(alignment: .leading) {
                HStack(alignment: .top) {
                    homeButton
                    Spacer()
                    MiniMap(world: world, action: onShowMap)
                }
                Spacer()
                ThumbStickControl(world: world)
                    .padding(.leading, 12)
            }
            .padding(20)
        }
    }

    private var homeButton: some View {
        Button {
            HomeButton.press(in: world)
        } label: {
            Image(systemName: "house")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(Color(hex: 0x2A2F36))
                .frame(width: 60, height: 60)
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
}

/// What a press of the home button does, the same in the Camera view and the
/// Map view.
enum HomeButton {
    /// Sends the robot home, heard and felt when that starts a trip. A press
    /// that starts nothing is silent.
    @MainActor
    static func press(in world: HomeWorld) {
        guard world.pressHome() else { return }
        GameAudio.shared.playHeadingHome()
        GameHaptics.shared.play(.headingHome)
    }
}

extension View {
    /// The teal hint glow on a round home button: a tinted face, a teal ring
    /// and a soft teal halo, shown while `isOn`. While `isPulsing` two teal
    /// rings also spread out from the button's edge and fade, keeping time
    /// with the dock's pulse; with Reduce Motion on they stay away and the
    /// still ring is all that shows.
    func homeHintGlow(_ isOn: Bool, pulsing isPulsing: Bool = false) -> some View {
        modifier(HomeHintGlow(isOn: isOn, isPulsing: isPulsing))
    }
}

private struct HomeHintGlow: ViewModifier {
    let isOn: Bool
    let isPulsing: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let spreading = isOn && isPulsing && !reduceMotion
        content
            .overlay {
                if isOn {
                    Circle()
                        .fill(Color.accentTeal.opacity(0.25))
                        .overlay(Circle().strokeBorder(Color.accentTeal, lineWidth: 4))
                        .shadow(color: Color.accentTeal.opacity(0.8), radius: 12)
                        .allowsHitTesting(false)
                }
            }
            .overlay {
                if spreading {
                    TimelineView(.animation) { timeline in
                        let progress = MessPulse.progress(at: timeline.date)
                        ZStack {
                            ForEach(0..<HomeButtonPulse.ringCount, id: \.self) { ring in
                                let ringProgress = HomeButtonPulse.progress(ofRing: ring, at: progress)
                                Circle()
                                    .strokeBorder(Color.accentTeal, lineWidth: 3)
                                    .scaleEffect(HomeButtonPulse.scale(at: ringProgress))
                                    .opacity(HomeButtonPulse.opacity(at: ringProgress))
                            }
                        }
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .animation(.easeOut(duration: 0.3), value: isOn)
    }
}

/// The two teal rings that spread from the home button while the way home is
/// shown. Each starts at the button's edge fully seen and grows to
/// `maxScale` times its width as it fades away, over one `MessPulse.period`;
/// the second runs half a pulse behind the first.
enum HomeButtonPulse {
    /// How many rings spread at once.
    static let ringCount = 2
    /// How wide a ring has grown by the end of its pulse, as a share of the
    /// button's width.
    static let maxScale = 1.7

    /// How far through its own pulse ring `ring` is when the pulse is at
    /// `progress`, from 0 to 1. Each ring after the first is a further share
    /// of a pulse behind.
    static func progress(ofRing ring: Int, at progress: Double) -> Double {
        let behind = progress - Double(ring) / Double(ringCount)
        let wrapped = behind.truncatingRemainder(dividingBy: 1)
        return wrapped < 0 ? wrapped + 1 : wrapped
    }

    /// How large a ring is at `progress` through its pulse.
    static func scale(at progress: Double) -> Double {
        1 + (maxScale - 1) * progress
    }

    /// How strongly a ring shows at `progress` through its pulse.
    static func opacity(at progress: Double) -> Double {
        1 - progress
    }
}

/// The teal ring that pulses around leftover mess while the hint shows: it
/// grows from the mess and fades as it goes, over and over.
enum MessPulse {
    /// How long one pulse takes, in seconds.
    static let period = 1.2

    /// How far through its pulse the ring is at `time`, from 0 to 1.
    static func progress(at time: Date) -> Double {
        let seconds = time.timeIntervalSinceReferenceDate
        return (seconds.truncatingRemainder(dividingBy: period)) / period
    }
}

/// The frosted ring and its knob. Touching anywhere in the ring pulls the
/// knob toward the finger and turns the robot; letting go springs the knob
/// back and the robot drives straight on.
private struct ThumbStickControl: View {
    let world: HomeWorld

    @State private var knob: CGSize = .zero

    var body: some View {
        let ring = ThumbStick.ringDiameter
        ZStack {
            Circle()
                .fill(.white.opacity(0.3))
                .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 2))
            Circle()
                .fill(RadialGradient(
                    colors: [.white, Color(hex: 0xD2D6DB)],
                    center: UnitPoint(x: 0.35, y: 0.3),
                    startRadius: 0,
                    endRadius: ThumbStick.knobDiameter * 0.8
                ))
                .frame(width: ThumbStick.knobDiameter, height: ThumbStick.knobDiameter)
                .shadow(color: .black.opacity(0.4), radius: 7, y: 6)
                .offset(knob)
        }
        .frame(width: ring, height: ring)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    let touch = CGSize(width: drag.location.x - ring / 2, height: drag.location.y - ring / 2)
                    knob = ThumbStick.knobOffset(for: touch)
                    world.turn(ThumbStick.turn(for: knob))
                }
                .onEnded { _ in
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.6)) { knob = .zero }
                    world.letGo()
                }
        )
        .accessibilityElement()
        .accessibilityLabel("Steering stick")
    }
}

/// A small frosted card with the home from above: its outline and inner
/// walls, closed rooms in flat grey behind their oak doors, the cleaned floor
/// in teal, each mess left as a small dark dot, and the robot as a dot with
/// its heading. While the hint shows, a teal ring pulses around each mess
/// left. Once no mess is left the reward parcel waits beside the dock in a
/// teal ring, and while the way home is shown a teal ring pulses around the
/// dock in time with the home button. It is placed with the same `MapLayout` the Map view uses, so the
/// robot sits where it does there and faces the same way. Tapping it opens
/// the Map view.
private struct MiniMap: View {
    let world: HomeWorld
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Read here, in the body, so the card redraws as the robot moves.
        let robot = world.robotPosition
        let heading = world.heading
        let cleaned = world.cleanedCells
        let messes = world.messes.map(\.position)
        let pickUps = world.pickUpFlights
        let hint = world.isHintShowing
        let plan = world.plan
        let parcel = world.parcelSpot
        let parcelScale = world.parcelScale
        let wayHome = world.isShowingWayHome
        let trail = world.trailHome
        let still = reduceMotion

        Button(action: action) {
            TimelineView(.animation(paused: !hint && !(wayHome && !still))) { timeline in
                let pulse = hint ? MessPulse.progress(at: timeline.date) : nil
                let dockPulse = wayHome ? DockPulse.progress(at: timeline.date, still: still) : nil
                Canvas { context, size in
                    let layout = MapLayout(planSize: plan.size, fitting: CGRect(origin: .zero, size: size).insetBy(dx: 4, dy: 4))
                    MiniMapArt.draw(plan: plan, cleaned: cleaned, messes: messes, pickUps: pickUps, pulse: pulse,
                                    dockPulse: dockPulse, trail: trail,
                                    parcel: parcel, parcelScale: parcelScale,
                                    robot: robot, heading: heading, layout: layout, in: context)
                }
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
        .accessibilityLabel("Open the map view")
    }
}

/// Draws the mini map in screen points, so its lines keep their weight
/// however small the home is scaled.
private enum MiniMapArt {
    private static let ink = Color(hex: 0x2A2F36)

    /// Draws the card. `pulse` is how far through its pulse the hint ring
    /// is, or nil when the hint is not showing, and `dockPulse` the same for
    /// the ring around the dock while the way home is shown. `trail` is the
    /// dots leading to the dock, empty unless the way home is shown.
    static func draw(plan: FloorPlan, cleaned: Set<FloorCell>, messes: [HomePoint], pickUps: [PickUpFlight],
                     pulse: Double?, dockPulse: Double?, trail: [HomePoint], parcel: HomePoint?, parcelScale: Double,
                     robot: HomePoint, heading: Double, layout: MapLayout, in context: GraphicsContext) {
        let home = layout.homeFrame
        context.fill(Path(roundedRect: home, cornerRadius: 4), with: .color(Color(hex: 0xF2F3F5)))
        for room in plan.closedRooms {
            let corner = layout.screenPoint(for: HomePoint(x: room.frame.minX, y: room.frame.minY))
            let size = CGSize(width: room.frame.width * layout.scale, height: room.frame.height * layout.scale)
            context.fill(Path(CGRect(origin: corner, size: size)), with: .color(ClosedRoomArt.floor))
        }

        let side = HomeWorld.cellSize * layout.scale
        var band = Path()
        for cell in cleaned {
            let corner = layout.screenPoint(for: HomePoint(x: Double(cell.column) * HomeWorld.cellSize,
                                                           y: Double(cell.row) * HomeWorld.cellSize))
            band.addRect(CGRect(x: corner.x, y: corner.y, width: side, height: side))
        }
        var floor = context
        floor.clip(to: Path(home))
        floor.fill(band, with: .color(Color(hex: 0x7FD6CC)))

        var walls = Path()
        for wall in plan.walls {
            walls.move(to: layout.screenPoint(for: wall.start))
            walls.addLine(to: layout.screenPoint(for: wall.end))
        }
        context.stroke(walls, with: .color(ink), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        for doorway in plan.closedDoorways {
            ClosedRoomArt.drawDoor(from: layout.screenPoint(for: doorway.span.start),
                                   to: layout.screenPoint(for: doorway.span.end), width: 2.5,
                                   of: plan.place, in: context)
        }
        context.stroke(Path(roundedRect: home, cornerRadius: 4), with: .color(ink), lineWidth: 3)

        var crumbs = Path()
        var rings = Path()
        for mess in messes {
            let spot = layout.screenPoint(for: mess)
            crumbs.addEllipse(in: CGRect(x: spot.x - 1.5, y: spot.y - 1.5, width: 3, height: 3))
            if let pulse {
                let radius = 3 + 7 * pulse
                rings.addEllipse(in: CGRect(x: spot.x - radius, y: spot.y - radius, width: 2 * radius, height: 2 * radius))
            }
        }
        // Caught crumbs slide into the robot, shrinking as they go.
        for pickUp in pickUps where pickUp.scale > 0 {
            let spot = layout.screenPoint(for: pickUp.position)
            let radius = 1.5 * pickUp.scale
            crumbs.addEllipse(in: CGRect(x: spot.x - radius, y: spot.y - radius, width: 2 * radius, height: 2 * radius))
        }
        context.fill(crumbs, with: .color(ink))
        if let pulse {
            context.stroke(rings, with: .color(Color.accentTeal.opacity(1 - pulse)), lineWidth: 1.5)
        }

        context.fill(TrailDots.path(for: trail.map(layout.screenPoint(for:)), radius: TrailDots.miniMapRadius),
                     with: .color(Color.accentTeal.opacity(TrailDots.opacity)))

        let dock = layout.screenPoint(for: plan.dockPosition)
        context.fill(Path(roundedRect: CGRect(x: dock.x - 6, y: dock.y - 4, width: 8, height: 8), cornerRadius: 2),
                     with: .color(ink))
        if let dockPulse {
            let radius = DockPulse.miniMapRadius(at: dockPulse)
            let centre = CGPoint(x: dock.x - 2, y: dock.y)
            context.stroke(Path(ellipseIn: CGRect(x: centre.x - radius, y: centre.y - radius,
                                                  width: 2 * radius, height: 2 * radius)),
                           with: .color(Color.accentTeal.opacity(DockPulse.opacity(at: dockPulse))), lineWidth: 1.5)
        }
        if let parcel {
            ParcelMarkArt.draw(at: layout.screenPoint(for: parcel), side: 7 * parcelScale, lineWidth: 1.5, in: context)
        }

        let centre = layout.screenPoint(for: robot)
        let ahead = HomePoint(angle: heading)
        var nose = Path()
        nose.move(to: centre)
        nose.addLine(to: CGPoint(x: centre.x + ahead.x * 11, y: centre.y + ahead.y * 11))
        context.stroke(nose, with: .color(ink), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        let dot = Path(ellipseIn: CGRect(x: centre.x - 6, y: centre.y - 6, width: 12, height: 12))
        context.fill(dot, with: .color(.accentTeal))
        context.stroke(dot, with: .color(ink), lineWidth: 2)
    }
}

/// The front of the robot's own bumper, seen from on top of it: a wide,
/// shallow arc in the robot's colour rising from the bottom edge, with a dark
/// sensor bar and a teal light. Drawn flat over the scene; it takes no
/// touches.
private struct CameraBumper: View {
    let colour: RobotColour

    var body: some View {
        GeometryReader { geometry in
            let shell = colour.shell
            // As wide as in the mockup, but never under the stick.
            let width = max(0, min(500, geometry.size.width - 2 * 190))
            let rise: CGFloat = 46
            let bottom = geometry.size.height
            let midX = geometry.size.width / 2
            // The ellipse dips below the screen so only its top shows.
            let arc = CGRect(x: midX - width / 2, y: bottom - rise, width: width, height: rise * 4)

            ZStack {
                Ellipse()
                    .fill(LinearGradient(colors: [shell.light, shell.dark],
                                         startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.3)))
                    .overlay(Ellipse().strokeBorder(.black.opacity(0.18), lineWidth: 2))
                    .frame(width: arc.width, height: arc.height)
                    .position(x: arc.midX, y: arc.midY)
                Capsule()
                    .fill(Color(hex: 0x1E2227))
                    .frame(width: min(120, width * 0.24), height: 14)
                    .position(x: midX, y: bottom - 27)
                Circle()
                    .fill(Color.accentTeal)
                    .frame(width: 8, height: 8)
                    .position(x: midX, y: bottom - 27)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

#Preview(traits: .landscapeLeft) {
    let world = HomeWorld()
    world.place(at: HomePoint(x: 150, y: 250), heading: -.pi / 3)
    return ZStack {
        Color(hex: 0xE6E3DE).ignoresSafeArea()
        CameraControls(world: world, colour: .white) {}
    }
}
