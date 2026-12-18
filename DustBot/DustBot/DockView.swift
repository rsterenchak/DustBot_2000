//
//  DockView.swift
//  DustBot
//

import SwiftUI

/// The one-shot start of a clean: the first press revs the robot up, and any
/// press after that is ignored, so a double tap can never start twice.
struct DockLaunch: Equatable {
    private(set) var isRevving = false

    /// Starts the rev-up. Returns whether this press did so; false once the
    /// robot is already revving.
    @discardableResult
    mutating func press() -> Bool {
        guard !isRevving else { return false }
        isRevving = true
        return true
    }
}

/// The Dock: the finished robot seen from above, sitting against its charging
/// dock, and one large frosted start button with a power picture and no text.
///
/// Pressing start plays the rev-up while the robot shakes and glows teal, then
/// the robot drives off the right of the screen and `onStart` runs.
struct DockView: View {
    let model: RobotModel
    let colour: RobotColour
    let onStart: () -> Void

    @State private var launch = DockLaunch()
    @State private var revStarted: Date?
    @State private var isDrivingOff = false

    /// How long the robot revs on the dock before it drives away.
    private static let revDuration: Duration = .seconds(1.2)
    /// How long the drive off the screen takes.
    private static let driveDuration: Double = 0.7

    var body: some View {
        GeometryReader { geometry in
            let robotSize = min(geometry.size.height * 0.62, geometry.size.width * 0.36)
            let buttonSize = min(140, geometry.size.height * 0.36)

            HStack(spacing: 0) {
                dockedRobot(size: robotSize, screenWidth: geometry.size.width)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                startButton(size: buttonSize)
                    .padding(.trailing, geometry.size.width * 0.1)
            }
        }
        .background {
            LinearGradient(colors: [Color(hex: 0xF2F3F5), Color(hex: 0xD2D5DA)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        }
        .task(id: launch.isRevving) {
            guard launch.isRevving else { return }
            try? await Task.sleep(for: Self.revDuration)
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: Self.driveDuration)) {
                isDrivingOff = true
            }
            try? await Task.sleep(for: .seconds(Self.driveDuration))
            if !Task.isCancelled { onStart() }
        }
    }

    // MARK: - The robot on its dock

    private func dockedRobot(size: CGFloat, screenWidth: CGFloat) -> some View {
        HStack(spacing: -size * 0.06) {
            DockArt()
                .frame(width: size * 0.3, height: size * 1.1)
            robot(size: size, screenWidth: screenWidth)
                .zIndex(1)
        }
        .accessibilityElement()
        .accessibilityLabel("Robot on its dock")
    }

    private func robot(size: CGFloat, screenWidth: CGFloat) -> some View {
        TimelineView(.animation(paused: !launch.isRevving || isDrivingOff)) { timeline in
            Canvas { context, canvasSize in
                context.scaleBy(x: canvasSize.width / 300, y: canvasSize.height / 300)
                RobotTopArt.draw(model.bodyShape, colour: colour, glowing: launch.isRevving, in: context)
            }
            .offset(shake(at: timeline.date))
        }
        .frame(width: size, height: size)
        // The front faces away from the dock, toward the open floor.
        .rotationEffect(.degrees(90))
        .shadow(color: .black.opacity(0.22), radius: 10, y: 8)
        .shadow(color: teal.opacity(launch.isRevving ? 0.75 : 0), radius: launch.isRevving ? 28 : 0)
        .animation(.easeOut(duration: 0.3), value: launch.isRevving)
        .offset(x: isDrivingOff ? screenWidth : 0)
    }

    /// A fast, small judder while the motor revs, building up over the rev.
    private func shake(at date: Date) -> CGSize {
        guard launch.isRevving, !isDrivingOff, let revStarted else { return .zero }
        let time = date.timeIntervalSince(revStarted)
        let strength = min(1, 0.4 + time) * 3
        return CGSize(width: sin(time * 71) * strength, height: cos(time * 53) * strength * 0.6)
    }

    // MARK: - The start button

    private func startButton(size: CGFloat) -> some View {
        Button(action: press) {
            Image(systemName: "power")
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(Color(hex: 0x2A2F36))
                .frame(width: size, height: size)
                .background {
                    Circle()
                        .fill(.ultraThinMaterial)
                        .overlay(Circle().fill(.white.opacity(0.78)))
                        .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1))
                        .shadow(color: .black.opacity(0.28), radius: 14, y: 4)
                }
        }
        .buttonStyle(.plain)
        .opacity(launch.isRevving ? 0.45 : 1)
        .animation(.easeOut(duration: 0.2), value: launch.isRevving)
        .accessibilityLabel("Start")
    }

    private func press() {
        guard launch.press() else { return }
        revStarted = .now
        GameAudio.shared.playRevUp()
    }
}

private let teal = Color(hex: 0x19B5A5)

// MARK: - Drawing

