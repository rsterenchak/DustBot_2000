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

/// The picture choices the Dock offers, worked out from the collection: a dot
/// for each owned colour and a small plan for each place with an owned room.
///
/// A row with only one thing in it is left empty, since there is nothing to
/// choose between, so a first play shows neither row. Nothing locked or
/// unowned is ever listed.
struct DockChoices: Equatable {
    struct ColourChoice: Equatable {
        let colour: RobotColour
        let isSelected: Bool

        /// The colour's name, the dot's only label.
        var spokenName: String { ParcelReveal.spokenName(for: .colour(colour)) }
    }

    struct PlaceChoice: Equatable {
        let place: Place
        let isSelected: Bool
        /// The place's plan with only the rooms owned open, as its tile shows it.
        let plan: FloorPlan

        /// The place's name, the tile's only label.
        var spokenName: String {
            switch place {
            case .home: "Home"
            case .warehouse: "Warehouse"
            case .garage: "Garage"
            }
        }
    }

    /// The owned colours in `RobotColour.allCases` order, or none when only
    /// one is owned.
    let colours: [ColourChoice]
    /// The places with an owned room in `Place.allCases` order, or none when
    /// there is only one.
    let places: [PlaceChoice]

    init(_ state: CollectionState) {
        let colours = RobotColour.allCases
            .filter(state.colours.contains)
            .map { ColourChoice(colour: $0, isSelected: $0 == state.selectedColour) }
        self.colours = colours.count > 1 ? colours : []

        let owned = Set(state.rooms.map(\.kind))
        let places = Place.allCases
            .filter { place in owned.contains { $0.place == place } }
            .map { PlaceChoice(place: $0, isSelected: $0 == state.selectedPlace, plan: $0.plan.opening(only: owned)) }
        self.places = places.count > 1 ? places : []
    }
}

/// Where everything on the Dock sits for a screen size: the robot against its
/// dock on the left, the start button on the right, the colour dots in one
/// row under the robot, the place tiles side by side above the start button
/// and the shelf button in the top left corner, in the space beside the dock.
///
/// With no dots and no tiles the robot and the start button sit exactly as
/// they always have. Every control gives a touch area of at least
/// `minimumTouch` points.
struct DockLayout: Equatable {
    static let minimumTouch: CGFloat = 44
    /// The space between neighbouring dots.
    static let dotSpacing: CGFloat = 6

    /// How wide the start button is on a screen `height` tall. The pause
    /// screen's two buttons are the same size.
    static func startDiameter(height: CGFloat) -> CGFloat { min(140, height * 0.36) }

    let size: CGSize
    /// The robot's square picture.
    let robotFrame: CGRect
    /// The charging dock, against the robot's left side.
    let dockFrame: CGRect
    let startFrame: CGRect
    /// The round button that opens the Shelf.
    let shelfFrame: CGRect
    /// The touch area of each colour dot, left to right.
    let colourFrames: [CGRect]
    /// Each place tile, left to right.
    let placeFrames: [CGRect]

