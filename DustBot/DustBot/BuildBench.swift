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

    init(model: RobotModel, now: Date = .now) {
        self.model = model
        self.tray = model.parts.enumerated().map { LoosePart(id: $0.offset, kind: $0.element.kind) }
        self.lastActivity = now
    }

    var isComplete: Bool { filledSlots.count == model.parts.count }

    func isFilled(_ slot: Int) -> Bool { filledSlots.contains(slot) }

    /// The player has picked up a part from the tray.
    func pickUp(_ partID: LoosePart.ID, at now: Date = .now) {
        heldKind = tray.first { $0.id == partID }?.kind
        lastActivity = now
    }

    /// The player has let go of a part at `point` on the bench.
    ///
    /// The part fits the nearest empty outline of the same kind within
    /// `snapRadius`, so either wheel fits either wheel outline. Anywhere else,
    /// including on an outline of another kind, it goes back to the tray.
    @discardableResult
    func drop(_ partID: LoosePart.ID, at point: CGPoint, now: Date = .now) -> DropOutcome {
        heldKind = nil
        lastActivity = now
        guard let index = tray.firstIndex(where: { $0.id == partID }),
              let slot = nearestEmptySlot(of: tray[index].kind, to: point) else {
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

    private func nearestEmptySlot(of kind: PartKind, to point: CGPoint) -> Int? {
        model.parts.indices
            .filter { !filledSlots.contains($0) && model.parts[$0].kind == kind }
            .map { (slot: $0, distance: distance(model.parts[$0].outlinePosition, point)) }
            .filter { $0.distance <= Self.snapRadius }
            .min { $0.distance < $1.distance }?
            .slot
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(a.x - b.x, a.y - b.y)
    }
}
