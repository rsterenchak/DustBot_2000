//
//  RobotCatalog.swift
//  DustBot
//

import CoreGraphics

/// The outline of a robot's body as seen turned over on the Build bench.
enum BodyShape: String, Codable, CaseIterable {
    /// Round all the way around.
    case round
    /// Flat at the front, round at the back.
    case squareFront
    /// A small rounded square.
    case compact
    /// A boxy floor sweeper, with brushes and wheels standing out past its body.
    case sweeper
    /// A long, low rounded rectangle with no turret.
    case slim
    /// A tall floor scrubber with a water tank on top, its pad standing out in
    /// front of its body and its squeegee behind.
    case scrubber
    /// A round drum on two big wheels, with a nozzle standing out in front of it
    /// and a hose running down to that.
    case drumVac
}

/// The kinds of loose part the player fits onto a robot.
///
/// Parts are told apart by shape, so each kind has one outline on the bench.
enum PartKind: String, Codable, CaseIterable {
    case sideBrush
    case rollerBrush
    case mopPad
    case mopPlate
    case wheel
    case dustbin
    case bigBrush
    case hopper
    case camera
    case battery
    case scrubPad
    case waterTank
    case squeegee
    case nozzle
    case hose
    case filter

    /// What the game says aloud when a part of this kind snaps into place.
    var spokenName: String {
        switch self {
        case .sideBrush: "Side brush"
        case .rollerBrush: "Roller brush"
        case .mopPad: "Mop pad"
        case .mopPlate: "Mop plate"
        case .wheel: "Wheel"
        case .dustbin: "Dustbin"
        case .bigBrush: "Big brush"
        case .hopper: "Hopper"
        case .camera: "Camera"
        case .battery: "Battery"
        case .scrubPad: "Scrubbing pad"
        case .waterTank: "Water tank"
        case .squeegee: "Squeegee"
        case .nozzle: "Nozzle"
        case .hose: "Hose"
        case .filter: "Filter"
        }
    }
}

/// One part of one robot model, and where its dashed outline sits.
struct RobotPart: Equatable, Hashable {
    let kind: PartKind

    /// The centre of the part's outline on the turned-over robot, in the
    /// 300 × 300 bench picture of `docs/mockups/build-bench*.html`, with the
    /// origin at the top left and the robot's front at the top.
    let outlinePosition: CGPoint

    var spokenName: String { kind.spokenName }

    init(_ kind: PartKind, x: CGFloat, y: CGFloat) {
        self.kind = kind
        self.outlinePosition = CGPoint(x: x, y: y)
    }
}

/// A robot the player can build, with every part it needs.
struct RobotModel: Identifiable, Equatable {
    /// The model's number, counting from 1.
    let id: Int
    let bodyShape: BodyShape
    let parts: [RobotPart]

    /// Whether the robot carries a mop, and so leaves the floor wet behind it.
    var mops: Bool { parts.contains { [.mopPad, .mopPlate, .scrubPad].contains($0.kind) } }
}

/// Every robot model in the game, in the order the player can earn them.
enum RobotCatalog {
    /// Round, with one side brush, one roller brush, two mop pads and two wheels.
    static let round = RobotModel(
        id: 1,
        bodyShape: .round,
        parts: [
            RobotPart(.sideBrush, x: 70, y: 92),
            RobotPart(.rollerBrush, x: 150, y: 150),
            RobotPart(.mopPad, x: 104, y: 222),
            RobotPart(.mopPad, x: 196, y: 222),
            RobotPart(.wheel, x: 40, y: 150),
            RobotPart(.wheel, x: 260, y: 150),
        ]
    )

    /// Square front, with two side brushes, twin roller brushes, one mop plate
    /// and two wheels.
    static let squareFront = RobotModel(
        id: 2,
        bodyShape: .squareFront,
        parts: [
            RobotPart(.sideBrush, x: 62, y: 60),
            RobotPart(.sideBrush, x: 238, y: 60),
            RobotPart(.rollerBrush, x: 150, y: 112),
            RobotPart(.rollerBrush, x: 150, y: 160),
            RobotPart(.mopPlate, x: 150, y: 232),
            RobotPart(.wheel, x: 44, y: 152),
            RobotPart(.wheel, x: 256, y: 152),
        ]
    )

    /// Compact, with two side brushes, one roller brush, a dustbin and two
    /// wheels. It has no mop.
    static let compact = RobotModel(
        id: 3,
        bodyShape: .compact,
        parts: [
            RobotPart(.sideBrush, x: 72, y: 76),
            RobotPart(.sideBrush, x: 228, y: 76),
            RobotPart(.rollerBrush, x: 150, y: 140),
            RobotPart(.dustbin, x: 150, y: 224),
            RobotPart(.wheel, x: 46, y: 158),
            RobotPart(.wheel, x: 254, y: 158),
        ]
    )

    /// An industrial floor sweeper, with two big brushes, one roller brush, a
    /// hopper and two wheels. It has no mop.
    static let sweeper = RobotModel(
        id: 4,
        bodyShape: .sweeper,
        parts: [
            RobotPart(.bigBrush, x: 76, y: 76),
            RobotPart(.bigBrush, x: 224, y: 76),
            RobotPart(.rollerBrush, x: 150, y: 150),
            RobotPart(.hopper, x: 150, y: 220),
            RobotPart(.wheel, x: 68, y: 214),
            RobotPart(.wheel, x: 232, y: 214),
        ]
    )

    /// A flat home robot, with a camera, one side brush, one roller brush, a
    /// battery and two wheels. It has no mop.
    static let slim = RobotModel(
        id: 5,
        bodyShape: .slim,
        parts: [
            RobotPart(.camera, x: 150, y: 46),
            RobotPart(.sideBrush, x: 98, y: 94),
            RobotPart(.rollerBrush, x: 150, y: 150),
            RobotPart(.battery, x: 150, y: 226),
            RobotPart(.wheel, x: 66, y: 176),
            RobotPart(.wheel, x: 234, y: 176),
        ]
    )

    /// An industrial floor scrubber, with one big scrubbing pad, a water tank, a
    /// squeegee and two wheels. The pad is its mop.
    static let scrubber = RobotModel(
        id: 6,
        bodyShape: .scrubber,
        parts: [
            RobotPart(.scrubPad, x: 150, y: 92),
            RobotPart(.waterTank, x: 150, y: 206),
            RobotPart(.squeegee, x: 150, y: 256),
            RobotPart(.wheel, x: 62, y: 206),
            RobotPart(.wheel, x: 238, y: 206),
        ]
    )

    /// A shop vacuum that drives itself, with a nozzle, a hose, a filter and two
    /// wheels. It has no mop.
    static let drumVac = RobotModel(
        id: 7,
        bodyShape: .drumVac,
        parts: [
            RobotPart(.nozzle, x: 150, y: 42),
            RobotPart(.hose, x: 150, y: 118),
            RobotPart(.filter, x: 150, y: 182),
            RobotPart(.wheel, x: 66, y: 206),
            RobotPart(.wheel, x: 234, y: 206),
        ]
    )

    static let models: [RobotModel] = [round, squareFront, compact, sweeper, slim, scrubber, drumVac]

    /// The model with this number, or nil if there is none.
    static func model(id: Int) -> RobotModel? {
        models.first { $0.id == id }
    }
}