    init(size: CGSize, colourCount: Int, placeCount: Int) {
        self.size = size
        let width = size.width, height = size.height
        let margin = max(10, height * 0.04)
        let gap = max(8, height * 0.03)

        let buttonSize = Self.startDiameter(height: height)
        let buttonCentreX = width * 0.9 - buttonSize / 2
        // The robot and its dock are centred in what the start button leaves.
        let leftCentreX = (width * 0.9 - buttonSize) / 2

        // The robot shrinks and moves up only when there is a row of dots to
        // make room for.
        var robotSize = min(height * 0.62, width * 0.36)
        var robotCentreY = height / 2
        var dotsCentreY: CGFloat = 0
        if colourCount > 0 {
            dotsCentreY = height - margin - Self.minimumTouch / 2
            let above = dotsCentreY - Self.minimumTouch / 2 - gap - margin
            // The dock stands a little taller than the robot.
            robotSize = min(robotSize, above / 1.1)
            robotCentreY = margin + above / 2
        }
        let robotCentreX = leftCentreX + robotSize * 0.12
        robotFrame = CGRect(x: robotCentreX - robotSize / 2, y: robotCentreY - robotSize / 2,
                            width: robotSize, height: robotSize)
        dockFrame = CGRect(x: robotCentreX - robotSize * 0.74, y: robotCentreY - robotSize * 0.55,
                           width: robotSize * 0.3, height: robotSize * 1.1)

        let shelfSide = max(Self.minimumTouch, min(72, height * 0.17, dockFrame.minX - gap - margin))
        shelfFrame = CGRect(x: margin, y: margin, width: shelfSide, height: shelfSide)

        // The tiles sit above the button, the two together centred on the
        // screen's height, and kept off the screen's right edge.
        var buttonCentreY = height / 2
        var tiles: [CGRect] = []
        if placeCount > 0 {
            let count = CGFloat(placeCount)
            var tileHeight = min(90, max(Self.minimumTouch, height * 0.22))
            var tileWidth = tileHeight * 1.4
            let widest = width - margin - (robotFrame.maxX + gap)
            if count * tileWidth + (count - 1) * gap > widest {
                tileWidth = max(Self.minimumTouch, (widest - (count - 1) * gap) / count)
                tileHeight = max(Self.minimumTouch, tileWidth / 1.4)
            }
            let rowWidth = count * tileWidth + (count - 1) * gap
            let rowMinX = min(buttonCentreX - rowWidth / 2, width - margin - rowWidth)
            let top = (height - (tileHeight + gap + buttonSize)) / 2
            tiles = (0..<placeCount).map { index in
                CGRect(x: rowMinX + CGFloat(index) * (tileWidth + gap), y: top,
                       width: tileWidth, height: tileHeight)
            }
            buttonCentreY = top + tileHeight + gap + buttonSize / 2
        }
        placeFrames = tiles
        startFrame = CGRect(x: buttonCentreX - buttonSize / 2, y: buttonCentreY - buttonSize / 2,
                            width: buttonSize, height: buttonSize)

        // The dots are centred under the robot, kept on the screen and clear
        // of the start button.
        let rowWidth = CGFloat(colourCount) * Self.minimumTouch + CGFloat(max(0, colourCount - 1)) * Self.dotSpacing
        var rowMinX = robotCentreX - rowWidth / 2
        rowMinX = min(rowMinX, startFrame.minX - gap - rowWidth)
        rowMinX = max(rowMinX, margin)
        colourFrames = (0..<colourCount).map { index in
            CGRect(x: rowMinX + CGFloat(index) * (Self.minimumTouch + Self.dotSpacing),
                   y: dotsCentreY - Self.minimumTouch / 2,
                   width: Self.minimumTouch, height: Self.minimumTouch)
        }
    }

    /// How wide the painted dot is inside its touch area.
    var dotDiameter: CGFloat { Self.minimumTouch * 0.68 }

    /// The robot with its dock: the area the two are drawn in together.
    var dockedRobotFrame: CGRect { robotFrame.union(dockFrame) }
}

/// The Dock: the finished robot seen from above, sitting against its charging
/// dock, and one large frosted start button with a power picture and no text.
///
/// Once more than one colour is owned, a row of colour dots sits under the
/// robot; once more than one place is, a small plan of each sits above the
/// start button. Tapping one picks it with a click and a light tap, and the
/// teal ring moves to it; the robot is repainted at once, and the place is
/// where the next clean happens.
///
/// A smaller frosted button in the top left corner, with a picture of a shelf,
/// runs `onShowShelf`.
///
/// Pressing start plays the rev-up while the robot shakes and glows teal, then
/// the robot drives off the right of the screen and `onStart` runs. The
/// running hum takes over from the rev-up before the robot leaves the dock.
/// While it revs the dots, plans and shelf button fade with the start button
/// and take no touches.
struct DockView: View {
    let model: RobotModel
    let colour: RobotColour
    var choices = DockChoices(.starting)
    var onPickColour: (RobotColour) -> Void = { _ in }
    var onPickPlace: (Place) -> Void = { _ in }
    var onShowShelf: () -> Void = {}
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
            let layout = DockLayout(size: geometry.size, colourCount: choices.colours.count,
                                    placeCount: choices.places.count)
            let docked = layout.dockedRobotFrame

