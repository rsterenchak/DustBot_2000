//
//  ContentView.swift
//  DustBot
//
//  Created by Robert Sterenchak on 12/17/26.
//

import SwiftUI

/// Shows whichever screen the game flow is on.
///
/// The app opens on the entrance; its play button leads to the Build bench,
/// and every later play starts there. Coming back from the background keeps
/// whatever screen was showing. The game's name on the entrance is the only
/// text: every other screen carries a picture control that leads onward, so
/// none is a dead end.
///
/// One home is shared by the Camera view and the Map view. It runs while
/// either is showing, and a robot that drives back onto its dock ends the
/// clean: the home buttons on both screens only send the robot driving back,
/// and Home again follows a moment after it docks, once the connection chime
/// has been heard. Cleaning the last mess sends the robot back by itself and is celebrated: a tune, sparkles across the view
/// and the success vibration, together and once, and from then on the reward
/// parcel waits beside the dock in both views. Every docking earns exactly one reward, which Home
/// again reveals from a parcel and shows changing the home or the robot. A room earned is open from the next clean on,
/// and a model or colour earned is picked for the next build once the player
/// goes on from Home again. A room of another place, such as the warehouse's
/// loading bay, moves every later clean to that place.
///
/// The motor hum started on the Dock plays on through both views. Each mess
/// cleaned gives a pick-up sound over it, the last one the tune as well,
/// docking winds it down, a chime follows as the robot connects, and a clean
/// that ends any other way silences it at once. Pick-ups, the last mess, fresh
/// bumps, docking and connecting are felt as well as heard, each through
/// `GameHaptics`.
struct ContentView: View {
    @State private var flow = GameFlow()
    @State private var collection = PlayerCollection()
    @State private var world = HomeWorld()
    /// What the last clean earned, shown on Home again.
    @State private var reward: Reward?
    /// What that reward changes on Home again, from the collection before it
    /// was awarded.
    @State private var rewardChange = RewardChange.nothing

    var body: some View {
        ZStack {
            switch flow.screen {
            case .entrance:
                EntranceView(
                    model: RobotCatalog.model(id: collection.state.selectedModel) ?? RobotCatalog.round,
                    colour: collection.state.selectedColour,
                    onPlay: flow.play
                )
            case .buildBench:
                BuildBenchView(
                    model: RobotCatalog.model(id: collection.state.selectedModel) ?? RobotCatalog.round,
                    colour: collection.state.selectedColour,
                    choices: BenchChoices(collection.state),
                    onPickModel: collection.selectModel,
                    onComplete: flow.finishBuild
                )
            case .dock:
                DockView(
                    model: RobotCatalog.model(id: collection.state.selectedModel) ?? RobotCatalog.round,
                    colour: collection.state.selectedColour,
                    choices: DockChoices(collection.state),
                    onPickColour: collection.selectColour,
                    onPickPlace: collection.selectPlace,
                    onStart: startClean
                )
            case .camera:
                ZStack {
                    CameraView(world: world)
                    CelebrationSparkles(elapsed: world.timeSinceAllClean)
                    CameraControls(world: world, colour: collection.state.selectedColour, onShowMap: flow.showMap)
                }
            case .map:
                MapView(world: world, colour: collection.state.selectedColour, onShowCamera: flow.showCamera)
            case .homeAgain:
                if let reward {
                    HomeAgainView(
                        reward: reward,
                        change: rewardChange,
                        model: RobotCatalog.model(id: collection.state.selectedModel) ?? RobotCatalog.round,
                        colour: collection.state.selectedColour,
                        onGoOn: finishClean
                    )
                } else {
                    // Nothing to reveal: go straight on rather than stall.
                    Color.clear.onAppear(perform: flow.finishClean)
                }
            }
        }
        .task(id: isCleaning) {
            guard isCleaning else { return }
            await runWorld()
        }
        .onChange(of: world.isDocked) { _, docked in
            guard docked && isCleaning else { return }
            GameAudio.shared.windDownMotor()
            GameHaptics.shared.play(.docking)
            let before = collection.state
            let earned = collection.awardNext()
            rewardChange = RewardChange.of(earned, before: before)
            reward = earned
        }
        .task(id: world.isDocked) {
            guard world.isDocked && isCleaning else { return }
            await finishDocking()
        }
        .onChange(of: isCleaning) { _, cleaning in
            if !cleaning { GameAudio.shared.stopMotor() }
        }
        .onChange(of: world.messes.count) { before, after in
            guard isCleaning && after < before else { return }
            GameAudio.shared.playPickUp(times: before - after)
            if after == 0 { GameAudio.shared.playTune() }
            // One tap however many went at once; the last gets the success
            // pattern instead.
            GameHaptics.shared.play(after == 0 ? .lastMess : .messCleaned)
        }
        .onChange(of: world.freshBumpCount) { before, after in
            guard isCleaning && after > before else { return }
            GameHaptics.shared.play(.bump)
        }
    }

    private var isCleaning: Bool {
        flow.screen == .camera || flow.screen == .map
    }

    /// A fresh clean of the place picked in the collection for every play,
    /// with the robot leaving its dock. Only the rooms of that place in the
    /// collection are open; the rest stay behind closed doors.
    private func startClean() {
        world = HomeWorld(plan: collection.state.planToClean)
        world.driveOff()
        flow.start()
    }

    /// The moments after docking: the connection chime with its vibration,
    /// then Home again once the chime has been heard. The reward is already
    /// saved by now, so closing the app here loses nothing.
    private func finishDocking() async {
        do {
            try await Task.sleep(for: .seconds(DockingHold.chimeStart))
            GameAudio.shared.playConnection()
            GameHaptics.shared.play(.connected)
            try await Task.sleep(for: .seconds(DockingHold.homeAgainStart - DockingHold.chimeStart))
        } catch {
            return
        }
        flow.returnHome()
    }

    /// The reward has been seen: a model or colour just earned becomes the
    /// one picked, then the next play begins on the Build bench.
    private func finishClean() {
        if let reward { collection.selectEarned(reward) }
        flow.finishClean()
    }

    /// Moves the robot on about once a frame, by however long really passed,
    /// until the clean ends and this task is cancelled.
    private func runWorld() async {
        let clock = ContinuousClock()
        var last = clock.now
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(16))
            let now = clock.now
            let elapsed = now - last
            last = now
            world.tick(dt: Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18)
        }
    }
}

#Preview(traits: .landscapeLeft) {
    ContentView()
}
