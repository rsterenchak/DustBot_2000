//
//  BuildBench.swift
//  DustBot
//

import CoreGraphics
import Foundation
import Observation

/// What happened to a part the player let go of over the bench.
enum DropOutcome: Equatable {
    /// The part fitted the outline at this index in the model's part list.
    case snapped(slot: Int)
    /// The part fitted nothing nearby and goes back to the tray.
    case returned
}

/// The rules of one Build bench: which outlines are filled, which loose parts
/// are still in the tray, where a dropped part lands, and which outline to
/// light up when the player stops for a while.
///
/// Positions are in the 300 × 300 bench picture that `RobotPart` uses, so the
/// rules know nothing about screen size.
@Observable
final class BuildBench {
    /// One loose part waiting in the tray.
    struct LoosePart: Identifiable, Equatable {
        let id: Int
        let kind: PartKind
    }

    /// How far from an outline's centre a drop still counts as on it.
    static let snapRadius: CGFloat = 55

    /// How long the player can go without dragging before an outline glows.
    static let hintDelay: TimeInterval = 4

    let model: RobotModel

    /// Indices into `model.parts` whose outline already holds a part.
    private(set) var filledSlots: Set<Int> = []

    /// The loose parts still in the tray, in the order the tray shows them.
    private(set) var tray: [LoosePart]

    /// The kind of part in the player's hand, or nil when nothing is held.
    private(set) var heldKind: PartKind?

    /// When the player last picked up or let go of a part.
    private(set) var lastActivity: Date

    /// Whether the player has picked up or let go of any part on this bench.
    private var hasStarted = false

    init(model: RobotModel, now: Date = .now) {
        self.model = model
        self.tray = model.parts.enumerated().map { LoosePart(id: $0.offset, kind: $0.element.kind) }
        self.lastActivity = now
    }

    var isComplete: Bool { filledSlots.count == model.parts.count }

    func isFilled(_ slot: Int) -> Bool { filledSlots.contains(slot) }

    /// Whether another robot's body can still be put on the mat: only before
    /// the first part is picked up. Once the build has started it stays
    /// false, even if that part goes back to the tray, so a stray tap can
    /// never undo the player's work.
    var canChangeBody: Bool { !hasStarted && filledSlots.isEmpty && heldKind == nil }

    /// The player has picked up a part from the tray.
    func pickUp(_ partID: LoosePart.ID, at now: Date = .now) {
        heldKind = tray.first { $0.id == partID }?.kind
        hasStarted = true
        lastActivity = now
    }

    /// The player has let go of a part at `point` on the bench, held by its
    /// middle.
    @discardableResult
    func drop(_ partID: LoosePart.ID, at point: CGPoint, now: Date = .now) -> DropOutcome {
        drop(partID, middle: point, finger: point, now: now)
    }

    /// The player has let go of a part whose middle is at `middle` on the
    /// bench, with the finger that held it at `finger`.
    ///
    /// The part fits an empty outline of the same kind within `snapRadius` of
    /// its middle, so either wheel fits either wheel outline. When there is
    /// none, one within `snapRadius` of the finger will do. Of several, the
    /// nearest to the part's middle is filled. Anywhere else, including on an
    /// outline of another kind, the part goes back to the tray.
    @discardableResult
    func drop(_ partID: LoosePart.ID, middle: CGPoint, finger: CGPoint, now: Date = .now) -> DropOutcome {
        heldKind = nil
        hasStarted = true
        lastActivity = now
        guard let index = tray.firstIndex(where: { $0.id == partID }) else { return .returned }
        let kind = tray[index].kind
        let underPart = emptySlots(of: kind, near: middle)
        let inReach = underPart.isEmpty ? emptySlots(of: kind, near: finger) : underPart
        guard let slot = inReach.min(by: { distance(from: $0, to: middle) < distance(from: $1, to: middle) }) else {
            return .returned
        }
        tray.remove(at: index)
        filledSlots.insert(slot)
        return .snapped(slot: slot)
    }

    /// The outline to light up as a hint at `now`, or nil when none should.
    ///
    /// Only once the player has gone `hintDelay` without picking up or
    /// letting go of a part, and never while a part is held. The hint is the
    /// first empty outline in the model's part order, which always has a
    /// matching part still in the tray.
    func hintSlot(at now: Date) -> Int? {
        guard heldKind == nil,
              now.timeIntervalSince(lastActivity) >= Self.hintDelay else { return nil }
        return model.parts.indices.first { !filledSlots.contains($0) }
    }

    /// The empty outlines of this kind with their middle within `snapRadius` of
    /// `point`.
    private func emptySlots(of kind: PartKind, near point: CGPoint) -> [Int] {
        model.parts.indices.filter {
            !filledSlots.contains($0) && model.parts[$0].kind == kind
                && distance(from: $0, to: point) <= Self.snapRadius
        }
    }

    /// How far `point` is from the middle of the outline at `slot`.
    private func distance(from slot: Int, to point: CGPoint) -> CGFloat {
        let outline = model.parts[slot].outlinePosition
        return hypot(outline.x - point.x, outline.y - point.y)
    }
}

/// The robots the Build bench offers to build, worked out from the
/// collection: one for each owned model, in `RobotCatalog.models` order.
///
/// With only one model owned there is nothing to choose between, so the list
/// is empty. Nothing locked or unowned is ever listed.
struct BenchChoices: Equatable {
    struct ModelChoice: Equatable {
        let model: RobotModel
        let isSelected: Bool

