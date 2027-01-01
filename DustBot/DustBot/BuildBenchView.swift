//
//  BuildBenchView.swift
//  DustBot
//

import AVFoundation
import SwiftUI

/// The Build bench: the robot turned over on a round mat, with a dashed
/// outline for every missing part, and a frosted tray of loose parts on the
/// right. The player drags each part onto its outline; once every part is in,
/// `onComplete` runs.
///
/// Once more than one model is owned, a column of the owned robots seen from
/// above stands at the left edge. Tapping one picks it with a click and a
/// light tap, the teal ring moves to it, and its body and parts replace the
/// ones on the bench. The column is only for before the build: it fades away
/// and takes no touches from the moment the first part is picked up.
///
/// Everything on the bench is drawn from the robot's catalog entry, so any
/// model works here without a view of its own.
struct BuildBenchView: View {
    let model: RobotModel
    var colour: RobotColour = .charcoal
    var choices = BenchChoices(.starting)
    var onPickModel: (Int) -> Void = { _ in }
    let onComplete: () -> Void

    @State private var bench: BuildBench
    @State private var audio = BenchAudio()

    /// The tray part under the player's finger, and how far it has moved.
    @State private var heldID: BuildBench.LoosePart.ID?
    @State private var dragOffset: CGSize = .zero

    private static let space = "buildBench"
    private static let traySpacing: CGFloat = 12
    private static let trayInset: CGFloat = 16

    init(
        model: RobotModel,
        colour: RobotColour = .charcoal,
        choices: BenchChoices = BenchChoices(.starting),
        onPickModel: @escaping (Int) -> Void = { _ in },
        onComplete: @escaping () -> Void
    ) {
        self.model = model
        self.colour = colour
        self.choices = choices
        self.onPickModel = onPickModel
        self.onComplete = onComplete
        _bench = State(initialValue: BuildBench(model: model))
    }

