//
//  EntranceView.swift
//  DustBot
//

import SwiftUI

/// Where everything on the entrance sits for a given screen size, kept apart
/// from the drawing so every screen can be checked without one.
///
/// Every size is a fraction of the screen so the picture holds on every
/// iPhone and iPad in landscape: the robot about 60% of the screen's height
/// across, centred 38% of the way across and at mid-height, and the name with
/// the play button beneath it in the space to the robot's right.
struct EntranceLayout: Equatable {
    /// The least room kept between anything that must stay whole and the
    /// screen's edges, and between the robot and the name and button.
    static let margin: CGFloat = 16
    /// How wide the play button is when the screen has room for it.
    static let fullPlayButtonSize: CGFloat = 132
    /// The characters in the game's name, used to size it to its column.
    static let nameLength: CGFloat = 12

    let size: CGSize

    /// The square the robot is drawn in.
    var robotFrame: CGRect {
        let side = min(size.height * 0.6, size.width * 0.4)
        return CGRect(x: size.width * 0.38 - side / 2, y: size.height / 2 - side / 2, width: side, height: side)
    }

    /// The play button, round, beneath the name.
    var playButtonFrame: CGRect {
        let side = playButtonSize
        return CGRect(x: column.midX - side / 2, y: nameFrame.maxY + spacing, width: side, height: side)
    }

    /// The line the name is set on: the column's full width, one line high.
    var nameFrame: CGRect {
        let height = nameFontSize * 1.3
        let top = (size.height - (height + spacing + playButtonSize)) / 2
        return CGRect(x: column.minX, y: top, width: column.width, height: height)
    }

    /// The centre of the name.
    var namePosition: CGPoint {
        CGPoint(x: nameFrame.midX, y: nameFrame.midY)
    }

    /// The name's type size: as large as a tenth of the screen's height, but
    /// never wider than its column.
    var nameFontSize: CGFloat {
        min(size.height * 0.1, 64, column.width / (Self.nameLength * 0.62))
    }

    /// The space to the robot's right, between the margins, that holds the
    /// name and the play button.
    private var column: CGRect {
        let left = robotFrame.maxX + max(Self.margin, size.width * 0.03)
        let right = size.width - Self.margin
        return CGRect(x: left, y: Self.margin, width: max(0, right - left), height: size.height - 2 * Self.margin)
    }

    private var playButtonSize: CGFloat {
        min(Self.fullPlayButtonSize, size.height * 0.36, column.width)
    }

    private var spacing: CGFloat {
        size.height * 0.06
    }
}

/// The entrance: the robot from above at work on the wood floor, as on the
/// app icon, with a pale cleaned trail and sparkles behind it and crumbs ahead
/// of it, and to its right the game's name over one large play button.
///
/// The robot drifts a little along its heading and back, the sparkles twinkle
/// and the button's teal glow pulses; with Reduce Motion on everything is
/// still. Pressing play clicks and runs `onPlay`. The name is the only text
/// in the game; the button carries a spoken label.
struct EntranceView: View {
    let model: RobotModel
    let colour: RobotColour
    let onPlay: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isGlowBright = false

    /// How far the robot drifts each way along its heading.
    private static let drift: CGFloat = 4

