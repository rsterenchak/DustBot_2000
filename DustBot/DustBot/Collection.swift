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

/// A room of the home the robot can clean.
enum Room: String, Codable, CaseIterable {
    case livingRoom
    case kitchen
    case bedroom
    case hallway
    case bathroom
}

/// A purely decorative keepsake, handed out once everything else is owned.
///
/// Stickers can repeat, so a clean always has something to reveal.
enum Sticker: String, Codable, CaseIterable {
    case star
    case heart
    case sparkle
    case rocket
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

    /// Loads the saved collection, or starts a fresh one if none is saved or
    /// the saved file cannot be read.
    init(fileURL: URL = PlayerCollection.defaultFileURL) {
        self.fileURL = fileURL
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode(CollectionState.self, from: data) {
            state = saved
        } else {
            state = .starting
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