    var body: some View {
        GeometryReader { geometry in
            let layout = BenchLayout(size: geometry.size, choiceCount: choices.models.count)
            let scale = layout.benchScale

            ZStack(alignment: .topLeading) {
                Color.clear
                ForEach(Array(choices.models.enumerated()), id: \.element.model.id) { index, choice in
                    modelChoice(choice, frame: layout.choiceFrames[index])
                }
                mat(diameter: layout.matFrame.width, scale: scale)
                    .position(x: layout.matFrame.midX, y: layout.matFrame.midY)
                tray(width: layout.trayFrame.width, height: layout.trayFrame.height, benchScale: scale, layout: layout)
                    .frame(width: layout.trayFrame.width, height: layout.trayFrame.height)
                    .position(x: layout.trayFrame.midX, y: layout.trayFrame.midY)
                    .zIndex(1)
            }
        }
        .coordinateSpace(name: Self.space)
        .background {
            LinearGradient(colors: [Color(hex: 0xF2F3F5), Color(hex: 0xD2D5DA)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        }
        .onChange(of: model.id) {
            // A new body on the mat: every outline empty, its parts in the
            // tray, and the hint's wait started again.
            guard bench.canChangeBody else { return }
            bench = BuildBench(model: model)
        }
        .task(id: bench.isComplete) {
            guard bench.isComplete else { return }
            // Leave time for the last part's name to be heard.
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { onComplete() }
        }
    }

    // MARK: - The robots to choose from

    /// The robot seen from above, front up, in the picked colour, on a small
    /// frosted round card, with a teal ring when it is the one picked.
    private func modelChoice(_ choice: BenchChoices.ModelChoice, frame: CGRect) -> some View {
        Button {
            pick(choice)
        } label: {
            let side = frame.width
            ZStack {
                Circle()
                    .fill(.ultraThinMaterial)
                    .overlay(Circle().fill(.white.opacity(0.6)))
                    .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1))
                    .shadow(color: .black.opacity(0.2), radius: 6, y: 3)
                Canvas { context, canvasSize in
                    context.scaleBy(x: canvasSize.width / 300, y: canvasSize.height / 300)
                    RobotTopArt.draw(choice.model.bodyShape, colour: colour, glowing: false, in: context)
                }
                .frame(width: side * 0.68, height: side * 0.68)
                Circle()
                    .strokeBorder(Color.accentTeal, lineWidth: 3)
                    .opacity(choice.isSelected ? 1 : 0)
            }
            .frame(width: side, height: frame.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(bench.canChangeBody ? 1 : 0)
        .allowsHitTesting(bench.canChangeBody)
        .animation(.easeOut(duration: 0.3), value: bench.canChangeBody)
        .position(x: frame.midX, y: frame.midY)
        .accessibilityLabel(choice.spokenName)
        .accessibilityAddTraits(choice.isSelected ? .isSelected : [])
        .accessibilityHidden(!bench.canChangeBody)
    }

    /// Picks a robot with a click and a light tap, the ring sliding to it.
    /// The one already picked, or any once the build has started, does nothing.
    private func pick(_ choice: BenchChoices.ModelChoice) {
        guard bench.canChangeBody, !choice.isSelected else { return }
        GameAudio.shared.playClick()
        GameHaptics.shared.play(.choicePicked)
        withAnimation(.easeOut(duration: 0.2)) { onPickModel(choice.model.id) }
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

    private func tray(width: CGFloat, height: CGFloat, benchScale: CGFloat, layout: BenchLayout) -> some View {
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
                        trayCell(part, width: cellWidth, height: cellHeight, benchScale: benchScale, layout: layout)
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
        benchScale: CGFloat,
        layout: BenchLayout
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
        }
        .frame(width: width, height: height)
        // The whole tile takes the touch, and only the drawing on it moves.
        .contentShape(Rectangle())
        .modifier(PartDrag(
            space: Self.space,
            onMove: { drag(part, by: $0) },
            onLetGo: { letGo(of: part, middle: $0, finger: $1, layout: layout) }
        ))
        .accessibilityElement()
        .accessibilityLabel(part.kind.spokenName)
    }

    /// The finger on `part` has moved. The first part touched is picked up, and
    /// any other touched while it is held stays in the tray.
    private func drag(_ part: BuildBench.LoosePart, by translation: CGSize) {
        if heldID == nil {
            heldID = part.id
            bench.pickUp(part.id)
        }
        guard heldID == part.id else { return }
        dragOffset = translation
    }

    /// The drag on `part` is over, with the part's middle last at `middle` on
    /// screen and the finger at `finger`. Does nothing unless that part is the
    /// one held, so a part already let go of is never dropped twice.
    private func letGo(of part: BuildBench.LoosePart, middle: CGPoint, finger: CGPoint, layout: BenchLayout) {
        guard heldID == part.id else { return }
        switch bench.drop(part.id, middle: layout.benchPoint(middle), finger: layout.benchPoint(finger)) {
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

/// The drag on one tray part's tile, which ends in `onLetGo` however the touch
/// ends: lifted, or cancelled by a second finger or by the system.
///
/// Every part has its own, so a finger leaving one part says nothing about
/// another that is held.
private struct PartDrag: ViewModifier {
    let space: String
    /// How far the finger has moved since it touched the tile.
    let onMove: (CGSize) -> Void
    /// Where the part's middle and the finger last were. A lift can call this
    /// twice.
    let onLetGo: (_ middle: CGPoint, _ finger: CGPoint) -> Void

    /// Whether a touch is on the tile. SwiftUI puts this back when the touch is
    /// cancelled as well as when it is lifted; `onEnded` is only called for a
    /// lift.
    @GestureState private var isTouched = false
    @State private var lastLocation: CGPoint = .zero
    @State private var lastTranslation: CGSize = .zero
    /// The middle of the tile, where the part's middle is until it is moved.
    @State private var tileMiddle: CGPoint = .zero

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGPoint.self) { [space] tile in
                let frame = tile.frame(in: .named(space))
                return CGPoint(x: frame.midX, y: frame.midY)
            } action: { middle in
                tileMiddle = middle
            }
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(space))
                    .updating($isTouched) { _, touched, _ in touched = true }
                    .onChanged { value in
                        lastLocation = value.location
                        lastTranslation = value.translation
                        onMove(value.translation)
                    }
                    .onEnded { value in letGo(at: value.location, movedBy: value.translation) }
            )
            .onChange(of: isTouched) { _, touched in
                if !touched { letGo(at: lastLocation, movedBy: lastTranslation) }
            }
    }

    private func letGo(at finger: CGPoint, movedBy translation: CGSize) {
        onLetGo(CGPoint(x: tileMiddle.x + translation.width, y: tileMiddle.y + translation.height), finger)
    }
}

// MARK: - Sound

/// Every sound the Build bench makes: a snap, felt as a crisp tap too, then
/// the part's name spoken.
///
/// All bench audio goes through here, so the voice can be swapped for
/// recorded clips without touching the bench.
final class BenchAudio {
    private let speech = AVSpeechSynthesizer()

