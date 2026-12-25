//
//  ShelfView.swift
//  DustBot
//

import SwiftUI

/// What stands on the Shelf, worked out from the collection: a spot for every
/// robot model, colour and room there is, owned or not, and the newest of the
/// stickers.
struct ShelfContents: Equatable {
    /// One robot, colour or room and how it is shown.
    struct Spot: Equatable {
        let item: Reward
        /// Drawn in full when owned, and as an empty dashed outline when not.
        let isOwned: Bool
        /// Whether it carries the teal ring. Never true of an outline.
        let isPicked: Bool

        /// What a touch here picks: the item itself, or nil on an outline,
        /// which a touch leaves alone.
        var pick: Reward? { isOwned ? item : nil }

        /// The item's name, or that the spot is empty and nothing more, so
        /// an outline never gives away what belongs in it.
        var spokenName: String { isOwned ? ParcelReveal.spokenName(for: item) : "Empty spot" }
    }

    struct StickerSpot: Equatable, Identifiable {
        /// Its place in the order the stickers were earned, since the same
        /// sticker can be there more than once.
        let id: Int
        let sticker: Sticker

        var spokenName: String { ParcelReveal.spokenName(for: .sticker(sticker)) }
    }

    /// Every model in the catalog's order.
    let robots: [Spot]
    /// Every colour in `RobotColour.allCases` order.
    let colours: [Spot]
    /// Every room in `Room.allCases` order. The owned rooms of the picked
    /// place are all picked together, since a clean takes in the whole place.
    let rooms: [Spot]
    /// The newest stickers that fit, oldest first.
    let stickers: [StickerSpot]

    /// `stickerRoom` is how many stickers the shelf has space for.
    init(_ state: CollectionState, stickerRoom: Int) {
        robots = RobotCatalog.models.map { model in
            let isOwned = state.models.contains(model.id)
            return Spot(item: .model(model.id), isOwned: isOwned,
                        isPicked: isOwned && model.id == state.selectedModel)
        }
        colours = RobotColour.allCases.map { colour in
            let isOwned = state.colours.contains(colour)
            return Spot(item: .colour(colour), isOwned: isOwned,
                        isPicked: isOwned && colour == state.selectedColour)
        }
        rooms = Room.allCases.map { room in
            let isOwned = state.rooms.contains(room)
            return Spot(item: .room(room), isOwned: isOwned,
                        isPicked: isOwned && room.kind.place == state.selectedPlace)
        }
        stickers = state.stickers.enumerated()
            .map { StickerSpot(id: $0.offset, sticker: $0.element) }
            .suffix(max(0, stickerRoom))
    }
}

/// Where everything on the Shelf sits for a screen size: three boards the
/// width of the screen, one above another, with the back button in the top
/// left corner and the robots beside it, the colours on the middle board, and
/// the rooms and then the stickers on the bottom one.
///
/// Everything but the button and the upper rows of stickers stands on its
/// board. Every touch area is at least `minimumTouch` points each way.
struct ShelfLayout: Equatable {
    static let minimumTouch: CGFloat = 44
    /// The space between neighbouring stickers.
    static let stickerSpacing: CGFloat = 4

    let size: CGSize
    let backFrame: CGRect
    /// The three boards, top to bottom.
    let boardFrames: [CGRect]
    /// One for each model, left to right, as are the rest.
    let robotFrames: [CGRect]
    let colourFrames: [CGRect]
    let roomFrames: [CGRect]
    /// As many stickers as fit beside the rooms, filled along the board first
    /// and then in rows above it.
    let stickerFrames: [CGRect]

