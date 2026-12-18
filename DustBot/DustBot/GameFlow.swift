//
//  GameFlow.swift
//  DustBot
//

import Observation

/// The screens of one play, in the order the player meets them.
enum GameScreen: Equatable {
    case buildBench
    case dock
    case camera
    case map
    case homeAgain
}

/// Owns which screen is showing and the only ways to move between them.
///
/// One play runs Build bench → Dock → Camera view (with the Map view a toggle
/// away) → Home again → Build bench. Each method moves on only from the screen
/// it belongs to; called from anywhere else it does nothing, so a stray tap
/// can never jump the player into the middle of the loop.
@Observable
final class GameFlow {
    private(set) var screen: GameScreen

    /// Starts on the Build bench: the app opens straight onto it.
    init(screen: GameScreen = .buildBench) {
        self.screen = screen
    }

    /// The robot is assembled; carry it to its dock.
    func finishBuild() {
        move(from: [.buildBench], to: .dock)
    }

    /// The start button on the dock sends the robot off to clean.
    func start() {
        move(from: [.dock], to: .camera)
    }

    /// Swaps the camera view for the overhead map.
    func showMap() {
        move(from: [.camera], to: .map)
    }

    /// Swaps the overhead map back to the camera view for steering.
    func showCamera() {
        move(from: [.map], to: .camera)
    }

    /// Sends the robot back to its dock, from either cleaning screen.
    func returnHome() {
        move(from: [.camera, .map], to: .homeAgain)
    }

    /// The reward has been seen; the next play begins on the Build bench.
    func finishClean() {
        move(from: [.homeAgain], to: .buildBench)
    }

    private func move(from allowed: Set<GameScreen>, to next: GameScreen) {
        guard allowed.contains(screen) else { return }
        screen = next
    }
}