/// The charging dock seen from above: a graphite block with a white top face
/// and a teal light showing it has power.
private struct DockArt: View {
    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            ZStack {
                RoundedRectangle(cornerRadius: width * 0.3)
                    .fill(LinearGradient(colors: [Color(hex: 0x3A3F46), Color(hex: 0x17191D)],
                                         startPoint: .leading, endPoint: .trailing))
                RoundedRectangle(cornerRadius: width * 0.22)
                    .fill(LinearGradient(colors: [Color(hex: 0xFCFCFD), Color(hex: 0xD6DAE0)],
                                         startPoint: .top, endPoint: .bottom))
                    .padding(width * 0.14)
                Circle()
                    .fill(teal)
                    .frame(width: width * 0.16, height: width * 0.16)
            }
            .shadow(color: .black.opacity(0.22), radius: 8, y: 6)
        }
    }
}

/// Draws the robot seen from above, right way up, in a 300 × 300 picture with
/// its front at the top: a graphite base, a top shell in the robot's colour,
/// a bumper across the front and a round sensor turret.
private enum RobotTopArt {
    static func draw(_ shape: BodyShape, colour: RobotColour, glowing: Bool, in context: GraphicsContext) {
        let base = outline(shape, inset: 0)
        context.fill(base, with: .linearGradient(
            Gradient(colors: [Color(hex: 0x3A3F46), Color(hex: 0x17191D)]),
            startPoint: CGPoint(x: 150, y: 0), endPoint: CGPoint(x: 150, y: 300)
        ))

        let shell = outline(shape, inset: 14)
        let tint = shellColour(colour)
        context.fill(shell, with: .radialGradient(
            Gradient(colors: [tint.light, tint.dark]),
            center: CGPoint(x: 114, y: 96),
            startRadius: 0,
            endRadius: 240
        ))
        context.stroke(shell, with: .color(.black.opacity(0.18)), lineWidth: 2)

        // The bumper wraps the front edge.
        var bumper = Path()
        bumper.addArc(center: CGPoint(x: 150, y: 150), radius: 141,
                      startAngle: .degrees(-145), endAngle: .degrees(-35), clockwise: false)
        context.stroke(bumper, with: .color(Color(hex: 0x6E757E)),
                       style: StrokeStyle(lineWidth: 6, lineCap: .round))

        // The sensor turret, lit teal while the robot is awake.
        context.fill(circle(x: 150, y: 112, r: 40), with: .linearGradient(
            Gradient(colors: [Color(hex: 0xFCFCFD), Color(hex: 0xD6DAE0)]),
            startPoint: CGPoint(x: 150, y: 72), endPoint: CGPoint(x: 150, y: 152)
        ))
        context.stroke(circle(x: 150, y: 112, r: 40), with: .color(Color(hex: 0xB4BBC3)), lineWidth: 2)
        context.fill(circle(x: 150, y: 112, r: 12), with: .color(Color(hex: 0x1E2227)))
        context.fill(
            Path(roundedRect: CGRect(x: 132, y: 214, width: 36, height: 10), cornerRadius: 5),
            with: .color(glowing ? teal : Color(hex: 0x8B929B))
        )
    }

    /// The body's outline from above, pulled in by `inset` on every side.
    private static func outline(_ shape: BodyShape, inset: CGFloat) -> Path {
        switch shape {
        case .round:
            return Path(ellipseIn: CGRect(x: 8, y: 8, width: 284, height: 284).insetBy(dx: inset, dy: inset))
        case .squareFront:
            let left = 20 + inset, right = 280 - inset, top = 14 + inset
            let radius = 130 - inset
            var path = Path()
            path.move(to: CGPoint(x: left, y: top + 28))
            path.addQuadCurve(to: CGPoint(x: left + 28, y: top), control: CGPoint(x: left, y: top))
            path.addLine(to: CGPoint(x: right - 28, y: top))
            path.addQuadCurve(to: CGPoint(x: right, y: top + 28), control: CGPoint(x: right, y: top))
            path.addLine(to: CGPoint(x: right, y: 160))
            path.addArc(center: CGPoint(x: 150, y: 160), radius: radius,
                        startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
            path.closeSubpath()
            return path
        case .compact:
            return Path(roundedRect: CGRect(x: 22, y: 22, width: 256, height: 256).insetBy(dx: inset, dy: inset),
                        cornerRadius: 58 - inset)
        }
    }

    /// The lit and shaded sides of the top shell for each colour.
    private static func shellColour(_ colour: RobotColour) -> (light: Color, dark: Color) {
        switch colour {
        case .charcoal: (Color(hex: 0x5A6068), Color(hex: 0x2A2F36))
        case .white: (Color(hex: 0xFCFCFD), Color(hex: 0xC9CED5))
        case .teal: (Color(hex: 0x4FD1C3), Color(hex: 0x12867A))
        case .sand: (Color(hex: 0xEADBC2), Color(hex: 0xB9A280))
        case .red: (Color(hex: 0xE0675D), Color(hex: 0x9E2F27))
        case .blue: (Color(hex: 0x6C95E0), Color(hex: 0x2C4F99))
        }
    }

    private static func circle(x: CGFloat, y: CGFloat, r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
    }
}

private extension Color {
    /// A colour written as 0xRRGGBB.
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

#Preview(traits: .landscapeLeft) {
    DockView(model: RobotCatalog.round, colour: .charcoal) {}
}
