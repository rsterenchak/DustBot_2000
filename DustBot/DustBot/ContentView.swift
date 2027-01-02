//
//  ContentView.swift
//  DustBot
//
//  Created by Robert Sterenchak on 12/17/26.
//

import QuartzCore
import SwiftUI
import UIKit

/// Shows whichever screen the game flow is on.
///
/// The app opens on the entrance; its play button leads to the Build bench,
/// and every later play starts there. Coming back from the background keeps
/// whatever screen was showing. The game's name on the entrance is the only
/// text: every other screen carries a picture control that leads onward, so
/// none is a dead end.
///
/// The Shelf is a side trip from the Dock and back: what is picked there is
/// picked in the collection, so the Build bench, the Dock and the next clean
/// all use it.
///
/// One home is shared by the Camera view and the Map view. It runs while
/// either is showing, and a robot that drives back onto its dock with no mess
/// left ends the clean: the home buttons on both screens only send the robot
/// driving back. With mess left it parks there instead, and the clean goes on
/// once the player drives it off. Once the clean ends the connection chime plays, the
/// dock sucks the dust bin empty and a teal tick draws itself, and then Home
/// again follows. Cleaning the last mess sends the robot back by itself and is celebrated: a tune, sparkles across the view
/// and the success vibration, together and once, and from then on the reward
/// parcel waits beside the dock in both views. Every docking that ends a clean earns exactly one reward, which Home
/// again reveals from a parcel and shows changing the home or the robot. A room earned is open from the next clean on,
/// and a model or colour earned is picked for the next build once the player
/// goes on from Home again. A room of another place, such as the warehouse's
/// loading bay, moves every later clean to that place.
///
/// Both views can be paused, which holds the clean still behind a veil until
/// the player carries on or goes back to the Dock. Going back leaves the clean
/// without docking, so it earns nothing and changes nothing in the collection.
///
/// The motor hum started on the Dock plays on through both views. Each mess
/// cleaned gives a pick-up sound over it, the last one the tune as well,
/// docking winds it down, a chime follows as the robot connects, then a rush of air as the bin empties, and pausing
/// silences it at once until the player carries on, when it revs up again. A parked robot's motor is silent
/// until it drives off. Coming back to a clean from the background brings the hum back, because iOS
/// silenced it. The phone is kept from locking while auto clean runs, and
/// from any finished clean's docking until Home again shows. Driving into a sticky spill
/// squelches, and each print the wheels then lay ticks. Pick-ups, the last mess, fresh
/// bumps, spills, prints, docking, connecting and the emptying are felt as well as heard, each through
/// `GameHaptics`.
struct ContentView: View {
    @State private var flow = GameFlow()
    @State private var collection = PlayerCollection()
    @State private var world = HomeWorld()
    @State private var pause = CleanPause()
    /// What the last clean earned, shown on Home again.
    @State private var reward: Reward?
    /// What that reward changes on Home again, from the collection before it
    /// was awarded.
    @State private var rewardChange = RewardChange.nothing
    @Environment(\.scenePhase) private var scenePhase
    /// Whether the app has been in the background since it was last in front.
    @State private var wasInBackground = false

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
                    onShowShelf: flow.openShelf,
                    onStart: startClean
                )
            case .shelf:
                ShelfView(state: collection.state, onPick: collection.selectOwned, onBack: flow.closeShelf)
            case .camera:
                ZStack {
                    CameraView(
                        world: world,
                        model: RobotCatalog.model(id: collection.state.selectedModel) ?? RobotCatalog.round,
                        colour: collection.state.selectedColour
                    )
                    CelebrationSparkles(elapsed: world.timeSinceAllClean)
                    CameraControls(world: world, pause: pause, colour: collection.state.selectedColour,
                                   onPause: pauseClean, onShowMap: flow.showMap)
                }
                .heldStill(pause.isPaused)
            case .map:
                MapView(world: world, pause: pause,
                        model: RobotCatalog.model(id: collection.state.selectedModel) ?? RobotCatalog.round,
                        colour: collection.state.selectedColour,
                        onPause: pauseClean, onShowCamera: flow.showCamera)
                    .heldStill(pause.isPaused)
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

            // Over both views alike, so changing view part-way leaves it be.
            if isCleaning {
                AllCleanTick(world: world)
            }

            // In a stack of its own, so only the veil fades and never the
            // change of screen beneath it.
            ZStack {
                if pause.isPaused {
                    PauseScreen(
                        model: RobotCatalog.model(id: collection.state.selectedModel) ?? RobotCatalog.round,
                        colour: collection.state.selectedColour,
                        onCarryOn: carryOn,
                        onBackToDock: leaveClean
                    )
                    .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: pause.isPaused)
        }
        .task(id: isCleaning) {
            guard isCleaning else { return }
            await runWorld()
        }
        .onChange(of: world.isDocked) { _, docked in
            guard docked && isCleaning else { return }
            GameAudio.shared.windDownMotor()
            GameHaptics.shared.play(.docking)
            // Parked with mess left, the clean is not over and earns nothing.
            guard !world.isParked else { return }
            let before = collection.state
            let earned = collection.awardNext()
            rewardChange = RewardChange.of(earned, before: before)
            reward = earned
        }
        .task(id: world.isDocked) {
            guard world.isDocked && isCleaning else { return }
            await finishDocking()
        }
        // Driven off again. Also seen when a new clean replaces one left while
        // parked, whose motor the Dock has already started.
        .onChange(of: world.isParked) { _, parked in
            guard !parked && isCleaning else { return }
            GameAudio.shared.startMotor()
        }
        .onChange(of: isCleaning) { _, cleaning in
            if !cleaning { GameAudio.shared.stopMotor() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { wasInBackground = true }
            if phase == .active { comeBack() }
        }
        .onChange(of: keepsScreenOn, initial: true) { _, keepsOn in
            UIApplication.shared.isIdleTimerDisabled = keepsOn
        }
        // Counted up from the start of each clean, so a new home with less
        // mess in it than the last one left is not taken for a pick-up.
        .onChange(of: world.caughtCount) { before, after in
            guard isCleaning && after > before else { return }
            GameAudio.shared.playPickUp(times: after - before)
            if world.isAllClean { GameAudio.shared.playTune() }
            // One tap however many went at once; the last gets the success
            // pattern instead.
            GameHaptics.shared.play(world.isAllClean ? .lastMess : .messCleaned)
        }
        .onChange(of: world.freshBumpCount) { before, after in
            guard isCleaning && after > before else { return }
            GameHaptics.shared.play(.bump)
        }
        .onChange(of: world.spillEntryCount) { before, after in
            guard isCleaning && after > before else { return }
            GameAudio.shared.playSquelch()
            GameHaptics.shared.play(.spillEntered)
        }
        .onChange(of: world.printsLaidCount) { before, after in
            guard isCleaning && after > before else { return }
            GameAudio.shared.playPrintTick()
            GameHaptics.shared.play(.printLaid)
        }
    }

    private var isCleaning: Bool {
        flow.screen == .camera || flow.screen == .map
    }

    private var keepsScreenOn: Bool {
        flow.keepsScreenOn(isPaused: pause.isPaused, isAutoCleaning: world.isAutoCleaning,
                           isOffDuty: world.isOffDuty)
    }

    /// A fresh clean of the place picked in the collection for every play,
    /// with the robot leaving its dock. Only the rooms of that place in the
    /// collection are open; the rest stay behind closed doors. The crumbs lie
    /// in new spots each time. A robot built with a mop leaves the floor wet
    /// behind it.
    private func startClean() {
        var generator = SystemRandomNumberGenerator()
        let model = RobotCatalog.model(id: collection.state.selectedModel) ?? RobotCatalog.round
        world = HomeWorld(plan: collection.state.planToClean.scatteringCrumbs(using: &generator), mops: model.mops)
        world.driveOff()
        flow.start()
    }

    /// The pause button: the clean holds still and the hum stops.
    private func pauseClean() {
        guard pause.pause(world) else { return }
        feelPausePress()
        GameAudio.shared.stopMotor()
    }

    /// Carry on: the motor revs up again and the clean goes on where it was. A
    /// parked robot stays parked, with its motor silent.
    private func carryOn() {
        guard pause.end() else { return }
        feelPausePress()
        if !world.isParked { GameAudio.shared.startMotor() }
    }

    /// The app is in front again: a clean that lost its hum in the background
    /// gets it back. Every other return is looked at too, for a motor just
    /// started on the Dock when the phone was locked, and because iOS does not
    /// always say that a call, an alarm or Siri is over.
    private func comeBack() {
        let lostHum = flow.restartsMotor(wasInBackground: wasInBackground,
                                         isPaused: pause.isPaused, isDocked: world.isDocked)
        wasInBackground = false
        GameAudio.shared.restoreMotor(soundWasLost: lostHum)
    }

    /// Back to the Dock: the clean is thrown away with nothing earned. The
    /// next press of start makes a fresh one.
    private func leaveClean() {
        guard pause.end() else { return }
        feelPausePress()
        flow.backToDock()
    }

    private func feelPausePress() {
        GameAudio.shared.playClick()
        GameHaptics.shared.play(.choicePicked)
    }

    /// The moments after docking: the connection chime with its vibration,
    /// the rush of air as the bin empties with its own, then Home again once
    /// the tick has been seen. The bin and the tick are drawn from the
    /// world's time since docking. The reward is already saved by now, so
    /// closing the app here loses nothing. A parked robot gets the chime alone.
    private func finishDocking() async {
        let isParked = world.isParked
        do {
            try await Task.sleep(for: .seconds(DockingHold.chimeStart))
            GameAudio.shared.playConnection()
            GameHaptics.shared.play(.connected)
            if isParked { return }
            try await Task.sleep(for: .seconds(DockingHold.emptyingStart - DockingHold.chimeStart))
            GameAudio.shared.playEmptying()
            GameHaptics.shared.play(.binEmptying)
            try await Task.sleep(for: .seconds(DockingHold.homeAgainStart - DockingHold.emptyingStart))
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

    /// Moves the robot on once for each frame the screen shows, by however
    /// long really passed, until the clean ends and this task is cancelled.
    /// Time spent paused is passed over, never made up afterwards.
    private func runWorld() async {
        let frames = FrameLink { dt in pause.tick(world, dt: dt) }
        frames.start()
        defer { frames.stop() }
        // The link does the work; this only waits to be cancelled, which ends
        // a sleep at once.
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(3600))
        }
    }
}

