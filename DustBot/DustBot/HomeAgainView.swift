//
//  HomeAgainView.swift
//  DustBot
//

import AVFoundation
import SwiftUI

/// What the reveal shows for a reward, kept apart from the drawing so every
/// kind can be checked without a screen.
enum RevealPicture: Equatable {
    /// A room from above, as the Map view draws it, with its furniture.
    case room(RoomKind)
    /// The robot from above in a body shape and colour.
    case robot(BodyShape, RobotColour)
    /// A sticker's shape, large, in teal: the name of its picture symbol.
    case sticker(symbol: String)
}

/// What a reward changes on Home again once it has left the parcel, worked
/// out from the reward and the collection as it was before the reward was
/// handed out.
enum RewardChange: Equatable {
    /// A room joins the home: `room` turns from closed to open beside the
    /// rooms that were open already.
    case roomJoins(RoomKind, ownedBefore: Set<RoomKind>)
    /// The robot on the dock is repainted, in the model it cleaned in.
    case recolour(shape: BodyShape, from: RobotColour, to: RobotColour)
    /// The robot on the dock is swapped for a new model, in the colour it
    /// cleaned in.
    case newModel(from: BodyShape, to: BodyShape, colour: RobotColour)
    /// Nothing on the screen changes: a sticker keeps its reveal.
    case nothing

    /// The place whose plan Home again shows: the place of a room that joins,
    /// and the home otherwise.
    var place: Place {
        if case .roomJoins(let kind, _) = self { kind.place } else { .home }
    }

    /// What `reward` changes, given the collection `before` it was awarded.
    /// The robot is the model and colour picked before, the ones used in the
    /// clean; a model this build does not know is drawn round.
    static func of(_ reward: Reward, before: CollectionState) -> RewardChange {
        let shape = (RobotCatalog.model(id: before.selectedModel) ?? RobotCatalog.round).bodyShape
        switch reward {
        case .room(let room):
            return .roomJoins(room.kind, ownedBefore: Set(before.rooms.map(\.kind)).subtracting([room.kind]))
        case .colour(let colour):
            return .recolour(shape: shape, from: before.selectedColour, to: colour)
        case .model(let id):
            let earned = (RobotCatalog.model(id: id) ?? RobotCatalog.round).bodyShape
            return .newModel(from: shape, to: earned, colour: before.selectedColour)
        case .sticker:
            return .nothing
        }
    }

    /// The robot shown on the dock before the change plays.
    func robotBefore(shape: BodyShape, colour: RobotColour) -> (shape: BodyShape, colour: RobotColour) {
        switch self {
        case .recolour(let current, let from, _): (current, from)
        case .newModel(let from, _, let colour): (from, colour)
        case .roomJoins, .nothing: (shape, colour)
        }
    }

    /// The robot shown on the dock once the change has played.
    func robotAfter(shape: BodyShape, colour: RobotColour) -> (shape: BodyShape, colour: RobotColour) {
        switch self {
        case .recolour(let current, _, let to): (current, to)
        case .newModel(_, let to, let colour): (to, colour)
        case .roomJoins, .nothing: (shape, colour)
        }
    }
}

/// The rules of Home again: the parcel starts closed and opens once, on a tap
/// or by itself after a while. The reward then lifts out and is named, flies
/// to where it belongs, and changes what it lands on; the player may only go
/// on once it is in place. A sticker changes nothing, so it is in place as
/// soon as the parcel opens.
struct ParcelReveal: Equatable {
    /// How long the parcel waits for a tap before it opens by itself, so the
    /// screen is never a dead end.
    static let autoOpenDelay: Duration = .seconds(6)
    /// How long the lifted card holds while its name is spoken.
    static let holdDuration: Duration = .seconds(1)
    /// How long the card takes to fly to where it belongs.
    static let flightDuration: Duration = .milliseconds(600)
    /// How long the change takes once the card has landed.
    static let changeDuration: Duration = .milliseconds(500)

    /// Where the reveal has got to. Steps only ever go forward.
    enum Step: Int, Comparable {
        case closed
        /// The card has lifted out and its name is spoken.
        case lifted
        /// The card is on its way to where it belongs.
        case flying
        /// The card has landed and what it changes is changing.
        case changing
        /// The reward is in place.
        case inPlace

        static func < (lhs: Step, rhs: Step) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    let change: RewardChange
    private(set) var step = Step.closed

    init(change: RewardChange = .nothing) {
        self.change = change
    }

    var isOpen: Bool { step >= .lifted }

    /// Whether the onward arrow shows: only once the reward is in place.
    var canGoOn: Bool { step == .inPlace }

    /// Whether the reward's card shows lifted out over the open parcel. A
    /// reward that flies leaves it; a sticker stays.
    var isCardShowing: Bool {
        step == .lifted || (step == .inPlace && change == .nothing)
    }

    /// The parcel was tapped. Returns whether this tap opened it; false once
    /// it is already open, so the reveal plays only once.
    @discardableResult
    mutating func tap() -> Bool {
        open()
    }

    /// `waited` has passed since the screen appeared with no tap. Opens the
    /// parcel once the wait reaches `autoOpenDelay`. Returns whether this
    /// opened it.
    @discardableResult
    mutating func timePassed(_ waited: Duration) -> Bool {
        guard waited >= Self.autoOpenDelay else { return false }
        return open()
    }

