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
/// control has a spoken label only.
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
            world.sendHome()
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
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Send the robot home to its dock")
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
/// walls, the cleaned floor in teal, and the robot as a dot with its heading.
/// It is placed with the same `MapLayout` the Map view uses, so the robot
/// sits where it does there and faces the same way. Tapping it opens the Map
/// view.
private struct MiniMap: View {
    let world: HomeWorld
    let action: () -> Void

    var body: some View {
        // Read here, in the body, so the card redraws as the robot moves.
        let robot = world.robotPosition
        let heading = world.heading
        let cleaned = world.cleanedCells
        let plan = world.plan

        Button(action: action) {
            Canvas { context, size in
                let layout = MapLayout(planSize: plan.size, fitting: CGRect(origin: .zero, size: size).insetBy(dx: 4, dy: 4))
                MiniMapArt.draw(plan: plan, cleaned: cleaned, robot: robot, heading: heading, layout: layout, in: context)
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

    static func draw(plan: FloorPlan, cleaned: Set<FloorCell>, robot: HomePoint, heading: Double,
                     layout: MapLayout, in context: GraphicsContext) {
        let home = layout.homeFrame
        context.fill(Path(roundedRect: home, cornerRadius: 4), with: .color(Color(hex: 0xF2F3F5)))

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
        context.stroke(Path(roundedRect: home, cornerRadius: 4), with: .color(ink), lineWidth: 3)

        let dock = layout.screenPoint(for: plan.dockPosition)
        context.fill(Path(roundedRect: CGRect(x: dock.x - 6, y: dock.y - 4, width: 8, height: 8), cornerRadius: 2),
                     with: .color(ink))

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
