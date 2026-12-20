//
//  Collection.swift
//  DustBot
//

import Foundation
import Observation

/// A colour the robot's body can be painted.
enum RobotColour: String, Codable, CaseIterable {
    case charcoal
    case white
    case teal
    case sand
    case red
    case blue
}

/// A room of the home the robot can clean. Each is one of the home's rooms,
/// so earning one opens its door.
enum Room: String, Codable, CaseIterable {
    case livingRoom
    case kitchen
    case bedroom

    /// The room of the floor plan this is.
    var kind: RoomKind {
        switch self {
        case .livingRoom: .livingRoom
        case .kitchen: .kitchen
        case .bedroom: .bedroom
        }
    }
}

/// A purely decorative keepsake, handed out once everything else is owned.
///
/// Stickers can repeat, so a clean always has something to reveal.
enum Sticker: String, Codable, CaseIterable {
    case star
    case heart
    case sparkle
    case house
}

/// One thing a finished clean hands the player.
enum Reward: Codable, Equatable, Hashable {
    case model(Int)
    case colour(RobotColour)
    case room(Room)
    case sticker(Sticker)
}

/// Everything the player owns and has picked, as written to disk.
struct CollectionState: Codable, Equatable {
    var models: [Int]
    var colours: [RobotColour]
    var rooms: [Room]
    var stickers: [Sticker]

    var selectedModel: Int
    var selectedColour: RobotColour
    var selectedRoom: Room

    /// A first play: model 1 in its first colour, cleaning the first room.
    static let starting = CollectionState(
        models: [RobotCatalog.round.id],
        colours: [.charcoal],
        rooms: [.livingRoom],
        stickers: [],
        selectedModel: RobotCatalog.round.id,
        selectedColour: .charcoal,
        selectedRoom: .livingRoom
    )
}

extension CollectionState {
    private enum CodingKeys: String, CodingKey {
        case models, colours, rooms, stickers
        case selectedModel, selectedColour, selectedRoom
    }

    /// Reads a save as leniently as possible, so a save from an older or
    /// newer build keeps everything this build still understands.
    ///
    /// A missing key takes its starting value, an id this build no longer
    /// knows is skipped, the starting items are always owned, and a selection
    /// that is missing, unknown or not owned falls back to the starting one.
    /// Only a file that is not a JSON object at all fails to decode.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let start = CollectionState.starting
        let knownModels = Set(RobotCatalog.models.map(\.id))

        func list<Element: Decodable>(_ key: CodingKeys, of _: Element.Type) -> [Element]? {
            (try? container.decodeIfPresent([Lenient<Element>].self, forKey: key))?
                .compactMap(\.value)
        }
        func value<Value: Decodable>(_ key: CodingKeys, of _: Value.Type) -> Value? {
            try? container.decodeIfPresent(Value.self, forKey: key)
        }

        let models = Self.owning(
            start.models,
            plus: list(.models, of: Int.self)?.filter(knownModels.contains) ?? []
        )
        let colours = Self.owning(start.colours, plus: list(.colours, of: RobotColour.self) ?? [])
        let rooms = Self.owning(start.rooms, plus: list(.rooms, of: Room.self) ?? [])

        self.models = models
        self.colours = colours
        self.rooms = rooms
        stickers = list(.stickers, of: Sticker.self) ?? start.stickers

        selectedModel = value(.selectedModel, of: Int.self)
            .filter(models.contains) ?? start.selectedModel
        selectedColour = value(.selectedColour, of: RobotColour.self)
            .filter(colours.contains) ?? start.selectedColour
        selectedRoom = value(.selectedRoom, of: Room.self)
            .filter(rooms.contains) ?? start.selectedRoom
    }

    /// The saved items, with any starting item the save lacks put in front.
    private static func owning<Item: Equatable>(_ starting: [Item], plus saved: [Item]) -> [Item] {
        starting.filter { !saved.contains($0) } + saved
    }
}

/// One element of a saved list, or nothing when this build cannot read it,
/// so a single unknown id is skipped instead of failing the whole list.
private struct Lenient<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: Decoder) throws {
        value = try? decoder.singleValueContainer().decode(Value.self)
    }
}

private extension Optional {
    func filter(_ isIncluded: (Wrapped) -> Bool) -> Wrapped? {
        flatMap { isIncluded($0) ? $0 : nil }
    }
}