    var body: some View {
        GeometryReader { geometry in
            // The floor and trail run to the screen's very edges; the layout
            // keeps the robot, name and button inside the safe area.
            let insets = geometry.safeAreaInsets
            let screen = geometry.size
            let layout = EntranceLayout(size: CGSize(width: screen.width - insets.leading - insets.trailing,
                                                     height: screen.height - insets.top - insets.bottom))
            let origin = CGPoint(x: insets.leading, y: insets.top)
            let robot = layout.robotFrame.offsetBy(dx: origin.x, dy: origin.y)

            ZStack(alignment: .topLeading) {
                WoodFloorArt()
                trail(to: robot, screen: screen)
                crumbs(around: robot)
                movingRobot(in: robot, heading: heading(from: CGPoint(x: 0, y: screen.height), to: robot))
                name(layout: layout)
                    .position(x: origin.x + layout.namePosition.x, y: origin.y + layout.namePosition.y)
                playButton(size: layout.playButtonFrame.width)
                    .position(x: origin.x + layout.playButtonFrame.midX, y: origin.y + layout.playButtonFrame.midY)
            }
        }
        .ignoresSafeArea()
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) {
                isGlowBright = true
            }
        }
    }

    // MARK: - The floor

    /// The pale band the robot has already cleaned, from the bottom-left
    /// corner to under the robot, with white sparkles along it.
    private func trail(to robot: CGRect, screen: CGSize) -> some View {
        let start = CGPoint(x: 0, y: screen.height)
        let direction = heading(from: start, to: robot)
        let end = CGPoint(x: robot.midX, y: robot.midY)
        let width = robot.width * 0.55
        // Sparkles only on the part of the band the robot does not cover.
        let visible = max(0, hypot(end.x - start.x, end.y - start.y) - robot.width / 2)
        let across = CGVector(dx: -direction.dy, dy: direction.dx)
        let spots: [(along: CGFloat, side: CGFloat, size: CGFloat)] = [
            (0.14, 0.18, 0.1),
            (0.32, -0.22, 0.07),
            (0.5, 0.12, 0.09),
            (0.68, -0.16, 0.06),
            (0.86, 0.2, 0.08),
        ]

        return ZStack(alignment: .topLeading) {
            Path { path in
                path.move(to: start)
                path.addLine(to: end)
            }
            .stroke(.white.opacity(0.42), style: StrokeStyle(lineWidth: width, lineCap: .round))

            TimelineView(.animation(paused: reduceMotion)) { timeline in
                let time = timeline.date.timeIntervalSinceReferenceDate
                ZStack(alignment: .topLeading) {
                    ForEach(spots.indices, id: \.self) { index in
                        let spot = spots[index]
                        let side = robot.width * spot.size
                        SparkleGlyph(isTeal: false)
                            .frame(width: side, height: side)
                            .scaleEffect(reduceMotion ? 1 : SparkleGlyph.twinkle(at: time, index: index))
                            .position(
                                x: start.x + direction.dx * visible * spot.along + across.dx * width * spot.side,
                                y: start.y + direction.dy * visible * spot.along + across.dy * width * spot.side
                            )
                    }
                }
            }
        }
        .frame(width: screen.width, height: screen.height)
        .accessibilityHidden(true)
    }

    /// A small cluster of dark crumbs up and to the right of the robot, the
    /// mess it is heading for.
    private func crumbs(around robot: CGRect) -> some View {
        Canvas { context, _ in
            let radius = robot.width / 2
            let spots: [(x: CGFloat, y: CGFloat, size: CGFloat)] = [
                (0.6, -1.1, 0.06), (0.82, -0.9, 0.045), (0.95, -1.18, 0.035),
                (0.72, -1.3, 0.03), (1.0, -0.72, 0.042), (0.5, -1.28, 0.028),
            ]
            for spot in spots {
                let r = radius * spot.size
                let centre = CGPoint(x: robot.midX + radius * spot.x, y: robot.midY + radius * spot.y)
                context.fill(Path(ellipseIn: CGRect(x: centre.x - r, y: centre.y - r, width: 2 * r, height: 2 * r)),
                             with: .color(Color(hex: 0x5B4634)))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: - The robot

    /// The robot heads away from where its trail began: a unit vector in
    /// screen points, y down.
    private func heading(from start: CGPoint, to robot: CGRect) -> CGVector {
        let dx = robot.midX - start.x, dy = robot.midY - start.y
        let length = max(1, hypot(dx, dy))
        return CGVector(dx: dx / length, dy: dy / length)
    }

    private func movingRobot(in frame: CGRect, heading: CGVector) -> some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            let swing = reduceMotion ? 0 : sin(timeline.date.timeIntervalSinceReferenceDate * 1.3) * Self.drift
            Canvas { context, canvasSize in
                context.scaleBy(x: canvasSize.width / 300, y: canvasSize.height / 300)
                RobotTopArt.draw(model.bodyShape, colour: colour, glowing: true, in: context)
            }
            .frame(width: frame.width, height: frame.height)
            // The picture's front is at its top; turn it to face along the heading.
            .rotationEffect(.radians(atan2(heading.dx, -heading.dy)))
            .shadow(color: Color(hex: 0x2A1D10).opacity(0.35), radius: 14, y: 8)
            .position(x: frame.midX + heading.dx * swing, y: frame.midY + heading.dy * swing)
        }
        .accessibilityHidden(true)
    }

    // MARK: - The name and the play button

    private func name(layout: EntranceLayout) -> some View {
        Text("DustBot 2000")
            .font(.system(size: layout.nameFontSize, weight: .bold, design: .rounded))
            .foregroundStyle(Color(hex: 0x2A2F36))
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .frame(width: layout.nameFrame.width, height: layout.nameFrame.height)
            .accessibilityAddTraits(.isHeader)
    }

    private func playButton(size: CGFloat) -> some View {
        Button(action: play) {
            Image(systemName: "play.fill")
                .font(.system(size: size * 0.38, weight: .bold))
                .foregroundStyle(Color(hex: 0x2A2F36))
                // The triangle's weight sits left of its box; nudge it to look centred.
                .offset(x: size * 0.04)
                .frame(width: size, height: size)
                .background {
                    Circle()
                        .fill(.ultraThinMaterial)
                        .overlay(Circle().fill(.white.opacity(0.78)))
                        .shadow(color: .black.opacity(0.28), radius: 14, y: 4)
                }
                .overlay {
                    Circle()
                        .strokeBorder(Color.accentTeal, lineWidth: 4)
                        .shadow(color: Color.accentTeal.opacity(isGlowBright ? 0.9 : 0.5),
                                radius: isGlowBright ? 18 : 10)
                        .allowsHitTesting(false)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Play")
    }

    private func play() {
        GameAudio.shared.playClick()
        onPlay()
    }
}

// MARK: - Drawing

/// A wood floor seen from above filling its space: warm planks running across
/// with darker seams, each row's end joint staggered from the last, as on the
/// app icon.
struct WoodFloorArt: View {
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                Gradient(colors: [Color(hex: 0xDDBF93), Color(hex: 0xBE9865)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)
            ))
            let seam = Color(hex: 0xA3835A)
            let plank = max(32, size.height / 8)
            // Where each row's end joint falls, as a fraction of the plank length.
            let joints: [CGFloat] = [0.3, 0.74, 0.18, 0.6, 0.86, 0.36, 0.68, 0.22]
            let plankLength = plank * 7
            var row = 0
            var y: CGFloat = 0
            while y < size.height {
                if y > 0 {
                    var line = Path()
                    line.move(to: CGPoint(x: 0, y: y))
                    line.addLine(to: CGPoint(x: size.width, y: y))
                    context.stroke(line, with: .color(seam.opacity(0.55)), lineWidth: 1.5)
                }
                var x = joints[row % joints.count] * plankLength
                while x < size.width {
                    var joint = Path()
                    joint.move(to: CGPoint(x: x, y: y))
                    joint.addLine(to: CGPoint(x: x, y: min(size.height, y + plank)))
                    context.stroke(joint, with: .color(seam.opacity(0.45)), lineWidth: 1.5)
                    x += plankLength
                }
                y += plank
                row += 1
            }
        }
        .accessibilityHidden(true)
    }
}

#Preview(traits: .landscapeLeft) {
    EntranceView(model: RobotCatalog.round, colour: .white) {}
}