    init(size: CGSize) {
        self.size = size
        let width = size.width, height = size.height
        let margin = max(12, height * 0.04)
        let gap = max(8, height * 0.025)
        let thickness = max(8, height * 0.025)

        let stickerSide = max(Self.minimumTouch, height * 0.115)
        let step = stickerSide + Self.stickerSpacing

        // The bottom board has room above it for two rows of stickers, which
        // takes a little from the two above it on the smallest screens. On
        // all others the three have the same.
        let shelves = height - 2 * margin
        let bottomBay = max(shelves / 3, step + stickerSide + thickness + gap)
        let upperBay = (shelves - bottomBay) / 2
        // The tallest a thing on a board can be and stay clear of the board
        // above it.
        let tallest = upperBay - thickness - gap
        let tallestAtBottom = bottomBay - thickness - gap
        let boards = [upperBay, 2 * upperBay, shelves].map { bottom in
            CGRect(x: margin, y: margin + bottom - thickness, width: width - 2 * margin, height: thickness)
        }
        boardFrames = boards
        // Things keep a little in from the ends of the boards.
        let left = margin + gap, right = width - margin - gap

        let backSide = max(Self.minimumTouch, min(72, tallest * 0.8))
        backFrame = CGRect(x: margin, y: margin, width: backSide, height: backSide)

        /// `count` things of one size spread evenly from `minX` to `maxX`,
        /// standing on `board`.
        func row(_ count: Int, _ item: CGSize, from minX: CGFloat, to maxX: CGFloat, on board: CGRect) -> [CGRect] {
            let cell = (maxX - minX) / CGFloat(count)
            return (0..<count).map { index in
                CGRect(x: minX + (CGFloat(index) + 0.5) * cell - item.width / 2, y: board.minY - item.height,
                       width: item.width, height: item.height)
            }
        }

        let robotsLeft = backFrame.maxX + gap
        let robotCount = RobotCatalog.models.count
        let robotSide = min(tallest, (right - robotsLeft) / CGFloat(robotCount) - gap)
        robotFrames = row(robotCount, CGSize(width: robotSide, height: robotSide),
                          from: robotsLeft, to: right, on: boards[0])

        let colourCount = RobotColour.allCases.count
        let colourSide = min(tallest * 0.86, (right - left) / CGFloat(colourCount) - gap)
        colourFrames = row(colourCount, CGSize(width: colourSide, height: colourSide),
                           from: left, to: right, on: boards[1])

        // The hair over, here and for the columns, keeps one that fits exactly
        // from being lost to rounding.
        let rows = max(1, Int((tallestAtBottom + Self.stickerSpacing) / step + 0.001))

        // The rooms take up to three fifths of the bottom board and the
        // stickers all that is left.
        let roomCount = CGFloat(Room.allCases.count)
        var roomGap = gap
        var roomWidth = min(tallestAtBottom * 1.15, ((right - left) * 0.6 - (roomCount - 1) * gap) / roomCount)
        if roomWidth < Self.minimumTouch {
            // Too small to touch on the smaller iPhones, so there they take
            // all the space one of each sticker leaves, closer together if it
            // comes to that.
            roomWidth = Self.minimumTouch
            let fewestColumns = (Sticker.allCases.count + rows - 1) / rows
            let stickersWidth = CGFloat(fewestColumns) * step - Self.stickerSpacing
            let roomsWidest = right - left - 2 * gap - stickersWidth
            roomGap = min(gap, max(0, (roomsWidest - roomCount * roomWidth) / (roomCount - 1)))
        }
        let roomHeight = min(tallestAtBottom, roomWidth)
        let roomsRight = left + roomCount * roomWidth + (roomCount - 1) * roomGap
        roomFrames = Room.allCases.indices.map { index in
            CGRect(x: left + CGFloat(index) * (roomWidth + roomGap), y: boards[2].minY - roomHeight,
                   width: roomWidth, height: roomHeight)
        }

        let stickersLeft = roomsRight + 2 * gap
        let columns = max(1, Int((right - stickersLeft + Self.stickerSpacing) / step + 0.001))
        stickerFrames = (0..<(rows * columns)).map { index in
            CGRect(x: stickersLeft + CGFloat(index % columns) * step,
                   y: boards[2].minY - stickerSide - CGFloat(index / columns) * step,
                   width: stickerSide, height: stickerSide)
        }
    }
}

/// The Shelf: everything collected, on three oak shelves against an off-white
/// wall. The robots stand on the top one in the picked colour, the colours on
/// the middle one, and the rooms and stickers on the bottom one.
///
/// Whatever is owned is drawn in full, and whatever is not yet is a soft
/// dashed outline of the same shape. Touching a robot, colour or room picks it
/// for the next play with a click, a light tap and its name spoken, and the
/// teal ring moves to it. Touching a sticker speaks its name and wiggles it,
/// or only speaks with Reduce Motion on. An outline takes no touches. The
/// frosted button in the corner runs `onBack`. No text: everything carries a
/// spoken label only.
struct ShelfView: View {
    let state: CollectionState
    /// A robot, colour or room that is owned was touched.
    let onPick: (Reward) -> Void
    let onBack: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var audio = RevealAudio()
    /// How many times each sticker has been touched, by its spot's id; each
    /// step up sets off one wiggle.
    @State private var wiggles: [Int: Int] = [:]

