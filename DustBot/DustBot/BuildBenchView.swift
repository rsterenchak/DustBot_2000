//
//  BuildBenchView.swift
//  DustBot
//

import AudioToolbox
import AVFoundation
import SwiftUI

/// The Build bench: the robot turned over on a round mat on the left, with a
/// dashed outline for every missing part, and a frosted tray of loose parts on
/// the right. The player drags each part onto its outline; once every part is
/// in, `onComplete` runs.
///
/// Everything on the bench is drawn from the robot's catalog entry, so any
/// model works here without a view of its own.
struct BuildBenchView: View {
    let onComplete: () -> Void

    @State private var bench: BuildBench
    @State private var audio = BenchAudio()

    /// The tray part under the player's finger, and how far it has moved.
    @State private var heldID: BuildBench.LoosePart.ID?
    @State private var dragOffset: CGSize = .zero

    /// Where the 300 × 300 robot picture sits on screen, so a drop point can
    /// be turned into bench coordinates.
    @State private var robotFrame: CGRect = .zero

    private static let space = "buildBench"
    private static let padding: CGFloat = 24
    private static let traySpacing: CGFloat = 12
    private static let trayInset: CGFloat = 16

    init(model: RobotModel, onComplete: @escaping () -> Void) {
        self.onComplete = onComplete
        _bench = State(initialValue: BuildBench(model: model))
    }

    var body: some View {
        GeometryReader { geometry in
            let trayWidth = min(280, geometry.size.width * 0.34)
            let matDiameter = max(0, min(
                geometry.size.height - 2 * Self.padding,
                geometry.size.width - trayWidth - 3 * Self.padding
            ))
            // The mockup's mat is 342 points across around a 300-point robot.
            let scale = matDiameter / 342

            HStack(spacing: Self.padding) {
                mat(diameter: matDiameter, scale: scale)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                tray(width: trayWidth, height: geometry.size.height - 2 * Self.padding, benchScale: scale)
                    .zIndex(1)
            }
            .padding(Self.padding)
        }
        .coordinateSpace(name: Self.space)
        .background {
            LinearGradient(colors: [Color(hex: 0xF2F3F5), Color(hex: 0xD2D5DA)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        }
        .task(id: bench.isComplete) {
            guard bench.isComplete else { return }
            // Leave time for the last part's name to be heard.
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { onComplete() }
        }
    }

    // MARK: - The robot on its mat

    private func mat(diameter: CGFloat, scale: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color(hex: 0xE4E6E9), Color(hex: 0xBEC2C8)],
                        center: UnitPoint(x: 0.5, y: 0.4),
                        startRadius: 0,
                        endRadius: diameter / 2
                    )
                    .shadow(.inner(color: .black.opacity(0.18), radius: 7, y: 6))
                )
                .frame(width: diameter, height: diameter)