            ZStack(alignment: .topLeading) {
                Color.clear
                ForEach(Array(choices.places.enumerated()), id: \.element.place) { index, choice in
                    placeTile(choice, frame: layout.placeFrames[index])
                }
                ForEach(Array(choices.colours.enumerated()), id: \.element.colour) { index, choice in
                    colourDot(choice, frame: layout.colourFrames[index], diameter: layout.dotDiameter)
                }
                FrostedRoundButton(size: layout.shelfFrame.width, spokenLabel: "Shelf", action: showShelf) {
                    ShelfGlyph()
                        .frame(width: layout.shelfFrame.width * 0.48, height: layout.shelfFrame.width * 0.48)
                }
                .choiceFade(launch.isRevving)
                .position(x: layout.shelfFrame.midX, y: layout.shelfFrame.midY)
                dockedRobot(size: layout.robotFrame.width, screenWidth: geometry.size.width)
                    .frame(width: docked.width, height: docked.height)
                    .position(x: docked.midX, y: docked.midY)
                startButton(size: layout.startFrame.width)
                    .position(x: layout.startFrame.midX, y: layout.startFrame.midY)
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
        .shadow(color: Color.accentTeal.opacity(launch.isRevving ? 0.75 : 0), radius: launch.isRevving ? 28 : 0)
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

    // MARK: - The choices

    /// A round dot in the colour's shell, with a thin dark edge so white
    /// shows on the pale background, and a teal ring when it is the one picked.
    private func colourDot(_ choice: DockChoices.ColourChoice, frame: CGRect, diameter: CGFloat) -> some View {
        Button {
            pick { onPickColour(choice.colour) }
        } label: {
            let shell = choice.colour.shell
            Circle()
                .fill(RadialGradient(colors: [shell.light, shell.dark], center: UnitPoint(x: 0.38, y: 0.32),
                                     startRadius: 0, endRadius: diameter * 0.8))
                .overlay(Circle().strokeBorder(Color(hex: 0x2A2F36).opacity(0.45), lineWidth: 1))
                .frame(width: diameter, height: diameter)
                .shadow(color: .black.opacity(0.18), radius: 3, y: 2)
                .padding(5)
                .overlay {
                    Circle()
                        .strokeBorder(Color.accentTeal, lineWidth: 3)
                        .opacity(choice.isSelected ? 1 : 0)
                }
                .frame(width: frame.width, height: frame.height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .choiceFade(launch.isRevving)
        .position(x: frame.midX, y: frame.midY)
        .accessibilityLabel(choice.spokenName)
        .accessibilityAddTraits(choice.isSelected ? .isSelected : [])
    }

    /// A small frosted card holding the place's plan as Home again's small
    /// plan draws it, with a teal ring when it is the place picked.
    private func placeTile(_ choice: DockChoices.PlaceChoice, frame: CGRect) -> some View {
        Button {
            pick { onPickPlace(choice.place) }
        } label: {
            let padding = max(4, frame.height * 0.08)
            let corner = padding * 1.6
            let plan = choice.plan
            ZStack {
                RoundedRectangle(cornerRadius: corner)
                    .fill(.ultraThinMaterial)
                    .overlay(RoundedRectangle(cornerRadius: corner).fill(.white.opacity(0.6)))
                    .overlay(RoundedRectangle(cornerRadius: corner).strokeBorder(.white.opacity(0.9), lineWidth: 1))
                    .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
                Canvas { context, canvasSize in
                    let scale = min(canvasSize.width / plan.size.x, canvasSize.height / plan.size.y)
                    context.translateBy(x: (canvasSize.width - plan.size.x * scale) / 2,
                                        y: (canvasSize.height - plan.size.y * scale) / 2)
                    context.scaleBy(x: scale, y: scale)
                    MapArt.drawHome(plan, joining: nil, progress: 0, swingsDoor: false, flash: 0, in: context)
                }
                .padding(padding)
                RoundedRectangle(cornerRadius: corner)
                    .strokeBorder(Color.accentTeal, lineWidth: 3)
                    .opacity(choice.isSelected ? 1 : 0)
            }
            .frame(width: frame.width, height: frame.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .choiceFade(launch.isRevving)
        .position(x: frame.midX, y: frame.midY)
        .accessibilityLabel(choice.spokenName)
        .accessibilityAddTraits(choice.isSelected ? .isSelected : [])
    }

    /// Picks a dot or tile with a click and a light tap, the ring sliding to it.
    private func pick(_ choose: () -> Void) {
        guard !launch.isRevving else { return }
        GameAudio.shared.playClick()
        GameHaptics.shared.play(.choicePicked)
        withAnimation(.easeOut(duration: 0.2)) { choose() }
    }

    private func showShelf() {
        guard !launch.isRevving else { return }
        GameAudio.shared.playClick()
        GameHaptics.shared.play(.choicePicked)
        onShowShelf()
    }

    private func press() {
        guard launch.press() else { return }
        revStarted = .now
        GameAudio.shared.startMotor()
        GameHaptics.shared.play(.start)
    }
}

// MARK: - Drawing

/// The self-emptying dock seen from above, with the wall on its left. Home again
/// and the pause screen show the same dock.
struct DockArt: View {
    var body: some View {
        Canvas { context, size in
            DockTopArt.draw(in: CGRect(origin: .zero, size: size), in: context)
        }
        .shadow(color: .black.opacity(0.22), radius: 8, y: 6)
    }
}

/// Draws the dock from above, filling a frame with the wall along its left: the
/// white tower with a thin grey outline and the teal light at its front, and the
/// dark charging pad with its gold contacts in front of it. The Map view draws
/// the two parts apart, with its robot between them.
enum DockTopArt {
    /// The whole dock, for a picture with no robot under the tower.
    static func draw(in frame: CGRect, in context: GraphicsContext) {
        drawPad(in: frame, in: context)
        drawTower(in: frame, in: context)
    }

    /// The charging pad and its contacts, which a robot stands on.
    static func drawPad(in frame: CGRect, in context: GraphicsContext) {
        let dock = DockFromAbove(in: frame)
        context.fill(padOutline(of: dock, in: frame), with: .color(Color(hex: CameraScene.dockGraphiteHex)))
        for contact in dock.contacts {
            context.fill(Path(roundedRect: contact, cornerRadius: contact.height * 0.25),
                         with: .color(Color(hex: CameraScene.dockContactHex)))
        }
    }

    /// The tower and its light, with the shadow it casts just in front of it,
    /// which a robot's back goes under.
    static func drawTower(in frame: CGRect, in context: GraphicsContext) {
        let dock = DockFromAbove(in: frame)
        let shadowEnd = dock.pad.minX + frame.width * 0.14
        context.fill(padOutline(of: dock, in: frame), with: .linearGradient(
            Gradient(colors: [.black.opacity(0.6), .black.opacity(0)]),
            startPoint: CGPoint(x: dock.pad.minX, y: frame.midY), endPoint: CGPoint(x: shadowEnd, y: frame.midY)
        ))

        let corner = frontCorner(in: frame)
        context.fill(Path(roundedRect: dock.tower, cornerRadii: rounded(front: corner)),
                     with: .color(Color(hex: CameraScene.dockTowerHex)))
        // The line runs inside the tower's edge, so the dock stays its size
        // and a picture cut to the dock keeps all of it.
        let lineWidth = max(1, frame.width * 0.03)
        let line = Path(roundedRect: dock.tower.insetBy(dx: lineWidth / 2, dy: lineWidth / 2),
                        cornerRadii: rounded(front: corner - lineWidth / 2))
        context.stroke(line, with: .color(Color(hex: CameraScene.fromAboveOutlineHex)), lineWidth: lineWidth)
        context.fill(Path(roundedRect: dock.light, cornerRadius: dock.light.width / 2), with: .color(.accentTeal))
    }

    private static func padOutline(of dock: DockFromAbove, in frame: CGRect) -> Path {
        Path(roundedRect: dock.pad, cornerRadii: rounded(front: frontCorner(in: frame)))
    }

    private static func frontCorner(in frame: CGRect) -> CGFloat { frame.width * 0.16 }

    /// Round corners on the side away from the wall only.
    private static func rounded(front radius: CGFloat) -> RectangleCornerRadii {
        RectangleCornerRadii(topLeading: 0, bottomLeading: 0, bottomTrailing: radius, topTrailing: radius)
    }
}

/// Draws the robot seen from above, right way up, in a 300 × 300 picture with
/// its front at the top: a graphite base, a top shell in the robot's colour,
/// a bumper across the front and a round sensor turret. Home again draws the
/// robot on its dock, and a robot it reveals, with this too.
enum RobotTopArt {
    static func draw(_ shape: BodyShape, colour: RobotColour, glowing: Bool, in context: GraphicsContext) {
        let base = outline(shape, inset: 0)
        context.fill(base, with: .linearGradient(
            Gradient(colors: [Color(hex: 0x3A3F46), Color(hex: 0x17191D)]),
            startPoint: CGPoint(x: 150, y: 0), endPoint: CGPoint(x: 150, y: 300)
        ))

        let shell = outline(shape, inset: 14)
        let tint = colour.shell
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
            with: .color(glowing ? .accentTeal : Color(hex: 0x8B929B))
        )
    }

    /// The body's outline from above, pulled in by `inset` on every side, or
    /// pushed out by a negative one.
    static func outline(_ shape: BodyShape, inset: CGFloat) -> Path {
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

    private static func circle(x: CGFloat, y: CGFloat, r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
    }
}

extension RobotColour {
    /// The lit and shaded sides of the robot's shell in this colour, shared
    /// by every picture of the robot.
    var shell: (light: Color, dark: Color) {
        (Color(hex: shellHex.light), Color(hex: shellHex.dark))
    }

    /// The same two as 0xRRGGBB, for the robot in the Camera view's 3D scene.
    var shellHex: (light: UInt32, dark: UInt32) {
        switch self {
        case .charcoal: (0x5A6068, 0x2A2F36)
        case .white: (0xFCFCFD, 0xC9CED5)
        case .teal: (0x4FD1C3, 0x12867A)
        case .sand: (0xEADBC2, 0xB9A280)
        case .red: (0xE0675D, 0x9E2F27)
        case .blue: (0x6C95E0, 0x2C4F99)
        }
    }
}

private extension View {
    /// Fades a dot, tile or the shelf button and stops its touches while the
    /// robot revs, as the start button fades.
    func choiceFade(_ isRevving: Bool) -> some View {
        opacity(isRevving ? 0.45 : 1)
            .allowsHitTesting(!isRevving)
            .animation(.easeOut(duration: 0.2), value: isRevving)
    }
}

#Preview(traits: .landscapeLeft) {
    DockView(model: RobotCatalog.round, colour: .charcoal) {}
}
