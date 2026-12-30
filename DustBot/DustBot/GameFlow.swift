//
//  GameFlow.swift
//  DustBot
//

import Observation

/// The screens of the game, in the order the player meets them. The entrance
/// shows once, when the app opens; every play after it starts on the Build
/// bench.
enum GameScreen: Equatable {
    case entrance
    case buildBench
    case dock
    /// Everything collected, a side trip from the Dock.
    case shelf
    case camera
    case map
    case homeAgain
}

/// Owns which screen is showing and the only ways to move between them.
///
/// The app opens on the entrance, whose play button leads to the Build bench.
/// One play then runs Build bench → Dock → Camera view (with the Map view a toggle
/// away) → Home again → Build bench. A clean can also be left part-way, from
/// the Camera view or the Map view back to the Dock. The Shelf opens from the
/// Dock and leads only back to it. Each method moves on only from the screen it
/// belongs to; called from anywhere else it does nothing, so a stray tap can
/// never jump the player into the middle of the loop.
@Observable
final class GameFlow {
    private(set) var screen: GameScreen

    /// Starts on the entrance: the app opens onto it.
    init(screen: GameScreen = .entrance) {
        self.screen = screen
    }

    /// The play button on the entrance leads to the Build bench.
    func play() {
        move(from: [.entrance], to: .buildBench)
    }

    /// The robot is assembled; carry it to its dock.
    func finishBuild() {
        move(from: [.buildBench], to: .dock)
    }

    /// The start button on the dock sends the robot off to clean.
    func start() {
        move(from: [.dock], to: .camera)
    }

    /// The shelf button on the dock shows everything collected.
    func openShelf() {
        move(from: [.dock], to: .shelf)
    }

    /// The Shelf's back button returns to the dock.
    func closeShelf() {
        move(from: [.shelf], to: .dock)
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

    /// Leaves a clean part-way, from either cleaning screen. The Dock follows
    /// rather than Home again, so nothing is earned.
    func backToDock() {
        move(from: [.camera, .map], to: .dock)
    }

    /// The reward has been seen; the next play begins on the Build bench,
    /// not the entrance.
    func finishClean() {
        move(from: [.homeAgain], to: .buildBench)
    }

    /// Whether the motor must be started again now that the app is in front.
    /// iOS stops the sound engine once the app is in the background, so a
    /// clean the player comes back to has lost its hum. Control Centre never
    /// sends the app there and leaves the hum playing. A paused clean gets its
    /// motor from carry on, and a robot on its dock has none.
    func restartsMotor(wasInBackground: Bool, isPaused: Bool, isDocked: Bool) -> Bool {
        let isCleaning = screen == .camera || screen == .map
        return wasInBackground && isCleaning && !isPaused && !isDocked
    }

    /// Whether the phone must not dim and lock by itself. Auto clean is made
    /// for watching, and iOS counts no touches while it runs. Auto clean
    /// switches itself off as the robot docks, so a robot whose clean is over
    /// keeps the screen on until Home again shows. One parked with mess left
    /// is not off duty and lets the phone lock, as steering and a pause do.
    func keepsScreenOn(isPaused: Bool, isAutoCleaning: Bool, isOffDuty: Bool) -> Bool {
        let isCleaning = screen == .camera || screen == .map
        return isCleaning && !isPaused && (isAutoCleaning || isOffDuty)
    }

    private func move(from allowed: Set<GameScreen>, to next: GameScreen) {
        guard allowed.contains(screen) else { return }
        screen = next
    }
}