            TimelineView(.periodic(from: .now, by: 0.5)) { timeline in
                let glowing = glowingSlots(at: timeline.date)
                Canvas { context, _ in
                    context.scaleBy(x: scale, y: scale)
                    RobotArt.drawBody(bench.model.bodyShape, in: context)
                    for (slot, part) in bench.model.parts.enumerated() {
                        var slotContext = context
                        slotContext.translateBy(x: part.outlinePosition.x, y: part.outlinePosition.y)
                        if bench.isFilled(slot) {
                            PartArt.draw(part.kind, in: slotContext)
                        } else {
                            PartArt.drawOutline(part.kind, glowing: glowing.contains(slot), in: slotContext)
                        }
                    }
                }
            }
            .frame(width: 300 * scale, height: 300 * scale)
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .named(Self.space))
            } action: { frame in
                robotFrame = frame
            }
            .accessibilityElement()
            .accessibilityLabel("Robot turned over, showing where its parts go")
        }
    }

    /// The outlines lit teal: those matching the part in hand, or the hint
    /// once the player has paused.
    private func glowingSlots(at date: Date) -> Set<Int> {
        var slots = Set<Int>()
        if let held = bench.heldKind {
            for (slot, part) in bench.model.parts.enumerated() where part.kind == held && !bench.isFilled(slot) {
                slots.insert(slot)
            }
        }
        if let hint = bench.hintSlot(at: date) {
            slots.insert(hint)
        }
        return slots
    }

    // MARK: - The tray of loose parts

    private func tray(width: CGFloat, height: CGFloat, benchScale: CGFloat) -> some View {
        // Cells are sized for the model's full set of parts, so they keep
        // their size as parts leave the tray.
        let rowCount = CGFloat(max(1, (bench.model.parts.count + 1) / 2))
        let cellWidth = (width - 2 * Self.trayInset - Self.traySpacing) / 2
        let cellHeight = min(
            120,
            (height - 2 * Self.trayInset - (rowCount - 1) * Self.traySpacing) / rowCount
        )
        let rows = stride(from: 0, to: bench.tray.count, by: 2).map {
            Array(bench.tray[$0..<min($0 + 2, bench.tray.count)])
        }

        return VStack(spacing: Self.traySpacing) {
            ForEach(rows, id: \.first?.id) { row in
                HStack(spacing: Self.traySpacing) {
                    ForEach(row) { part in
                        trayCell(part, width: cellWidth, height: cellHeight, benchScale: benchScale)
                            .zIndex(heldID == part.id ? 1 : 0)
                    }
                    if row.count == 1 {
                        Color.clear.frame(width: cellWidth, height: cellHeight)
                    }
                }
                .zIndex(row.contains { $0.id == heldID } ? 1 : 0)
            }
        }
        .padding(Self.trayInset)
        .frame(width: width)
        .background {
            RoundedRectangle(cornerRadius: 28)
                .fill(.ultraThinMaterial)
                .overlay(RoundedRectangle(cornerRadius: 28).fill(.white.opacity(0.6)))
                .shadow(color: .black.opacity(0.18), radius: 12, y: 10)
        }
        .frame(maxHeight: .infinity)
    }

    private func trayCell(
        _ part: BuildBench.LoosePart,
        width: CGFloat,
        height: CGFloat,
        benchScale: CGFloat
    ) -> some View {
        let size = PartArt.size(of: part.kind)
        let fit = min((width - 12) / size.width, (height - 12) / size.height, 1.2 * benchScale)
        let isHeld = heldID == part.id
        // In hand, a part grows to the size of its outline on the robot.
        let artScale = isHeld ? benchScale : fit

        return ZStack {
            RoundedRectangle(cornerRadius: 20)
                .fill(Color(hex: 0xE8EAED))
            Canvas { context, canvasSize in
                context.translateBy(x: canvasSize.width / 2, y: canvasSize.height / 2)
                context.scaleBy(x: artScale, y: artScale)
                PartArt.draw(part.kind, in: context)
            }
            .frame(width: size.width * artScale, height: size.height * artScale)
            .shadow(color: .black.opacity(isHeld ? 0.3 : 0), radius: 8, y: 12)
            .offset(isHeld ? dragOffset : .zero)
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isHeld)
            .gesture(dragGesture(for: part))
        }
        .frame(width: width, height: height)
        .accessibilityElement()
        .accessibilityLabel(part.kind.spokenName)
    }

    private func dragGesture(for part: BuildBench.LoosePart) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
            .onChanged { value in
                if heldID == nil {
                    heldID = part.id
                    bench.pickUp(part.id)
                }
                guard heldID == part.id else { return }
                dragOffset = value.translation
            }
            .onEnded { value in
                guard heldID == part.id else { return }
                switch bench.drop(part.id, at: benchPoint(value.location)) {
                case .snapped:
                    audio.partSnapped(part.kind)
                    heldID = nil
                    dragOffset = .zero
                case .returned:
                    // Float back to the tray, with no sound and no penalty.
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.75)) {
                        heldID = nil
                        dragOffset = .zero
                    }
                }
            }
    }

    /// A point on screen, in the robot picture's 300 × 300 coordinates.
    private func benchPoint(_ location: CGPoint) -> CGPoint {
        guard robotFrame.width > 0 else { return CGPoint(x: -.infinity, y: -.infinity) }
        let unit = 300 / robotFrame.width
        return CGPoint(
            x: (location.x - robotFrame.minX) * unit,
            y: (location.y - robotFrame.minY) * unit
        )
    }
}

// MARK: - Sound

/// Every sound the Build bench makes: a snap, then the part's name spoken.
///
/// All bench audio goes through here, so the voice can be swapped for
/// recorded clips without touching the bench.
final class BenchAudio {
    private let speech = AVSpeechSynthesizer()

    /// A part has clicked into its outline.
    func partSnapped(_ kind: PartKind) {
        // The system "tock".
        AudioServicesPlaySystemSound(1105)
        let utterance = AVSpeechUtterance(string: kind.spokenName)
        utterance.preUtteranceDelay = 0.15
        speech.stopSpeaking(at: .immediate)
        speech.speak(utterance)
    }
}

// MARK: - Drawing