    var body: some View {
        GeometryReader { geometry in
            let layout = ShelfLayout(size: geometry.size)
            let contents = ShelfContents(state, stickerRoom: layout.stickerFrames.count)

            ZStack(alignment: .topLeading) {
                Color.clear
                ForEach(layout.boardFrames.indices, id: \.self) { index in
                    board(layout.boardFrames[index])
                }
                FrostedRoundButton(size: layout.backFrame.width, spokenLabel: "Back to the dock", action: goBack) {
                    Image(systemName: "arrow.backward")
                        .font(.system(size: layout.backFrame.width * 0.4, weight: .bold))
                }
                .position(x: layout.backFrame.midX, y: layout.backFrame.midY)
                spots(contents.robots, frames: layout.robotFrames)
                spots(contents.colours, frames: layout.colourFrames)
                spots(contents.rooms, frames: layout.roomFrames)
                ForEach(Array(contents.stickers.enumerated()), id: \.element.id) { index, spot in
                    stickerButton(spot, frame: layout.stickerFrames[index])
                }
            }
        }
        .background {
            LinearGradient(colors: [Color(hex: 0xFBF9F5), Color(hex: 0xE8E3D9)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        }
    }

    // MARK: - What the shelves hold

    /// An oak board seen from the front, with a soft shadow on the wall
    /// beneath it.
    private func board(_ frame: CGRect) -> some View {
        RoundedRectangle(cornerRadius: frame.height * 0.2)
            .fill(LinearGradient(colors: [Color(hex: 0xDDBF93), Color(hex: 0xBE9865)],
                                 startPoint: .top, endPoint: .bottom))
            .frame(width: frame.width, height: frame.height)
            .shadow(color: .black.opacity(0.24), radius: 6, y: 6)
            .position(x: frame.midX, y: frame.midY)
            .accessibilityHidden(true)
    }

    private func spots(_ spots: [ShelfContents.Spot], frames: [CGRect]) -> some View {
        ForEach(Array(spots.enumerated()), id: \.element.item) { index, spot in
            spotView(spot, frame: frames[index])
                .position(x: frames[index].midX, y: frames[index].midY)
        }
    }

    /// An owned item is a button; an outline is only a picture.
    @ViewBuilder
    private func spotView(_ spot: ShelfContents.Spot, frame: CGRect) -> some View {
        let picture = ShelfPicture(spot: spot, colour: state.selectedColour)
            .frame(width: frame.width, height: frame.height)
        if let item = spot.pick {
            Button {
                pick(item, named: spot.spokenName)
            } label: {
                picture.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(spot.spokenName)
            .accessibilityAddTraits(spot.isPicked ? .isSelected : [])
        } else {
            picture
                .allowsHitTesting(false)
                .accessibilityElement()
                .accessibilityLabel(spot.spokenName)
        }
    }

    private func stickerButton(_ spot: ShelfContents.StickerSpot, frame: CGRect) -> some View {
        Button {
            audio.say(spot.spokenName)
            if !reduceMotion { wiggles[spot.id, default: 0] += 1 }
        } label: {
            Image(systemName: ParcelReveal.symbol(for: spot.sticker))
                .resizable()
                .scaledToFit()
                .foregroundStyle(Color.accentTeal)
                .frame(width: frame.width * 0.58, height: frame.height * 0.58)
                .frame(width: frame.width * 0.94, height: frame.height * 0.94)
                .background {
                    Circle().fill(.white).shadow(color: .black.opacity(0.2), radius: 3, y: 2)
                }
                .keyframeAnimator(initialValue: 0.0, trigger: wiggles[spot.id, default: 0]) { content, angle in
                    content.rotationEffect(.degrees(angle))
                } keyframes: { _ in
                    KeyframeTrack {
                        CubicKeyframe(-14, duration: 0.1)
                        CubicKeyframe(12, duration: 0.14)
                        CubicKeyframe(-7, duration: 0.12)
                        CubicKeyframe(0, duration: 0.12)
                    }
                }
                .frame(width: frame.width, height: frame.height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .position(x: frame.midX, y: frame.midY)
        .accessibilityLabel(spot.spokenName)
    }

    // MARK: - Touches

    /// Picks an owned item with a click, a light tap and its name, the ring
    /// sliding to it.
    private func pick(_ item: Reward, named name: String) {
        GameAudio.shared.playClick()
        GameHaptics.shared.play(.choicePicked)
        audio.say(name)
        withAnimation(.easeOut(duration: 0.2)) { onPick(item) }
    }

    private func goBack() {
        GameAudio.shared.playClick()
        GameHaptics.shared.play(.choicePicked)
        onBack()
    }
}

// MARK: - Drawing

/// One robot, colour or room as it stands on the Shelf: in full with a teal
/// ring when picked, or a dashed outline of its shape when not owned.
private struct ShelfPicture: View {
    let spot: ShelfContents.Spot
    /// The picked colour, which every robot is painted in.
    let colour: RobotColour

    private static let outlineInk = Color(hex: 0x8A8172).opacity(0.6)
    private static let ringWidth: CGFloat = 3
    private static let dashes = StrokeStyle(lineWidth: 2, lineCap: .round, dash: [6, 6])

    var body: some View {
        switch spot.item {
        case .model(let id): robot((RobotCatalog.model(id: id) ?? RobotCatalog.round).bodyShape)
        case .colour(let colour): swatch(colour)
        case .room(let room): tile(room.kind)
        case .sticker: EmptyView()
        }
    }

    /// The robot from above, front up, its ring following its body.
    private func robot(_ shape: BodyShape) -> some View {
        Canvas { context, size in
            // The robot's 300 × 300 picture, drawn small enough to leave the
            // ring room around it.
            let scale = size.width / 324
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -150, y: -150)
            guard spot.isOwned else {
                var style = Self.dashes
                style.lineWidth /= scale
                style.dash = style.dash.map { $0 / scale }
                context.stroke(RobotTopArt.outline(shape, inset: 4), with: .color(Self.outlineInk), style: style)
                return
            }
            RobotTopArt.draw(shape, colour: colour, glowing: false, in: context)
            if spot.isPicked {
                context.stroke(RobotTopArt.outline(shape, inset: -10), with: .color(.accentTeal),
                               lineWidth: Self.ringWidth / scale)
            }
        }
        .shadow(color: .black.opacity(spot.isOwned ? 0.22 : 0), radius: 5, y: 3)
    }

    /// A round swatch lit as the robot's shell is, with a thin dark edge so
    /// white shows against the wall.
    private func swatch(_ colour: RobotColour) -> some View {
        GeometryReader { geometry in
            let side = geometry.size.width
            ZStack {
                if spot.isOwned {
                    let shell = colour.shell
                    Circle()
                        .fill(RadialGradient(colors: [shell.light, shell.dark], center: UnitPoint(x: 0.38, y: 0.32),
                                             startRadius: 0, endRadius: side * 0.7))
                        .overlay(Circle().strokeBorder(Color(hex: 0x2A2F36).opacity(0.45), lineWidth: 1))
                        .shadow(color: .black.opacity(0.2), radius: 4, y: 3)
                        .padding(Self.ringWidth + 3)
                    Circle()
                        .strokeBorder(Color.accentTeal, lineWidth: Self.ringWidth)
                        .opacity(spot.isPicked ? 1 : 0)
                } else {
                    Circle()
                        .strokeBorder(Self.outlineInk, style: Self.dashes)
                        .padding(Self.ringWidth + 3)
                }
            }
        }
    }

    /// The room from above on a white card.
    private func tile(_ kind: RoomKind) -> some View {
        GeometryReader { geometry in
            let padding = max(6, geometry.size.height * 0.08)
            let card = RoundedRectangle(cornerRadius: padding * 1.4)
            ZStack {
                if spot.isOwned {
                    card.fill(.white)
                        .shadow(color: .black.opacity(0.2), radius: 5, y: 3)
                    RoomPicture(kind: kind)
                        .padding(padding)
                    card.strokeBorder(Color.accentTeal, lineWidth: Self.ringWidth)
                        .opacity(spot.isPicked ? 1 : 0)
                } else {
                    card.strokeBorder(Self.outlineInk, style: Self.dashes)
                }
            }
        }
    }
}

/// The two shelves with a few things on them that stand for the Shelf on the
/// Dock's button.
struct ShelfGlyph: View {
    var body: some View {
        Canvas { context, size in
            let ink = GraphicsContext.Shading.color(Color(hex: 0x2A2F36))
            context.scaleBy(x: size.width / 100, y: size.height / 100)
            for y in [42.0, 90.0] {
                context.fill(Path(roundedRect: CGRect(x: 2, y: y, width: 96, height: 9), cornerRadius: 4), with: ink)
            }
            context.fill(Path(ellipseIn: CGRect(x: 14, y: 10, width: 30, height: 30)), with: ink)
            context.fill(Path(roundedRect: CGRect(x: 58, y: 12, width: 28, height: 28), cornerRadius: 7), with: ink)
            context.fill(Path(roundedRect: CGRect(x: 14, y: 60, width: 36, height: 28), cornerRadius: 5), with: ink)
            context.fill(Path(ellipseIn: CGRect(x: 62, y: 64, width: 24, height: 24)), with: ink)
        }
    }
}

/// A round frosted glass button with a dark picture in the middle and a
/// spoken label.
struct FrostedRoundButton<Picture: View>: View {
    let size: CGFloat
    let spokenLabel: String
    let action: () -> Void
    @ViewBuilder let picture: Picture

    var body: some View {
        Button(action: action) {
            picture
                .foregroundStyle(Color(hex: 0x2A2F36))
                .frame(width: size, height: size)
                .background {
                    Circle()
                        .fill(.ultraThinMaterial)
                        .overlay(Circle().fill(.white.opacity(0.78)))
                        .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1))
                        .shadow(color: .black.opacity(0.24), radius: 8, y: 3)
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spokenLabel)
    }
}

#Preview(traits: .landscapeLeft) {
    ShelfView(state: .starting, onPick: { _ in }, onBack: {})
}