        /// The model's name as Home again says it, the picture's only label.
        var spokenName: String { ParcelReveal.spokenName(for: .model(model.id)) }
    }

    let models: [ModelChoice]

    init(_ state: CollectionState) {
        let models = RobotCatalog.models
            .filter { state.models.contains($0.id) }
            .map { ModelChoice(model: $0, isSelected: $0.id == state.selectedModel) }
        self.models = models.count > 1 ? models : []
    }
}

/// Where everything on the Build bench sits for a screen size: the column of
/// robots to choose from at the left edge, the round mat, and the tray of
/// loose parts on the right.
///
/// With no choices the mat and the tray sit exactly where they always have.
/// With a column, the tray stays put and the mat gives up only the room the
/// column needs. Robots too many for one column stand in two, side by side.
/// Every choice gives a touch area of at least `minimumTouch` points.
struct BenchLayout: Equatable {
    static let minimumTouch: CGFloat = 44
    /// The space around the edge of the screen and between the mat and tray.
    static let padding: CGFloat = 24
    /// The space between neighbouring choices, down a column and between two.
    static let choiceSpacing: CGFloat = 12
    /// The space between the columns and the mat.
    static let columnGap: CGFloat = 16
    /// The widest a choice's card grows.
    static let largestChoice: CGFloat = 64
    /// The widest a choice's card grows with two columns.
    static let largestChoiceInTwoColumns: CGFloat = 52
    /// The width of the robot picture the parts' positions are given in.
    static let benchSize: CGFloat = 300
    /// The mat is 342 points across around a 300-point robot.
    static let matToRobot: CGFloat = 342 / 300

    let size: CGSize
    /// The round mat.
    let matFrame: CGRect
    /// The area the tray stands in, centred on the screen's height.
    let trayFrame: CGRect
    /// The touch area of each choice, top to bottom, the left column first.
    let choiceFrames: [CGRect]

    init(size: CGSize, choiceCount: Int) {
        self.size = size
        let width = size.width, height = size.height
        let padding = Self.padding
        let innerHeight = max(0, height - 2 * padding)

        let trayWidth = min(280, width * 0.34)
        trayFrame = CGRect(x: width - padding - trayWidth, y: padding, width: trayWidth, height: innerHeight)

        // The mat fills the room left of the tray, centred in it.
        let matAreaMinX = padding
        let matAreaMaxX = trayFrame.minX - padding
        var diameter = max(0, min(innerHeight, matAreaMaxX - matAreaMinX))
        var matCentreX = (matAreaMinX + matAreaMaxX) / 2

        var choices: [CGRect] = []
        if choiceCount > 0 {
            /// The largest card that lets `count` of them fit in one column.
            func fit(_ count: Int) -> CGFloat {
                (innerHeight - CGFloat(count - 1) * Self.choiceSpacing) / CGFloat(count)
            }
            let isOneColumn = choiceCount == 1 || fit(choiceCount) >= Self.minimumTouch
            // The left column takes the extra one of an odd number.
            let rows = isOneColumn ? choiceCount : (choiceCount + 1) / 2
            let largest = isOneColumn ? Self.largestChoice : Self.largestChoiceInTwoColumns
            let side = min(largest, max(Self.minimumTouch, fit(rows)))
            let step = side + Self.choiceSpacing
            let columnHeight = CGFloat(rows) * side + CGFloat(rows - 1) * Self.choiceSpacing
            let top = (height - columnHeight) / 2
            choices = (0..<choiceCount).map { index in
                CGRect(x: padding + CGFloat(index / rows) * step, y: top + CGFloat(index % rows) * step,
                       width: side, height: side)
            }
            // Shrink and move the mat only as far as it has to.
            let freeMinX = padding + (isOneColumn ? 0 : step) + side + Self.columnGap
            diameter = max(0, min(diameter, matAreaMaxX - freeMinX))
            matCentreX = max(matCentreX, freeMinX + diameter / 2)
        }
        choiceFrames = choices
        matFrame = CGRect(x: matCentreX - diameter / 2, y: height / 2 - diameter / 2,
                          width: diameter, height: diameter)
    }

    /// Screen points per bench point.
    var benchScale: CGFloat { matFrame.width / (Self.benchSize * Self.matToRobot) }

    /// Where the 300 × 300 robot picture sits on screen, in the middle of the mat.
    var robotFrame: CGRect {
        let side = Self.benchSize * benchScale
        return CGRect(x: matFrame.midX - side / 2, y: matFrame.midY - side / 2, width: side, height: side)
    }

    /// A point on screen, in the robot picture's 300 × 300 coordinates. Off
    /// the bench altogether when the screen has no room for a mat.
    func benchPoint(_ location: CGPoint) -> CGPoint {
        let robot = robotFrame
        guard robot.width > 0 else { return CGPoint(x: -.infinity, y: -.infinity) }
        let unit = Self.benchSize / robot.width
        return CGPoint(x: (location.x - robot.minX) * unit, y: (location.y - robot.minY) * unit)
    }

    /// A point in the robot picture's 300 × 300 coordinates, on screen.
    func screenPoint(_ benchPoint: CGPoint) -> CGPoint {
        let robot = robotFrame
        let scale = robot.width / Self.benchSize
        return CGPoint(x: robot.minX + benchPoint.x * scale, y: robot.minY + benchPoint.y * scale)
    }
}