/// Draws the turned-over robot body, in the 300 × 300 bench picture.
private enum RobotArt {
    static func drawBody(_ shape: BodyShape, in context: GraphicsContext) {
        let body: Path
        let bounds: CGRect
        let casterY: CGFloat
        switch shape {
        case .round:
            bounds = CGRect(x: 8, y: 8, width: 284, height: 284)
            body = Path(ellipseIn: bounds)
            casterY = 50
        case .squareFront:
            var path = Path()
            path.move(to: CGPoint(x: 20, y: 42))
            path.addQuadCurve(to: CGPoint(x: 48, y: 14), control: CGPoint(x: 20, y: 14))
            path.addLine(to: CGPoint(x: 252, y: 14))
            path.addQuadCurve(to: CGPoint(x: 280, y: 42), control: CGPoint(x: 280, y: 14))
            path.addLine(to: CGPoint(x: 280, y: 160))
            path.addArc(center: CGPoint(x: 150, y: 160), radius: 130,
                        startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
            path.closeSubpath()
            body = path
            bounds = CGRect(x: 20, y: 14, width: 260, height: 276)
            casterY = 44
        case .compact:
            bounds = CGRect(x: 22, y: 22, width: 256, height: 256)
            body = Path(roundedRect: bounds, cornerRadius: 58)
            casterY = 52
        }

        context.fill(body, with: .radialGradient(
            Gradient(colors: [Color(hex: 0x52575F), Color(hex: 0x17191D)]),
            center: CGPoint(x: bounds.minX + 0.38 * bounds.width, y: bounds.minY + 0.32 * bounds.height),
            startRadius: 0,
            endRadius: 0.8 * max(bounds.width, bounds.height)
        ))

        if shape == .round {
            context.stroke(Path(ellipseIn: CGRect(x: 19, y: 19, width: 262, height: 262)),
                           with: .color(Color(hex: 0x5A6068)), lineWidth: 2)
            var bumper = Path()
            bumper.addArc(center: CGPoint(x: 150, y: 150), radius: 134,
                          startAngle: .degrees(-141), endAngle: .degrees(-39), clockwise: false)
            context.stroke(bumper, with: .color(Color(hex: 0x6E757E)),
                           style: StrokeStyle(lineWidth: 9, lineCap: .round))
            for x: CGFloat in [118, 164] {
                context.fill(Path(roundedRect: CGRect(x: x, y: 76, width: 18, height: 8), cornerRadius: 3),
                             with: .color(Color(hex: 0xE0B34A)))
            }
        }

        // The front caster is built in on every model.
        context.fill(circle(x: 150, y: casterY, r: 13), with: .linearGradient(
            Gradient(colors: [Color(hex: 0xFCFCFD), Color(hex: 0xD6DAE0)]),
            startPoint: CGPoint(x: 150, y: casterY - 13),
            endPoint: CGPoint(x: 150, y: casterY + 13)
        ))
        context.fill(circle(x: 150, y: casterY, r: 5), with: .color(Color(hex: 0x1E2227)))
    }
}

/// Draws each kind of part and its dashed outline, centred on the origin, in
/// the units of the 300 × 300 bench picture.
private enum PartArt {
    /// The box a part's picture fills.
    static func size(of kind: PartKind) -> CGSize {
        switch kind {
        case .wheel: CGSize(width: 48, height: 92)
        case .sideBrush: CGSize(width: 72, height: 72)
        case .mopPad: CGSize(width: 76, height: 76)
        case .rollerBrush: CGSize(width: 136, height: 44)
        case .mopPlate: CGSize(width: 160, height: 48)
        case .dustbin: CGSize(width: 124, height: 60)
        }
    }

    static func outline(of kind: PartKind) -> Path {
        switch kind {
        case .sideBrush: circle(x: 0, y: 0, r: 30)
        case .mopPad: circle(x: 0, y: 0, r: 37)
        case .wheel: roundedRect(-20, -38, 40, 76, 13)
        case .rollerBrush: roundedRect(-62, -21, 124, 42, 21)
        case .mopPlate: roundedRect(-80, -24, 160, 48, 17)
        case .dustbin: roundedRect(-62, -30, 124, 60, 13)
        }
    }

    static func drawOutline(_ kind: PartKind, glowing: Bool, in context: GraphicsContext) {
        let path = outline(of: kind)
        if glowing {
            context.fill(path, with: .color(teal.opacity(0.25)))
            context.stroke(path, with: .color(teal), style: StrokeStyle(lineWidth: 4, dash: [9, 7]))
        } else {
            context.fill(path, with: .color(Color(hex: 0x14171A)))
            context.stroke(path, with: .color(Color(hex: 0x8B929B)), style: StrokeStyle(lineWidth: 2.5, dash: [7, 6]))
        }
    }