    /// The pause in `step` has run out: moves on to the next step. Returns
    /// whether it moved; a closed parcel or a reward in place stays put.
    @discardableResult
    mutating func advance() -> Bool {
        switch step {
        case .closed, .inPlace: return false
        case .lifted: step = .flying
        case .flying: step = .changing
        case .changing: step = .inPlace
        }
        return true
    }

    /// How long the reveal stays in `step` before it advances by itself, or
    /// nil if it waits for the player there.
    static func pause(in step: Step) -> Duration? {
        switch step {
        case .closed, .inPlace: nil
        case .lifted: holdDuration
        case .flying: flightDuration
        case .changing: changeDuration
        }
    }

    private mutating func open() -> Bool {
        guard step == .closed else { return false }
        step = change == .nothing ? .inPlace : .lifted
        return true
    }

    /// What is said aloud as the reward lifts out, in the same voice that
    /// names the parts on the Build bench.
    static func spokenName(for reward: Reward) -> String {
        switch reward {
        case .room(let room):
            switch room {
            case .livingRoom: "Living room"
            case .kitchen: "Kitchen"
            case .bedroom: "Bedroom"
            case .loadingBay: "Loading bay"
            case .aisles: "Aisles"
            case .racking: "Racking"
            case .carBay: "Car bay"
            case .workshop: "Workshop"
            case .storage: "Storage"
            }
        case .colour(let colour):
            switch colour {
            case .charcoal: "Charcoal"
            case .white: "White"
            case .teal: "Teal"
            case .sand: "Sand"
            case .red: "Red"
            case .blue: "Blue"
            }
        case .model(let id):
            switch RobotCatalog.model(id: id)?.bodyShape {
            case .round: "Round robot"
            case .squareFront: "Square robot"
            case .compact: "Compact robot"
            case .sweeper: "Sweeper"
            case .slim: "Slim robot"
            case .scrubber: "Scrubber"
            case .drumVac: "Drum vacuum"
            case nil: "Robot"
            }
        case .sticker(let sticker):
            switch sticker {
            case .star: "Star"
            case .heart: "Heart"
            case .sparkle: "Sparkle"
            case .house: "House"
            }
        }
    }

    /// The picture that lifts out of the parcel. A new colour is shown on the
    /// current model and a new model in the current colour; a model this
    /// build does not know is drawn round.
    static func picture(for reward: Reward, model: RobotModel, colour: RobotColour) -> RevealPicture {
        switch reward {
        case .room(let room):
            .room(room.kind)
        case .colour(let earned):
            .robot(model.bodyShape, earned)
        case .model(let id):
            .robot((RobotCatalog.model(id: id) ?? RobotCatalog.round).bodyShape, colour)
        case .sticker(let sticker):
            .sticker(symbol: symbol(for: sticker))
        }
    }

    /// The name of the picture symbol a sticker is drawn with.
    static func symbol(for sticker: Sticker) -> String {
        switch sticker {
        case .star: "star.fill"
        case .heart: "heart.fill"
        case .sparkle: "sparkle"
        case .house: "house.fill"
        }
    }
}

/// Where everything on Home again sits on a screen of `size`, where the reward
/// lands, and the path it flies along. Kept apart from the drawing so it can
/// be checked without a screen.
///
/// The robot on its dock is on the left, the parcel in the middle and the
/// onward arrow on the right. When a room is earned, a small plan of the place
/// it belongs to sits in the upper right, above the arrow and clear of the
/// lifted card.
struct HomeAgainLayout {
    let size: CGSize
    /// The plan drawn in the upper right.
    let plan: FloorPlan

    init(size: CGSize, plan: FloorPlan = .standard) {
        self.size = size
        self.plan = plan
    }

    var robotSide: CGFloat { min(size.height * 0.5, size.width * 0.26) }
    var cardSide: CGFloat { min(size.height * 0.5, size.width * 0.28) }
    var parcelSize: CGSize { CGSize(width: cardSide * 0.8, height: cardSide * 0.8 * 0.72) }
    var buttonSide: CGFloat { min(120, size.height * 0.3) }

    /// The onward arrow, against the right edge at middle height.
    var arrowFrame: CGRect {
        CGRect(x: size.width * 0.94 - buttonSide, y: (size.height - buttonSide) / 2,
               width: buttonSide, height: buttonSide)
    }

    /// The width left of the arrow; the robot has its left half and the
    /// parcel its right half.
    private var floorWidth: CGFloat { arrowFrame.minX }

    /// The dock and the robot sit side by side, overlapping a little, centred
    /// in the left half.
    var dockFrame: CGRect {
        let groupWidth = robotSide * 1.24
        let left = floorWidth / 4 - groupWidth / 2
        return CGRect(x: left, y: size.height / 2 - robotSide * 0.55, width: robotSide * 0.3, height: robotSide * 1.1)
    }

    var robotCentre: CGPoint {
        CGPoint(x: floorWidth / 4 + robotSide * 0.12, y: size.height / 2)
    }

    /// The parcel, standing near the bottom of the right half.
    var parcelFrame: CGRect {
        let parcel = parcelSize
        return CGRect(x: floorWidth * 0.75 - parcel.width / 2, y: size.height * 0.95 - parcel.height,
                      width: parcel.width, height: parcel.height)
    }

