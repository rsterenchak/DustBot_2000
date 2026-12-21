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

/// The rules of Home again: the parcel starts closed and opens once, on a tap
/// or by itself after a while, and the player may only go on once it is open.
struct ParcelReveal: Equatable {
    /// How long the parcel waits for a tap before it opens by itself, so the
    /// screen is never a dead end.
    static let autoOpenDelay: Duration = .seconds(6)

    private(set) var isOpen = false

    /// Whether the onward arrow shows: only once the reward has been seen.
    var canGoOn: Bool { isOpen }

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

    private mutating func open() -> Bool {
        guard !isOpen else { return false }
        isOpen = true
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

    private static func symbol(for sticker: Sticker) -> String {
        switch sticker {
        case .star: "star.fill"
        case .heart: "heart.fill"
        case .sparkle: "sparkle"
        case .house: "house.fill"
        }
    }
}

/// Home again: the robot back on its dock, as on the Dock screen, and a closed
/// parcel on the floor beside it glowing teal.
///
/// Tapping the parcel, or leaving it alone for six seconds, opens it: the
/// flaps fold out and the reward lifts out on a teal-edged card larger than
/// the opening, with sparkles, a pop and its name spoken. Only then does the
/// onward arrow appear, and it runs `onGoOn`. The reward is already saved;
/// this screen only reveals it. No text: the parcel and the arrow each carry
/// a spoken label only.
struct HomeAgainView: View {
    let reward: Reward
    /// The model and colour the robot had during the clean.
    let model: RobotModel
    let colour: RobotColour
    let onGoOn: () -> Void

    @State private var reveal = ParcelReveal()
    @State private var isGlowBright = false
    @State private var audio = RevealAudio()

    private static let openAnimation = Animation.spring(response: 0.55, dampingFraction: 0.68)

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            let robotSize = min(height * 0.5, geometry.size.width * 0.26)
            let cardSize = min(height * 0.5, geometry.size.width * 0.28)
            let parcelWidth = cardSize * 0.8
            let buttonSize = min(120, height * 0.3)

            HStack(spacing: 0) {
                dockedRobot(size: robotSize)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                parcelAndReward(parcelWidth: parcelWidth, cardSize: cardSize)
                    .frame(width: cardSize * 1.5, height: height * 0.9)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                arrowButton(size: buttonSize)
                    .frame(width: buttonSize)
                    .padding(.trailing, geometry.size.width * 0.06)
            }
        }
        .background {
            LinearGradient(colors: [Color(hex: 0xF2F3F5), Color(hex: 0xD2D5DA)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        }
        .task {
            try? await Task.sleep(for: ParcelReveal.autoOpenDelay)
            guard !Task.isCancelled else { return }
            if reveal.timePassed(ParcelReveal.autoOpenDelay) { revealed() }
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

    // MARK: - The robot on its dock

    private func dockedRobot(size: CGFloat) -> some View {
        HStack(spacing: -size * 0.06) {
            DockArt()
                .frame(width: size * 0.3, height: size * 1.1)
            Canvas { context, canvasSize in
                context.scaleBy(x: canvasSize.width / 300, y: canvasSize.height / 300)
                RobotTopArt.draw(model.bodyShape, colour: colour, glowing: false, in: context)
            }
            .frame(width: size, height: size)
            // The front faces away from the dock, toward the open floor.
            .rotationEffect(.degrees(90))
            .shadow(color: .black.opacity(0.22), radius: 10, y: 8)
            .zIndex(1)
        }
        .accessibilityHidden(true)
    }

    // MARK: - The parcel and what comes out of it

    private func parcelAndReward(parcelWidth: CGFloat, cardSize: CGFloat) -> some View {
        let parcelHeight = parcelWidth * 0.72
        let isOpen = reveal.isOpen
        return ZStack(alignment: .bottom) {
            // The card rises from inside the box, so the box's front hides
            // its lower edge while it lifts out.
            RewardCard(picture: ParcelReveal.picture(for: reward, model: model, colour: colour))
                .frame(width: cardSize, height: cardSize)
                .scaleEffect(isOpen ? 1 : 0.3, anchor: .bottom)
                .opacity(isOpen ? 1 : 0)
                .offset(y: isOpen ? -parcelHeight * 0.55 : -parcelHeight * 0.2)
                .overlay { Sparkles(isShowing: isOpen) }
                .accessibilityHidden(true)

            // A tap target rather than a button, so the open box is not
            // drawn faded the way a disabled button is.
            ParcelArt(isOpen: isOpen, isGlowBright: isGlowBright)
                .frame(width: parcelWidth, height: parcelHeight)
                .contentShape(Rectangle())
                .onTapGesture(perform: openParcel)
                .accessibilityElement()
                .accessibilityLabel("Open the parcel")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { openParcel() }
                .accessibilityHidden(isOpen)
        }
    }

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
        .animation(.spring(response: 0.4, dampingFraction: 0.7).delay(0.5), value: reveal.canGoOn)
        .allowsHitTesting(reveal.canGoOn)
        .accessibilityHidden(!reveal.canGoOn)
        .accessibilityLabel("Build again")
    }
}

// MARK: - Sound

/// The sound of a parcel opening: the pop, felt as a firm thump too, then the
/// reward's name spoken in the voice the Build bench uses for part names.
final class RevealAudio {
    private let speech = AVSpeechSynthesizer()

    func reveal(_ name: String) {
        GameAudio.shared.playPop()
        GameHaptics.shared.play(.parcelOpen)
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
            Canvas { context, size in
                let plan = FloorPlan.standard
                guard let room = plan.rooms.first(where: { $0.kind == kind }) else { return }
                let scale = min(size.width / room.frame.width, size.height / room.frame.height)
                context.translateBy(x: (size.width - room.frame.width * scale) / 2,
                                    y: (size.height - room.frame.height * scale) / 2)
                context.scaleBy(x: scale, y: scale)
                MapArt.drawRoom(kind, of: plan, in: context)
            }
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
    HomeAgainView(reward: .room(.kitchen), model: RobotCatalog.round, colour: .charcoal) {}
}