    static func draw(_ kind: PartKind, in context: GraphicsContext) {
        switch kind {
        case .wheel:
            context.fill(roundedRect(-18, -36, 36, 72, 12), with: .linearGradient(
                Gradient(colors: [Color(hex: 0x3A3E45), Color(hex: 0x0C0D0F)]),
                startPoint: CGPoint(x: -18, y: 0), endPoint: CGPoint(x: 18, y: 0)
            ))
            for y: CGFloat in [-24, -12, 0, 12, 24] {
                context.stroke(line(-18, y, 18, y), with: .color(Color(hex: 0x4B5058)),
                               style: StrokeStyle(lineWidth: 3, lineCap: .round))
            }
        case .sideBrush:
            for end in [CGPoint(x: 0, y: -27), CGPoint(x: 23.4, y: 13.5), CGPoint(x: -23.4, y: 13.5)] {
                context.stroke(line(0, 0, end.x, end.y), with: .color(Color(hex: 0x3A4048)),
                               style: StrokeStyle(lineWidth: 7, lineCap: .round))
            }
            context.fill(circle(x: 0, y: 0, r: 10), with: .color(Color(hex: 0x1E2227)))
            context.fill(circle(x: 0, y: 0, r: 4), with: .color(Color(hex: 0x3A4048)))
        case .mopPad:
            context.fill(circle(x: 0, y: 0, r: 34), with: mop(in: CGRect(x: -34, y: -34, width: 68, height: 68)))
            context.stroke(circle(x: 0, y: 0, r: 24), with: .color(Color(hex: 0x9AA2AB)),
                           style: StrokeStyle(lineWidth: 3, dash: [6, 6]))
            context.fill(circle(x: 0, y: 0, r: 8), with: .color(Color(hex: 0x1E2227)))
        case .rollerBrush:
            for x: CGFloat in [-64, 54] {
                context.fill(roundedRect(x, -8, 10, 16, 3), with: .color(Color(hex: 0x1E2227)))
            }
            context.fill(roundedRect(-58, -18, 116, 36, 18), with: .linearGradient(
                Gradient(colors: [Color(hex: 0xF0935A), Color(hex: 0xC55C1C)]),
                startPoint: CGPoint(x: 0, y: -18), endPoint: CGPoint(x: 0, y: 18)
            ))
            for x in stride(from: CGFloat(-44), through: 36, by: 16) {
                context.stroke(line(x, -11, x + 8, 11), with: .color(Color(hex: 0xF6CDAE)),
                               style: StrokeStyle(lineWidth: 4, lineCap: .round))
            }
        case .mopPlate:
            let plate = roundedRect(-76, -20, 152, 40, 14)
            context.fill(plate, with: mop(in: CGRect(x: -76, y: -20, width: 152, height: 40)))
            context.stroke(plate, with: .color(Color(hex: 0xB4BBC3)), lineWidth: 1.5)
            context.stroke(roundedRect(-66, -11, 132, 22, 8), with: .color(Color(hex: 0x9AA2AB)),
                           style: StrokeStyle(lineWidth: 3, dash: [6, 6]))
            for x: CGFloat in [-46, 46] {
                context.fill(circle(x: x, y: 0, r: 5), with: .color(Color(hex: 0x1E2227)))
            }
        case .dustbin:
            let bin = roundedRect(-58, -26, 116, 52, 10)
            context.fill(bin, with: .color(Color(hex: 0x4E555E)))
            context.stroke(bin, with: .color(Color(hex: 0x2A2F36)), lineWidth: 2)
            context.fill(roundedRect(-48, -18, 96, 26, 6), with: .color(Color(hex: 0x9AA3AD).opacity(0.55)))
            for dust in [(-30.0, -2.0, 4.0), (-14, -8, 3), (6, 0, 4), (24, -6, 3)] {
                context.fill(circle(x: dust.0, y: dust.1, r: dust.2), with: .color(Color(hex: 0x5B4634)))
            }
            context.fill(roundedRect(-18, 13, 36, 8, 4), with: .color(teal))
        }
    }

    private static let teal = Color(hex: 0x19B5A5)

    /// The soft white shading of a mop pad or plate filling `bounds`.
    private static func mop(in bounds: CGRect) -> GraphicsContext.Shading {
        .radialGradient(
            Gradient(colors: [Color(hex: 0xF6F7F9), Color(hex: 0xC3C9D0)]),
            center: CGPoint(x: bounds.minX + 0.38 * bounds.width, y: bounds.minY + 0.32 * bounds.height),
            startRadius: 0,
            endRadius: 0.8 * max(bounds.width, bounds.height)
        )
    }
}

private func circle(x: CGFloat, y: CGFloat, r: CGFloat) -> Path {
    Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
}

private func roundedRect(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ radius: CGFloat) -> Path {
    Path(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerRadius: radius)
}

private func line(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat) -> Path {
    var path = Path()
    path.move(to: CGPoint(x: x1, y: y1))
    path.addLine(to: CGPoint(x: x2, y: y2))
    return path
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
    BuildBenchView(model: RobotCatalog.round) {}
}