    /// The card lifted out of the open parcel, its lower edge still inside.
    var cardFrame: CGRect {
        let bottom = parcelFrame.maxY - parcelFrame.height * 0.55
        return CGRect(x: parcelFrame.midX - cardSide / 2, y: bottom - cardSide, width: cardSide, height: cardSide)
    }

    /// The frosted card holding the small plan of the home: upper right,
    /// ending above the arrow and left clear of the lifted card.
    var planCardFrame: CGRect {
        let aspect = plan.size.x / plan.size.y
        let top = max(12, size.height * 0.04)
        let right = arrowFrame.maxX
        let gap = size.height * 0.03
        let maxHeight = arrowFrame.minY - gap - top
        let maxWidth = right - (cardFrame.maxX + size.width * 0.03)
        var innerHeight = maxHeight - 2 * planPadding
        var innerWidth = innerHeight * aspect
        if innerWidth + 2 * planPadding > maxWidth {
            innerWidth = maxWidth - 2 * planPadding
            innerHeight = innerWidth / aspect
        }
        let width = innerWidth + 2 * planPadding
        return CGRect(x: right - width, y: top, width: width, height: innerHeight + 2 * planPadding)
    }

    var planPadding: CGFloat { max(6, size.height * 0.02) }

    /// Where the home itself is drawn inside the plan card.
    var planFrame: CGRect { planCardFrame.insetBy(dx: planPadding, dy: planPadding) }

    /// How many screen points one home point takes in the plan.
    var planScale: CGFloat { planFrame.width / plan.size.x }

    /// Where `kind` lies on the screen in the small plan.
    func roomFrame(_ kind: RoomKind) -> CGRect {
        guard let room = plan.rooms.first(where: { $0.kind == kind }) else { return .zero }
        return CGRect(x: planFrame.minX + room.frame.x * planScale, y: planFrame.minY + room.frame.y * planScale,
                      width: room.frame.width * planScale, height: room.frame.height * planScale)
    }

    /// Where the card comes down for `change` and how large it is by then,
    /// or nil for a reward that stays where it lifted out.
    func landing(for change: RewardChange) -> CGRect? {
        let centre: CGPoint
        let side: CGFloat
        switch change {
        case .roomJoins(let kind, _):
            let room = roomFrame(kind)
            centre = CGPoint(x: room.midX, y: room.midY)
            side = min(room.width, room.height) * 0.8
        case .recolour:
            centre = robotCentre
            side = robotSide * 0.5
        case .newModel:
            centre = CGPoint(x: dockFrame.midX, y: dockFrame.midY)
            side = robotSide * 0.4
        case .nothing:
            return nil
        }
        return CGRect(x: centre.x - side / 2, y: centre.y - side / 2, width: side, height: side)
    }