    /// A part has clicked into its outline.
    func partSnapped(_ kind: PartKind) {
        GameAudio.shared.playClick()
        GameHaptics.shared.play(.partSnap)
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
        /// The middle of the front caster, or nil on a robot with none.
        let casterY: CGFloat?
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
        case .sweeper:
            body = RobotTopArt.sweeperBody(inset: 0)
            bounds = body.boundingRect
            casterY = 92
        case .slim:
            body = RobotTopArt.outline(.slim, inset: 0)
            bounds = body.boundingRect
            casterY = 88
        case .scrubber:
            // The pad is where a caster would be. A short arm behind the body
            // ends under the squeegee it holds.
            let box = RobotTopArt.scrubberBody(inset: 0)
            bounds = box.boundingRect
            body = box.union(roundedRect(130, 230, 40, 42, 6))
            casterY = nil
        case .drumVac:
            body = RobotTopArt.drumVacBody(inset: 0)
            bounds = body.boundingRect
            casterY = 84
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

        // The front caster is built in on every model but the scrubber.
        guard let casterY else { return }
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
enum PartArt {
    /// The box a part's picture fills, with the part's middle in its middle.
    static func size(of kind: PartKind) -> CGSize {
        switch kind {
        case .wheel: CGSize(width: 48, height: 92)
        case .sideBrush: CGSize(width: 72, height: 72)
        case .mopPad: CGSize(width: 76, height: 76)
        case .rollerBrush: CGSize(width: 136, height: 44)
        case .mopPlate: CGSize(width: 160, height: 48)
        case .dustbin: CGSize(width: 124, height: 60)
        case .bigBrush: CGSize(width: 88, height: 88)
        case .hopper: CGSize(width: 108, height: 56)
        case .camera: CGSize(width: 96, height: 32)
        case .battery: CGSize(width: 92, height: 68)
        case .scrubPad: CGSize(width: 136, height: 136)
        case .waterTank: CGSize(width: 92, height: 74)
        case .squeegee: CGSize(width: 172, height: 50)
        case .nozzle: CGSize(width: 156, height: 36)
        case .hose: CGSize(width: 112, height: 38)
        case .filter: CGSize(width: 76, height: 76)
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
        case .bigBrush: bristles
        case .hopper: hopper(front: 80, back: 108, depth: 56)
        case .camera: cameraBar(inset: 0).union(cameraLens)
        case .battery: battery(inset: 0)
        case .scrubPad: circle(x: 0, y: 0, r: 68)
        case .waterTank: waterTank.union(waterTankCap)
        case .squeegee: squeegee(depth: 18)
        case .nozzle: nozzle(inset: 0)
        case .hose: hose(thickness: 20)
        case .filter: pleats
        }
    }

    /// The jagged edge of a big brush, 88 across from tip to tip.
    private static var bristles: Path {
        let tipCount = 16
        return Path { path in
            path.addLines((0..<2 * tipCount).map { index in
                let angle = CGFloat(index) * .pi / CGFloat(tipCount)
                let radius: CGFloat = index.isMultiple(of: 2) ? 44 : 37
                return CGPoint(x: cos(angle) * radius, y: sin(angle) * radius)
            })
            path.closeSubpath()
        }
    }

    /// A box from above, `front` wide at the front and `back` wide at the back.
    private static func hopper(front: CGFloat, back: CGFloat, depth: CGFloat) -> Path {
        Path { path in
            path.addLines([
                CGPoint(x: -front / 2, y: -depth / 2), CGPoint(x: front / 2, y: -depth / 2),
                CGPoint(x: back / 2, y: depth / 2), CGPoint(x: -back / 2, y: depth / 2),
            ])
            path.closeSubpath()
        }
    }

    /// The camera's bar with its round ends, pulled in by `inset` on every side.
    private static func cameraBar(inset: CGFloat) -> Path {
        roundedRect(-48 + inset, -12 + inset, 96 - 2 * inset, 24 - 2 * inset, 12 - inset)
    }

    /// The camera's round lens, which stands out past the bar's long sides.
    private static var cameraLens: Path { circle(x: 0, y: 0, r: 16) }

    /// The battery's block with the tab at its front, pulled in by `inset` on
    /// every side. The tab reaches down into the block so the two join.
    private static func battery(inset: CGFloat) -> Path {
        roundedRect(-46 + inset, -24 + inset, 92 - 2 * inset, 54 - 2 * inset, 8 - inset)
            .union(roundedRect(-14 + inset, -34 + inset, 28 - 2 * inset, 24, 4 - inset))
    }

    /// The water tank without its cap.
    private static var waterTank: Path { roundedRect(-46, -25, 92, 50, 12) }

    /// The tank's cap, which reaches back into the tank so the two join.
    private static var waterTankCap: Path { roundedRect(14, -37, 24, 22, 4) }

    /// The squeegee with its middle bowed 16 toward the back, reaching `depth`
    /// back from its front edge: 18 with its rubber edge, and less without it.
    private static func squeegee(depth: CGFloat) -> Path {
        // A curve's middle goes half as far as its control point.
        let front: CGFloat = -9, back = front + depth, pull: CGFloat = 32
        return Path { path in
            path.move(to: CGPoint(x: -86, y: front))
            path.addQuadCurve(to: CGPoint(x: 86, y: front), control: CGPoint(x: 0, y: front + pull))
            path.addLine(to: CGPoint(x: 86, y: back))
            path.addQuadCurve(to: CGPoint(x: -86, y: back), control: CGPoint(x: 0, y: back + pull))
            path.closeSubpath()
        }
    }

    /// The nozzle, 156 wide at the front with its back corners cut away to a neck
    /// 40 wide, pulled in by `inset` on every side.
    private static func nozzle(inset: CGFloat) -> Path {
        let side = 78 - inset, neck = 20 - inset
        let front = -18 + inset, shoulder = 0 - inset, neckFront = 10 - inset, back = 18 - inset
        return Path { path in
            path.addLines([
                CGPoint(x: -side, y: front), CGPoint(x: side, y: front),
                CGPoint(x: side, y: shoulder), CGPoint(x: neck, y: neckFront),
                CGPoint(x: neck, y: back), CGPoint(x: -neck, y: back),
                CGPoint(x: -neck, y: neckFront), CGPoint(x: -side, y: shoulder),
            ])
            path.closeSubpath()
        }
    }

    /// The point `share` of the way along the middle of the hose from its left
    /// end, and the angle the hose runs at there. It bends 9 toward the front and
    /// then 9 toward the back.
    private static func hoseMiddle(at share: CGFloat) -> (point: CGPoint, angle: CGFloat) {
        let reach: CGFloat = 46, bend: CGFloat = 9
        let turn = 2 * .pi * share
        return (CGPoint(x: (2 * share - 1) * reach, y: -bend * sin(turn)),
                atan2(-bend * .pi * cos(turn), reach))
    }

    /// The hose with its two round ends: 112 long when it is 20 thick, and
    /// shorter by as much as it is thinner.
    private static func hose(thickness: CGFloat) -> Path {
        let steps = 48
        let middles = (0...steps).map { hoseMiddle(at: CGFloat($0) / CGFloat(steps)) }
        func side(_ middle: (point: CGPoint, angle: CGFloat), _ away: CGFloat) -> CGPoint {
            CGPoint(x: middle.point.x - sin(middle.angle) * away, y: middle.point.y + cos(middle.angle) * away)
        }
        let start = middles[0], end = middles[steps]
        let half = thickness / 2
        return Path { path in
            path.addLines(middles.map { side($0, -half) })
            path.addArc(center: end.point, radius: half, startAngle: .radians(end.angle - .pi / 2),
                        endAngle: .radians(end.angle + .pi / 2), clockwise: false)
            for middle in middles.reversed() {
                path.addLine(to: side(middle, half))
            }
            path.addArc(center: start.point, radius: half, startAngle: .radians(start.angle + .pi / 2),
                        endAngle: .radians(start.angle + 3 * .pi / 2), clockwise: false)
            path.closeSubpath()
        }
    }

    private static let pleatCount = 20

    /// The wavy edge of the filter, 76 across from crest to crest.
    private static var pleats: Path {
        let steps = 8 * pleatCount
        return Path { path in
            path.addLines((0..<steps).map { step in
                let angle = 2 * .pi * CGFloat(step) / CGFloat(steps)
                let radius = 36 + 2 * cos(CGFloat(pleatCount) * angle)
                return CGPoint(x: cos(angle) * radius, y: sin(angle) * radius)
            })
            path.closeSubpath()
        }
    }

    static func drawOutline(_ kind: PartKind, glowing: Bool, in context: GraphicsContext) {
        let path = outline(of: kind)
        if glowing {
            context.fill(path, with: .color(Color.accentTeal.opacity(0.25)))
            context.stroke(path, with: .color(.accentTeal), style: StrokeStyle(lineWidth: 4, dash: [9, 7]))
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
            context.fill(roundedRect(-18, 13, 36, 8, 4), with: .color(.accentTeal))
        case .bigBrush:
            context.fill(bristles, with: .color(Color(hex: CameraScene.sweeperBrushHex)))
            for index in 0..<16 {
                // From the hub out to the dip between two tips.
                let angle = (CGFloat(index) + 0.5) * .pi / 8
                context.stroke(line(cos(angle) * 16, sin(angle) * 16, cos(angle) * 36, sin(angle) * 36),
                               with: .color(Color(hex: 0xB85A20)), lineWidth: 2)
            }
            context.fill(circle(x: 0, y: 0, r: 17), with: .color(Color(hex: CameraScene.sweeperGraphiteHex)))
            context.fill(circle(x: 0, y: 0, r: 6), with: .color(Color(hex: 0x5A6068)))
        case .hopper:
            // Drawn in by half its edge, so the edge ends where the box does.
            let box = hopper(front: 76, back: 104, depth: 52)
            context.fill(box, with: .color(Color(hex: CameraScene.sweeperGraphiteHex)))
            context.fill(hopper(front: 60, back: 80, depth: 32), with: .color(Color(hex: 0x14171A)))
            context.stroke(box, with: .color(Color(hex: CameraScene.sweeperBodyHex)),
                           style: StrokeStyle(lineWidth: 4, lineJoin: .round))
        case .camera:
            // A paler edge keeps the dark bar apart from the dark body.
            context.fill(cameraBar(inset: 0), with: .color(Color(hex: 0x5A6068)))
            context.fill(cameraBar(inset: 2), with: .color(Color(hex: CameraScene.slimCameraHex)))
            context.fill(cameraLens, with: .color(Color(hex: CameraScene.slimLensHex)))
            context.fill(circle(x: 0, y: 0, r: 7), with: .color(Color(hex: CameraScene.slimCameraHex)))
        case .battery:
            context.fill(battery(inset: 0), with: .color(Color(hex: 0x5A6068)))
            context.fill(battery(inset: 2), with: .color(Color(hex: CameraScene.slimBaseHex)))
            for x: CGFloat in [-9, 3] {
                context.fill(roundedRect(x, -31, 6, 7, 1.5), with: .color(Color(hex: CameraScene.dockContactHex)))
            }
        case .scrubPad:
            context.fill(circle(x: 0, y: 0, r: 68), with: mop(in: CGRect(x: -68, y: -68, width: 136, height: 136)))
            context.stroke(circle(x: 0, y: 0, r: 44), with: .color(Color(hex: CameraScene.scrubberBodyHex)), lineWidth: 9)
        case .waterTank:
            // The cap first, so only what stands out from the tank shows.
            context.fill(waterTankCap, with: .color(Color(hex: CameraScene.scrubberBodyHex)))
            context.fill(waterTank, with: .color(Color(hex: CameraScene.scrubberPadHex)))
            context.fill(roundedRect(-41, -20, 82, 40, 8), with: .color(Color(hex: CameraScene.scrubberWaterHex)))
        case .squeegee:
            context.fill(squeegee(depth: 18), with: .color(Color(hex: CameraScene.scrubberBlackHex)))
            context.fill(squeegee(depth: 12), with: .color(Color(hex: CameraScene.scrubberSqueegeeHex)))
        case .nozzle:
            // The pale lip goes all the way round the dark mouth.
            context.fill(nozzle(inset: 0), with: .color(Color(hex: CameraScene.drumVacClipHex)))
            context.fill(nozzle(inset: 4), with: .color(Color(hex: CameraScene.drumVacBlackHex)))
        case .hose:
            // A paler edge and ribs keep the hose apart from the dark body.
            context.fill(hose(thickness: 20), with: .color(Color(hex: CameraScene.drumVacPlateHex)))
            context.fill(hose(thickness: 16), with: .color(Color(hex: CameraScene.drumVacHoseHex)))
            for rib in 0...12 {
                let middle = hoseMiddle(at: CGFloat(rib) / 12)
                let across = CGPoint(x: -sin(middle.angle) * 7, y: cos(middle.angle) * 7)
                context.stroke(line(middle.point.x - across.x, middle.point.y - across.y,
                                    middle.point.x + across.x, middle.point.y + across.y),
                               with: .color(Color(hex: CameraScene.drumVacPlateHex)), lineWidth: 2)
            }
        case .filter:
            context.fill(pleats, with: .color(Color(hex: 0xF6F7F9)))
            for index in 0..<pleatCount {
                // From the rim out to the dip between two crests.
                let angle = (CGFloat(index) + 0.5) * 2 * .pi / CGFloat(pleatCount)
                context.stroke(line(cos(angle) * 17, sin(angle) * 17, cos(angle) * 33, sin(angle) * 33),
                               with: .color(Color(hex: CameraScene.drumVacClipHex)), lineWidth: 2)
            }
            context.fill(circle(x: 0, y: 0, r: 17), with: .color(Color(hex: CameraScene.drumVacBodyHex)))
            context.fill(circle(x: 0, y: 0, r: 11), with: .color(Color(hex: 0x14171A)))
        }
    }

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

#Preview(traits: .landscapeLeft) {
    BuildBenchView(model: RobotCatalog.round) {}
}
