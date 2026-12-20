//
//  ContentView.swift
//  DustBot
//
//  Created by Robert Sterenchak on 12/17/26.
//

import SwiftUI

/// Shows whichever screen the game flow is on.
///
/// Home again is a stand-in until its own build lands. No screen shows text:
/// each carries a picture control that leads onward, so none is a dead end.
///
/// One home is shared by the Camera view and the Map view. It runs while
/// either is showing, and a robot that drives back onto its dock ends the
/// clean: the home buttons on both screens only send the robot driving back,
/// and Home again follows once it docks. Cleaning the last mess sends the
/// robot back by itself. Every docking earns exactly one reward, which Home
/// again shows as a picture of its kind. A room earned is open from the next
/// clean on.
///
/// The motor hum started on the Dock plays on through both views. Each mess
/// cleaned gives a pick-up sound over it, the last one a chime as well,
/// docking winds it down, and a clean that ends any other way silences it at
/// once.
struct ContentView: View {
    @State private var flow = GameFlow()
    @State private var collection = PlayerCollection()
    @State private var world = HomeWorld()
    /// What the last clean earned, shown on Home again.
    @State private var reward: Reward?

    var body: some View {
        ZStack {
            switch flow.screen {
            case .buildBench:
                BuildBenchView(
                    model: RobotCatalog.model(id: collection.state.selectedModel) ?? RobotCatalog.round,
                    onComplete: flow.finishBuild
                )
            case .dock:
                DockView(
                    model: RobotCatalog.model(id: collection.state.selectedModel) ?? RobotCatalog.round,
                    colour: collection.state.selectedColour,
                    onStart: startClean
                )
            case .camera:
                ZStack {
                    CameraView(world: world)
                    CameraControls(world: world, colour: collection.state.selectedColour, onShowMap: flow.showMap)
                }
            case .map:
                MapView(world: world, onShowCamera: flow.showCamera)
            case .homeAgain:
                PlaceholderScreen(symbol: reward.map(Self.symbol(for:)) ?? "gift") {
                    PictureButton(symbol: "arrow.forward", label: "Build again", action: flow.finishClean)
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
            reward = collection.awardNext()
            flow.returnHome()
        }
        .onChange(of: isCleaning) { _, cleaning in
            if !cleaning { GameAudio.shared.stopMotor() }
        }
        .onChange(of: world.messes.count) { before, after in
            guard isCleaning && after < before else { return }
            GameAudio.shared.playPickUp(times: before - after)
            if after == 0 { GameAudio.shared.playChime() }
        }
    }

    /// The picture Home again shows for the kind of thing just earned.
    nonisolated private static func symbol(for reward: Reward) -> String {
        switch reward {
        case .room: "sofa.fill"
        case .colour: "paintpalette.fill"
        case .model: "gearshape.2.fill"
        case .sticker: "star.fill"
        }
    }

    private var isCleaning: Bool {
        flow.screen == .camera || flow.screen == .map
    }

    /// A fresh home for every clean, with the robot leaving its dock. Only the
    /// rooms in the collection are open; the rest stay behind closed doors.
    private func startClean() {
        let owned = Set(collection.state.rooms.map(\.kind))
        world = HomeWorld(plan: FloorPlan.standard.opening(only: owned))
        world.driveOff()
        flow.start()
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

/// A stand-in screen: a large picture naming the screen, with its controls
/// in a row beneath it.
private struct PlaceholderScreen<Controls: View>: View {
    let symbol: String
    @ViewBuilder let controls: Controls

    var body: some View {
        VStack(spacing: 48) {
            Image(systemName: symbol)
                .font(.system(size: 96))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            HStack(spacing: 40) {
                controls
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A large round button that shows only a picture. The label is spoken by
/// VoiceOver and never drawn.
private struct PictureButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 40, weight: .semibold))
                .frame(width: 96, height: 96)
                .background(.ultraThinMaterial, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

#Preview(traits: .landscapeLeft) {
    ContentView()
}