    /// `progress` from 0 to 1, slow at both ends.
    static func eased(_ progress: Double) -> Double {
        let t = min(max(progress, 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// Where the flying card is `progress` of the way, from 0 to 1, from
    /// `start` to `end`: along a gentle arc that rises above the straight
    /// line, easing off at both ends.
    static func flightPoint(from start: CGPoint, to end: CGPoint, progress: Double) -> CGPoint {
        let t = CGFloat(eased(progress))
        let distance = hypot(end.x - start.x, end.y - start.y)
        let control = CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2 - distance * 0.3)
        let u = 1 - t
        return CGPoint(x: u * u * start.x + 2 * u * t * control.x + t * t * end.x,
                       y: u * u * start.y + 2 * u * t * control.y + t * t * end.y)
    }

    /// The new robot's size as it settles onto the dock, `progress` of the
    /// way through the change: from a little small, past full size, back to
    /// full size, a small bounce.
    static func settleScale(_ progress: Double) -> CGFloat {
        let t = min(max(progress, 0), 1)
        if t < 0.6 { return 0.85 + 0.21 * CGFloat(eased(t / 0.6)) }
        return 1.06 - 0.06 * CGFloat(eased((t - 0.6) / 0.4))
    }

    /// How strongly the joined room's edge glows teal `elapsed` seconds after
    /// the card landed, from 0 to 1: a quick flash that has faded by
    /// `flashDuration`.
    static func flash(at elapsed: TimeInterval) -> Double {
        guard elapsed >= 0, elapsed < flashDuration else { return 0 }
        if elapsed < 0.15 { return elapsed / 0.15 }
        return 1 - (elapsed - 0.15) / (flashDuration - 0.15)
    }

    static let flashDuration: TimeInterval = 1.2
}

/// Home again: the robot back on its dock, as on the Dock screen, and a closed
/// parcel on the floor beside it glowing teal.
///
/// Tapping the parcel, or leaving it alone for six seconds, opens it: the
/// flaps fold out and the reward lifts out on a teal-edged card larger than
/// the opening, with sparkles, a pop and its name spoken. A room also brings
/// a small plan of the home in a frosted card. After a second the card flies
/// to where it belongs and lands with a click and a firm vibration: a room
/// joins the plan and its door opens, a colour sweeps across the robot's
/// shell, a model takes the old robot's place. A sticker stays where it lifted
/// out. With Reduce Motion on the card fades instead of flying and the change
/// cross-fades in. Only once the reward is in place does the onward arrow
/// appear, and it runs `onGoOn`. The reward is already saved; this screen only
/// reveals it. No text: the parcel and the arrow each carry a spoken label
/// only.
struct HomeAgainView: View {
    let reward: Reward
    /// What the reward changes, from the collection before it was awarded.
    let change: RewardChange
    /// The model and colour the robot had during the clean.
    let model: RobotModel
    let colour: RobotColour
    let onGoOn: () -> Void

    @State private var reveal: ParcelReveal
    @State private var isGlowBright = false
    @State private var audio = RevealAudio()
    /// When the card set off from the parcel, and when it landed.
    @State private var flightStart: Date?
    @State private var landedAt: Date?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let openAnimation = Animation.spring(response: 0.55, dampingFraction: 0.68)

    init(reward: Reward, change: RewardChange, model: RobotModel, colour: RobotColour,
         onGoOn: @escaping () -> Void) {
        self.reward = reward
        self.change = change
        self.model = model
        self.colour = colour
        self.onGoOn = onGoOn
        _reveal = State(initialValue: ParcelReveal(change: change))
    }

    var body: some View {
        GeometryReader { geometry in
            let layout = HomeAgainLayout(size: geometry.size, plan: change.place.plan)
            // Runs from the opening on, so the flight, the change and the
            // flash that follows it are drawn every frame.
            TimelineView(.animation(paused: !reveal.isOpen || change == .nothing)) { timeline in
                let now = timeline.date
                ZStack {
                    DockArt()
                        .frame(width: layout.dockFrame.width, height: layout.dockFrame.height)
                        .position(x: layout.dockFrame.midX, y: layout.dockFrame.midY)
                        .accessibilityHidden(true)
                    dockedRobot(side: layout.robotSide, progress: changeProgress(at: now))
                        .position(layout.robotCentre)
                    if case .roomJoins(let kind, let owned) = change {
                        homePlan(kind, owned: owned, layout: layout, now: now)
                    }
                    liftedCard(layout: layout)
                    parcel(layout: layout)
                    if reveal.step == .flying {
                        flyingCard(layout: layout, now: now)
                    }
                    arrowButton(size: layout.buttonSide)
                        .position(x: layout.arrowFrame.midX, y: layout.arrowFrame.midY)
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
            }
        }
        .background {
            LinearGradient(colors: [Color(hex: 0xF2F3F5), Color(hex: 0xD2D5DA)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        }
        .task {
            try? await Task.sleep(for: ParcelReveal.autoOpenDelay)
            guard !Task.isCancelled else { return }
            withAnimation(Self.openAnimation) {
                if reveal.timePassed(ParcelReveal.autoOpenDelay) { revealed() }
            }
        }
        .task(id: reveal.step) {
            // Each step after the opening moves on by itself once its pause
            // is over, so the opened parcel always reaches the onward arrow.
            guard let pause = ParcelReveal.pause(in: reveal.step) else { return }
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled else { return }
            advance()
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                isGlowBright = true
            }
        }
    }

    private func openParcel() {
        withAnimation(Self.openAnimation) {
            if reveal.tap() { revealed() }
        }
    }

    /// The parcel has just opened: the pop, then the reward's name.
    private func revealed() {
        audio.reveal(ParcelReveal.spokenName(for: reward))
    }

    private func advance() {
        guard reveal.advance() else { return }
        switch reveal.step {
        case .flying:
            flightStart = .now
        case .changing:
            landedAt = .now
            GameAudio.shared.playClick()
            GameHaptics.shared.play(.rewardLands)
        default:
            break
        }
    }

    /// How far the change has got at `now`, from 0 before the card lands to
    /// 1 once the reward is in place.
    private func changeProgress(at now: Date) -> Double {
        switch reveal.step {
        case .closed, .lifted, .flying: 0
        case .changing: min(1, max(0, now.timeIntervalSince(landedAt ?? now) / Self.seconds(ParcelReveal.changeDuration)))
        case .inPlace: 1
        }
    }

    private static func seconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
    }

    // MARK: - The robot on its dock

    /// The robot on its dock, the model and colour it cleaned in until the
    /// change plays, then what it was changed to.
    @ViewBuilder
    private func dockedRobot(side: CGFloat, progress: Double) -> some View {
        let before = change.robotBefore(shape: model.bodyShape, colour: colour)
        let after = change.robotAfter(shape: model.bodyShape, colour: colour)
        Group {
            switch change {
            case .recolour:
                ZStack {
                    robot(before.shape, before.colour, side: side)
                    if reduceMotion {
                        robot(after.shape, after.colour, side: side).opacity(progress)
                    } else {
                        // The new colour sweeps across from left to right.
                        robot(after.shape, after.colour, side: side)
                            .mask(alignment: .leading) {
                                Rectangle().frame(width: side * progress)
                            }
                    }
                }
            case .newModel:
                ZStack {
                    if reduceMotion {
                        robot(before.shape, before.colour, side: side).opacity(1 - progress)
                        robot(after.shape, after.colour, side: side).opacity(progress)
                    } else {
                        // The old robot lifts away and fades as the new one
                        // settles in with a small bounce.
                        robot(before.shape, before.colour, side: side)
                            .scaleEffect(1 + 0.1 * progress)
                            .offset(y: -side * 0.35 * HomeAgainLayout.eased(progress))
                            .opacity(1 - progress)
                        robot(after.shape, after.colour, side: side)
                            .scaleEffect(HomeAgainLayout.settleScale(progress))
                            .opacity(min(1, progress * 2))
                    }
                }
            case .roomJoins, .nothing:
                robot(before.shape, before.colour, side: side)
            }
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }

    private func robot(_ shape: BodyShape, _ colour: RobotColour, side: CGFloat) -> some View {
        Canvas { context, canvasSize in
            context.scaleBy(x: canvasSize.width / 300, y: canvasSize.height / 300)
            RobotTopArt.draw(shape, colour: colour, glowing: false, in: context)
        }
        .frame(width: side, height: side)
        // The front faces away from the dock, toward the open floor.
        .rotationEffect(.degrees(90))
        .shadow(color: .black.opacity(0.22), radius: 10, y: 8)
        .offset(x: -RobotTopArt.dockShift(shape, side: side))
    }

    // MARK: - The parcel and what comes out of it

    /// The card resting lifted out of the parcel. It rises from inside the
    /// box, so the parcel, drawn after it, hides its lower edge.
    private func liftedCard(layout: HomeAgainLayout) -> some View {
        let isOpen = reveal.isOpen
        let isShowing = reveal.isCardShowing
        return RewardCard(picture: ParcelReveal.picture(for: reward, model: model, colour: colour))
            .frame(width: layout.cardSide, height: layout.cardSide)
            .overlay { Sparkles(isShowing: isShowing) }
            .scaleEffect(isOpen ? 1 : 0.3, anchor: .bottom)
            .offset(y: isOpen ? 0 : layout.parcelFrame.height * 0.35)
            .opacity(isShowing ? 1 : 0)
            .position(x: layout.cardFrame.midX, y: layout.cardFrame.midY)
            .accessibilityHidden(true)
    }

    /// The card on its way from the parcel to where it lands, shrinking as
    /// it goes; with Reduce Motion it fades where it is instead.
    @ViewBuilder
    private func flyingCard(layout: HomeAgainLayout, now: Date) -> some View {
        let elapsed = now.timeIntervalSince(flightStart ?? now)
        let progress = min(1, max(0, elapsed / Self.seconds(ParcelReveal.flightDuration)))
        let start = CGPoint(x: layout.cardFrame.midX, y: layout.cardFrame.midY)
        let picture = ParcelReveal.picture(for: reward, model: model, colour: colour)
        if reduceMotion {
            RewardCard(picture: picture)
                .frame(width: layout.cardSide, height: layout.cardSide)
                .opacity(1 - progress)
                .position(start)
                .accessibilityHidden(true)
        } else if let landing = layout.landing(for: change) {
            let eased = CGFloat(HomeAgainLayout.eased(progress))
            let side = layout.cardSide + (landing.width - layout.cardSide) * eased
            RewardCard(picture: picture)
                .frame(width: side, height: side)
                .position(HomeAgainLayout.flightPoint(
                    from: start, to: CGPoint(x: landing.midX, y: landing.midY), progress: progress
                ))
                .accessibilityHidden(true)
        }
    }

    private func parcel(layout: HomeAgainLayout) -> some View {
        // A tap target rather than a button, so the open box is not drawn
        // faded the way a disabled button is.
        ParcelArt(isOpen: reveal.isOpen, isGlowBright: isGlowBright)
            .frame(width: layout.parcelFrame.width, height: layout.parcelFrame.height)
            .contentShape(Rectangle())
            .onTapGesture(perform: openParcel)
            .accessibilityElement()
            .accessibilityLabel("Open the parcel")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { openParcel() }
            .accessibilityHidden(reveal.isOpen)
            .position(x: layout.parcelFrame.midX, y: layout.parcelFrame.midY)
    }

    // MARK: - The small plan of the home

    /// The frosted card in the upper right with the place `kind` belongs to
    /// drawn as the Map view draws it: the rooms owned before in full, the
    /// rest closed. It shows as the card lifts out, and `kind` joins it once
    /// the card lands.
    private func homePlan(_ kind: RoomKind, owned: Set<RoomKind>, layout: HomeAgainLayout, now: Date) -> some View {
        let card = layout.planCardFrame
        let plan = layout.plan.opening(only: owned)
        let progress = changeProgress(at: now)
        let flash = landedAt.map { HomeAgainLayout.flash(at: now.timeIntervalSince($0)) } ?? 0
        let swings = !reduceMotion
        let room = layout.roomFrame(kind)
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: layout.planPadding * 1.6)
                .fill(.ultraThinMaterial)
                .overlay(RoundedRectangle(cornerRadius: layout.planPadding * 1.6).fill(.white.opacity(0.6)))
                .overlay(RoundedRectangle(cornerRadius: layout.planPadding * 1.6)
                    .strokeBorder(.white.opacity(0.9), lineWidth: 1))
                .shadow(color: .black.opacity(0.2), radius: 12, y: 4)
            Canvas { context, _ in
                context.scaleBy(x: layout.planScale, y: layout.planScale)
                MapArt.drawHome(plan, joining: kind, progress: progress, swingsDoor: swings, flash: flash, in: context)
            }
            .frame(width: layout.planFrame.width, height: layout.planFrame.height)
            .offset(x: layout.planPadding, y: layout.planPadding)
            // A few sparkles at the corners of the room as it joins.
            ForEach(Self.roomSparkleSpots.indices, id: \.self) { index in
                let spot = Self.roomSparkleSpots[index]
                let side = min(room.width, room.height) * 0.3
                SparkleGlyph(isTeal: index.isMultiple(of: 2))
                    .frame(width: side, height: side)
                    .scaleEffect(swings ? SparkleGlyph.twinkle(at: now.timeIntervalSinceReferenceDate, index: index) : 1)
                    .opacity(flash)
                    .position(x: room.minX + room.width * spot.x - card.minX,
                              y: room.minY + room.height * spot.y - card.minY)
            }
        }
        .frame(width: card.width, height: card.height)
        .opacity(reveal.isOpen ? 1 : 0)
        .position(x: card.midX, y: card.midY)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Where the sparkles sit around a joining room, as shares of its width
    /// and height from its top-left corner.
    private static let roomSparkleSpots: [(x: CGFloat, y: CGFloat)] = [
        (0.08, 0.12), (0.9, 0.18), (0.82, 0.88), (0.15, 0.85),
    ]

    // MARK: - The onward arrow

    private func arrowButton(size: CGFloat) -> some View {
        Button(action: onGoOn) {
            Image(systemName: "arrow.forward")
                .font(.system(size: size * 0.4, weight: .bold))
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
        .opacity(reveal.canGoOn ? 1 : 0)
        .scaleEffect(reveal.canGoOn ? 1 : 0.6)
        // A sticker's arrow waits a moment after the opening, as the card
        // lifts; once a reward has flown it is already in place.
        .animation(.spring(response: 0.4, dampingFraction: 0.7).delay(change == .nothing ? 0.5 : 0),
                   value: reveal.canGoOn)
        .allowsHitTesting(reveal.canGoOn)
        .accessibilityHidden(!reveal.canGoOn)
        .accessibilityLabel("Build again")
    }
}

// MARK: - Sound

/// The sound of a parcel opening: the pop, felt as a firm thump too, then the
/// reward's name spoken in the voice the Build bench uses for part names. The
/// Shelf speaks the names of what is on it the same way.
final class RevealAudio {
    private let speech = AVSpeechSynthesizer()

    func reveal(_ name: String) {
        GameAudio.shared.playPop()
        GameHaptics.shared.play(.parcelOpen)
        say(name)
    }

    /// Speaks `name`, cutting short any name still being spoken.
    func say(_ name: String) {
        let utterance = AVSpeechUtterance(string: name)
        utterance.preUtteranceDelay = 0.25
        speech.stopSpeaking(at: .immediate)
        speech.speak(utterance)
    }
}

// MARK: - Drawing

/// The parcel's colours as 0xRRGGBB, shared by Home again's parcel and the one
/// that waits beside the dock in the Camera view, the Map view and the mini
/// map, so the parcel he drives to is the parcel he opens.
enum ParcelColours {
    /// The box, lighter at the top and darker at the bottom.
    static let cardboardTop: UInt32 = 0xD6AE78
    static let cardboardBottom: UInt32 = 0xB48650
    /// The lid flaps, a little paler than the box.
    static let flapTop: UInt32 = 0xE2BE8C
    static let flapBottom: UInt32 = 0xC4975F
    /// The strip of tape over the seam.
    static let tape: UInt32 = 0xE9D3AE
    /// The darker cardboard along the edges.
    static let edge: UInt32 = 0x8F6638
}

/// A cardboard parcel seen from the front: the box, a strip of tape down its
/// middle and two lid flaps on top. Closed, it glows teal to invite a tap;
/// open, the flaps have folded out to either side.
private struct ParcelArt: View {
    let isOpen: Bool
    let isGlowBright: Bool

    private static let cardboard = Gradient(colors: [Color(hex: ParcelColours.cardboardTop),
                                                     Color(hex: ParcelColours.cardboardBottom)])
    private static let flapCardboard = Gradient(colors: [Color(hex: ParcelColours.flapTop),
                                                         Color(hex: ParcelColours.flapBottom)])
    private static let tape = Color(hex: ParcelColours.tape)

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            let flapHeight = height * 0.22
            let bodyHeight = height - flapHeight

            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    flap
                        .rotationEffect(.degrees(isOpen ? -150 : 0), anchor: .bottomLeading)
                    flap
                        .rotationEffect(.degrees(isOpen ? 150 : 0), anchor: .bottomTrailing)
                }
                .overlay {
                    // The tape holding the flaps shut, over the seam.
                    if !isOpen {
                        Rectangle().fill(Self.tape).frame(width: width * 0.14)
                    }
                }
                .frame(width: width, height: flapHeight)
                .zIndex(isOpen ? 0 : 1)

                ZStack {
                    RoundedRectangle(cornerRadius: width * 0.05)
                        .fill(LinearGradient(gradient: Self.cardboard, startPoint: .top, endPoint: .bottom))
                    if !isOpen {
                        Rectangle()
                            .fill(Self.tape)
                            .frame(width: width * 0.14)
                            .frame(maxHeight: .infinity, alignment: .top)
                            .padding(.bottom, bodyHeight * 0.45)
                    }
                    RoundedRectangle(cornerRadius: width * 0.05)
                        .strokeBorder(Color(hex: ParcelColours.edge).opacity(0.5), lineWidth: 2)
                }
                .frame(width: width, height: bodyHeight)
            }
            // One shadow for the whole box, not one per layer.
            .compositingGroup()
            .shadow(color: .black.opacity(0.22), radius: 10, y: 8)
            .shadow(color: Color.accentTeal.opacity(isOpen ? 0 : (isGlowBright ? 0.9 : 0.45)),
                    radius: isOpen ? 0 : (isGlowBright ? 26 : 14))
            .overlay {
                if !isOpen {
                    RoundedRectangle(cornerRadius: width * 0.06)
                        .strokeBorder(Color.accentTeal.opacity(isGlowBright ? 1 : 0.6), lineWidth: 4)
                        .padding(-6)
                        .allowsHitTesting(false)
                }
            }
        }
    }