/// Calls back once for each frame the screen shows, in step with it, with the
/// time since the last one.
final class FrameLink: NSObject {
    private let onFrame: (TimeInterval) -> Void
    private var link: CADisplayLink?
    /// When the last frame was, by the screen's own time and by a clock that
    /// keeps counting while the phone is asleep.
    private var lastShown: CFTimeInterval = 0
    private var lastInstant = ContinuousClock.now

    init(onFrame: @escaping (TimeInterval) -> Void) {
        self.onFrame = onFrame
    }

    func start() {
        guard link == nil else { return }
        lastShown = CACurrentMediaTime()
        lastInstant = .now
        let link = CADisplayLink(target: self, selector: #selector(frameShown))
        // The common modes, so a thumb on the screen does not hold it up.
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// Ends the callbacks. The display link holds on to this object until then.
    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func frameShown(_ link: CADisplayLink) {
        let now = ContinuousClock.now
        let onClock = (now - lastInstant) / .seconds(1)
        let onScreen = link.timestamp - lastShown
        lastInstant = now
        lastShown = link.timestamp
        onFrame(Self.elapsed(onScreen: onScreen, onClock: onClock))
    }

    /// How long a frame lasted. The screen's time is even from frame to frame,
    /// but it stands still while the phone is asleep, so time away is taken
    /// from the clock and `HomeWorld.longestTick` can tell it from a slow frame.
    static func elapsed(onScreen: TimeInterval, onClock: TimeInterval) -> TimeInterval {
        onClock > HomeWorld.longestTick ? onClock : onScreen
    }
}

private extension View {
    /// Leaves a paused clean in sight but out of reach, of touches and of
    /// VoiceOver alike.
    func heldStill(_ isPaused: Bool) -> some View {
        allowsHitTesting(!isPaused)
            .accessibilityHidden(isPaused)
    }
}

#Preview(traits: .landscapeLeft) {
    ContentView()
}