/// What the player has collected, kept on the phone between plays.
///
/// Things are only ever added, never taken away. Every change is written
/// straight to a JSON file, by default in Application Support.
@Observable
final class PlayerCollection {
    private(set) var state: CollectionState

    @ObservationIgnored private let fileURL: URL

    /// Where the collection lives unless a caller picks somewhere else.
    static var defaultFileURL: URL {
        URL.applicationSupportDirectory.appending(path: "collection.json")
    }

    /// Loads the saved collection, or starts a fresh one if none is saved.
    ///
    /// A saved file that cannot be read at all is moved aside to
    /// `collection.unreadable.json` before starting fresh, so the next save
    /// never overwrites it.
    init(fileURL: URL = PlayerCollection.defaultFileURL) {
        self.fileURL = fileURL
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode(CollectionState.self, from: data) {
            state = saved
        } else {
            state = .starting
            Self.moveAside(fileURL)
        }
    }

    /// Moves an unreadable save beside itself as `collection.unreadable.json`,
    /// replacing any earlier one. Does nothing when there is no save.
    private static func moveAside(_ fileURL: URL) {
        let files = FileManager.default
        guard files.fileExists(atPath: fileURL.path) else { return }
        let destination = fileURL.deletingLastPathComponent()
            .appending(path: "collection.unreadable.json")
        try? files.removeItem(at: destination)
        do {
            try files.moveItem(at: fileURL, to: destination)
        } catch {
            assertionFailure("Could not move the unreadable collection aside: \(error)")
        }
    }

    /// Every reward that can be owned for good, in the order they are handed
    /// out: one of each kind in turn, so consecutive cleans bring something
    /// different.
    static let unlockOrder: [Reward] = {
        let models = RobotCatalog.models.map { Reward.model($0.id) }
        let colours = RobotColour.allCases.map(Reward.colour)
        let rooms = Room.allCases.map(Reward.room)
        let queues = [rooms, colours, models]
        var order: [Reward] = []
        for index in 0..<(queues.map(\.count).max() ?? 0) {
            for queue in queues where index < queue.count {
                order.append(queue[index])
            }
        }
        return order
    }()

    func owns(_ reward: Reward) -> Bool {
        switch reward {
        case .model(let id): state.models.contains(id)
        case .colour(let colour): state.colours.contains(colour)
        case .room(let room): state.rooms.contains(room)
        case .sticker(let sticker): state.stickers.contains(sticker)
        }
    }

    /// Grants the reward for a finished clean, saves it, and returns it.
    ///
    /// Always grants something not yet owned while anything remains. Once
    /// everything is owned it grants a sticker instead, so every clean still
    /// ends with a reveal.
    @discardableResult
    func awardNext() -> Reward {
        let reward = Self.unlockOrder.first { !owns($0) } ?? nextSticker()
        switch reward {
        case .model(let id): state.models.append(id)
        case .colour(let colour): state.colours.append(colour)
        case .room(let room): state.rooms.append(room)
        case .sticker(let sticker): state.stickers.append(sticker)
        }
        save()
        return reward
    }

    /// Picks the robot model for the next play. Ignored unless it is owned.
    func selectModel(_ id: Int) {
        guard state.models.contains(id) else { return }
        state.selectedModel = id
        save()
    }

    /// Picks the robot colour for the next play. Ignored unless it is owned.
    func selectColour(_ colour: RobotColour) {
        guard state.colours.contains(colour) else { return }
        state.selectedColour = colour
        save()
    }

    /// Picks a model or colour just earned for the next play, so the next
    /// build and clean use it. A room or sticker changes no selection.
    func selectEarned(_ reward: Reward) {
        switch reward {
        case .model(let id): selectModel(id)
        case .colour(let colour): selectColour(colour)
        case .room, .sticker: break
        }
    }

    /// Picks the room for the next play. Ignored unless it is owned.
    func selectRoom(_ room: Room) {
        guard state.rooms.contains(room) else { return }
        state.selectedRoom = room
        save()
    }

    /// Stickers go round in a fixed cycle.
    private func nextSticker() -> Reward {
        let all = Sticker.allCases
        return .sticker(all[state.stickers.count % all.count])
    }

    /// Writes the collection to disk. A failed write leaves the collection in
    /// memory untouched, and the next change tries again.
    private func save() {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let data = try JSONEncoder().encode(state)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            assertionFailure("Could not save the collection: \(error)")
        }
    }
}