    private var flap: some View {
        Rectangle()
            .fill(LinearGradient(gradient: Self.flapCardboard, startPoint: .top, endPoint: .bottom))
            .overlay(Rectangle().strokeBorder(Color(hex: ParcelColours.edge).opacity(0.5), lineWidth: 2))
    }
}

/// The reward on a white card with a teal edge and a soft teal glow.
private struct RewardCard: View {
    let picture: RevealPicture

    var body: some View {
        GeometryReader { geometry in
            let side = geometry.size.width
            ZStack {
                RoundedRectangle(cornerRadius: side * 0.14)
                    .fill(.white)
                content(side: side * 0.78)
                RoundedRectangle(cornerRadius: side * 0.14)
                    .strokeBorder(Color.accentTeal, lineWidth: max(4, side * 0.03))
            }
            .compositingGroup()
            .shadow(color: Color.accentTeal.opacity(0.6), radius: 18)
        }
    }

    @ViewBuilder
    private func content(side: CGFloat) -> some View {
        switch picture {
        case .room(let kind):
            RoomPicture(kind: kind)
                .frame(width: side, height: side)
        case .robot(let shape, let colour):
            Canvas { context, size in
                context.scaleBy(x: size.width / 300, y: size.height / 300)
                RobotTopArt.draw(shape, colour: colour, glowing: true, in: context)
            }
            .frame(width: side, height: side)
            .shadow(color: .black.opacity(0.2), radius: 6, y: 4)
        case .sticker(let symbol):
            Image(systemName: symbol)
                .resizable()
                .scaledToFit()
                .foregroundStyle(Color.accentTeal)
                .frame(width: side * 0.8, height: side * 0.8)
        }
    }
}

/// One room from above, as the Map view draws it, as large as fits and centred
/// in whatever space it is given. Shown on Home again's card and on the Shelf.
struct RoomPicture: View {
    let kind: RoomKind

    var body: some View {
        Canvas { context, size in
            let plan = kind.place.plan
            guard let room = plan.rooms.first(where: { $0.kind == kind }) else { return }
            let scale = min(size.width / room.frame.width, size.height / room.frame.height)
            context.translateBy(x: (size.width - room.frame.width * scale) / 2,
                                y: (size.height - room.frame.height * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            MapArt.drawRoom(kind, of: plan, in: context)
        }
    }
}

/// One four-pointed sparkle, teal or white, with a soft teal halo. Home
/// again bursts them around a reward and the entrance scatters them along the
/// cleaned trail.
struct SparkleGlyph: View {
    let isTeal: Bool

    var body: some View {
        Image(systemName: "sparkle")
            .resizable()
            .scaledToFit()
            .foregroundStyle(isTeal ? Color.accentTeal : .white)
            .shadow(color: Color.accentTeal.opacity(0.7), radius: 4)
    }

    /// How large the sparkle numbered `index` is drawn at `time` seconds, as
    /// a scale between 0.5 and 1. Neighbouring sparkles are out of step, so
    /// a group twinkles rather than pulsing together.
    static func twinkle(at time: TimeInterval, index: Int) -> CGFloat {
        0.75 + 0.25 * sin(time * 5 + Double(index) * 1.7)
    }
}

/// A few teal and white sparkles that burst out around the card as it lifts
/// out, then twinkle.
private struct Sparkles: View {
    let isShowing: Bool

    /// Where each sparkle sits, as a fraction of the card's size from its
    /// centre, how large it is, and whether it is teal.
    private static let spots: [(x: CGFloat, y: CGFloat, size: CGFloat, teal: Bool)] = [
        (-0.62, -0.42, 0.16, true),
        (0.6, -0.5, 0.12, false),
        (0.66, 0.1, 0.14, true),
        (-0.66, 0.18, 0.1, false),
        (-0.2, -0.66, 0.1, true),
        (0.28, -0.7, 0.08, true),
    ]

    var body: some View {
        GeometryReader { geometry in
            let side = geometry.size.width
            TimelineView(.animation(paused: !isShowing)) { timeline in
                let time = timeline.date.timeIntervalSinceReferenceDate
                ZStack {
                    ForEach(Self.spots.indices, id: \.self) { index in
                        let spot = Self.spots[index]
                        SparkleGlyph(isTeal: spot.teal)
                            .frame(width: side * spot.size, height: side * spot.size)
                            .scaleEffect(isShowing ? SparkleGlyph.twinkle(at: time, index: index) : 0.1)
                            .offset(x: isShowing ? side * spot.x : 0, y: isShowing ? side * spot.y : 0)
                            .opacity(isShowing ? 1 : 0)
                    }
                }
                .frame(width: side, height: geometry.size.height)
            }
        }
        .animation(.spring(response: 0.6, dampingFraction: 0.6).delay(0.15), value: isShowing)
        .allowsHitTesting(false)
    }
}

/// The rules of the white sparkles that sweep across the Camera or Map view
/// when the last mess is caught: where each one is, and how strongly it shows,
/// a given time after the catch. Kept apart from the drawing so they can be
/// checked without a screen.
///
/// The sparkles come in as a wave from left to right, drift a little up and
/// to the right as they twinkle, and are all gone by `duration`. With Reduce
/// Motion on they appear together, stay where they are and fade.
enum SparkleSweep {
    /// How long the sparkles last, in seconds.
    static let duration: TimeInterval = 1.5
    /// How long one sparkle takes to fade in, and the whole sweep to fade out.
    static let fadeIn: TimeInterval = 0.15
    static let fadeOut: TimeInterval = 0.5
    /// How long the wave takes to cross from the left edge to the right.
    static let crossing: TimeInterval = 0.45
    /// How far a sparkle drifts over the sweep, as a share of the view.
    static let drift = CGSize(width: 0.06, height: -0.05)

    /// Where each sparkle starts, as a share of the view's width and height
    /// from its top-left corner, and how large it is as a share of the
    /// view's height. Kept clear of the edges so a drifting sparkle stays on
    /// the screen.
    static let spots: [(x: CGFloat, y: CGFloat, size: CGFloat)] = [
        (0.08, 0.3, 0.07), (0.14, 0.72, 0.05), (0.22, 0.18, 0.05), (0.27, 0.52, 0.08),
        (0.35, 0.82, 0.06), (0.4, 0.3, 0.05), (0.47, 0.62, 0.07), (0.53, 0.16, 0.06),
        (0.6, 0.44, 0.05), (0.66, 0.78, 0.07), (0.72, 0.26, 0.08), (0.78, 0.58, 0.05),
        (0.85, 0.14, 0.05), (0.9, 0.42, 0.07), (0.88, 0.76, 0.06),
    ]

    /// Whether anything still shows `elapsed` seconds after the catch.
    static func isShowing(at elapsed: TimeInterval) -> Bool {
        elapsed >= 0 && elapsed < duration
    }

    /// How strongly sparkle `index` shows `elapsed` seconds after the catch,
    /// from 0 (gone) to 1.
    static func opacity(of index: Int, at elapsed: TimeInterval, reduceMotion: Bool) -> Double {
        guard isShowing(at: elapsed), spots.indices.contains(index) else { return 0 }
        let delay = reduceMotion ? 0 : Double(spots[index].x) * crossing
        let local = elapsed - delay
        guard local > 0 else { return 0 }
        return min(1, local / fadeIn) * min(1, (duration - elapsed) / fadeOut)
    }

    /// Where sparkle `index` is `elapsed` seconds after the catch, as a share
    /// of the view's width and height. Still with Reduce Motion on.
    static func position(of index: Int, at elapsed: TimeInterval, reduceMotion: Bool) -> CGPoint {
        guard spots.indices.contains(index) else { return .zero }
        let spot = spots[index]
        guard !reduceMotion else { return CGPoint(x: spot.x, y: spot.y) }
        let progress = CGFloat(min(max(elapsed / duration, 0), 1))
        return CGPoint(x: spot.x + drift.width * progress, y: spot.y + drift.height * progress)
    }
}

/// The white sparkles that sweep across the whole Camera or Map view when the
/// last mess is caught, drawn with Home again's sparkle. `elapsed` is the time
/// since the catch, or nil while mess remains. They take no touches.
struct CelebrationSparkles: View {
    let elapsed: TimeInterval?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            if let elapsed, SparkleSweep.isShowing(at: elapsed) {
                let size = geometry.size
                ZStack(alignment: .topLeading) {
                    ForEach(SparkleSweep.spots.indices, id: \.self) { index in
                        let side = size.height * SparkleSweep.spots[index].size
                        let spot = SparkleSweep.position(of: index, at: elapsed, reduceMotion: reduceMotion)
                        SparkleGlyph(isTeal: false)
                            .frame(width: side, height: side)
                            .scaleEffect(reduceMotion ? 1 : SparkleGlyph.twinkle(at: elapsed, index: index))
                            .opacity(SparkleSweep.opacity(of: index, at: elapsed, reduceMotion: reduceMotion))
                            .position(x: size.width * spot.x, y: size.height * spot.y)
                    }
                }
                .frame(width: size.width, height: size.height)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

#Preview(traits: .landscapeLeft) {
    HomeAgainView(reward: .room(.kitchen), change: .roomJoins(.kitchen, ownedBefore: [.livingRoom]),
                  model: RobotCatalog.round, colour: .charcoal) {}
}
