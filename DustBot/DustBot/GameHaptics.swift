//
//  GameHaptics.swift
//  DustBot
//

import UIKit

/// The moments the player causes that the phone answers with a vibration.
/// Hints, glows and the idle entrance are not among them: nothing vibrates
/// by itself.
enum HapticMoment: CaseIterable, Equatable {
    /// A part clicked into its outline on the Build bench.
    case partSnap
    /// The start button on the Dock, as the motor revs up.
    case start
    /// One or more messes picked up in the same moment, with mess still left.
    case messCleaned
    /// The last mess picked up, with the tune.
    case lastMess
    /// The robot bumped into something it was not already running along.
    case bump
    /// The robot drove into a sticky spill, with the squelch.
    case spillEntered
    /// Sticky wheels laid a print, with its tick.
    case printLaid
    /// The home button sent the robot home, with its two notes.
    case headingHome
    /// The robot drove back onto its dock.
    case docking
    /// The robot connected to its dock, with the chime.
    case connected
    /// The dock started to suck the dust bin empty, with its rush of air.
    case binEmptying
    /// The parcel on Home again opened, with its pop.
    case parcelOpen
    /// The reward on Home again came down where it belongs, with the click.
    case rewardLands
    /// A colour dot or place tile on the Dock or something on the Shelf
    /// picked, or the Shelf's or one of the pause buttons pressed, with the
    /// click.
    case choicePicked
}

/// How a vibration feels: a single tap of one of the system's impact weights
/// at an intensity from 0 to 1, or the system's success pattern.
enum HapticStyle: Equatable {
    enum Weight: Equatable {
        case light, medium, heavy, soft, rigid
    }

    case impact(Weight, intensity: Double)
    case success

    /// The feel of each moment. Kept light, and different for the three that
    /// come often (snaps, pick-ups and bumps) so the hand can tell them apart.
    static func of(_ moment: HapticMoment) -> HapticStyle {
        switch moment {
        case .partSnap: .impact(.rigid, intensity: 0.7)
        case .start: .impact(.heavy, intensity: 1)
        case .messCleaned: .impact(.soft, intensity: 0.75)
        case .lastMess: .success
        case .bump: .impact(.soft, intensity: 0.4)
        case .spillEntered: .impact(.soft, intensity: 0.6)
        case .printLaid: .impact(.light, intensity: 0.3)
        case .headingHome: .impact(.medium, intensity: 0.8)
        case .docking: .impact(.medium, intensity: 1)
        case .connected: .success
        case .binEmptying: .impact(.medium, intensity: 0.9)
        case .parcelOpen: .impact(.heavy, intensity: 0.85)
        case .rewardLands: .impact(.rigid, intensity: 1)
        case .choicePicked: .impact(.light, intensity: 0.6)
        }
    }
}

/// Lets a bump through at most once every `minimumGap` seconds, so a robot
/// knocking about a corner taps the hand now and then rather than buzzing.
struct BumpLimiter: Equatable {
    static let minimumGap: TimeInterval = 0.4

    private var lastAllowed: TimeInterval?

    /// A bump happened at `time`, in seconds on any steady clock. Returns
    /// whether it may vibrate: only if none has in the last `minimumGap`.
    mutating func allow(at time: TimeInterval) -> Bool {
        if let lastAllowed, time - lastAllowed < Self.minimumGap { return false }
        lastAllowed = time
        return true
    }
}

/// The path every game vibration takes to the phone.
///
/// The system's feedback generators are made and prepared up front, and
/// prepared again after each use, so the first vibration after the app opens
/// is not late. On a device without haptics the generators do nothing and
/// nothing else changes.
@MainActor
final class GameHaptics {
    static let shared = GameHaptics()

    private let light = UIImpactFeedbackGenerator(style: .light)
    private let medium = UIImpactFeedbackGenerator(style: .medium)
    private let heavy = UIImpactFeedbackGenerator(style: .heavy)
    private let soft = UIImpactFeedbackGenerator(style: .soft)
    private let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private let notification = UINotificationFeedbackGenerator()
    private var bumps = BumpLimiter()

    /// Wakes every generator so the next vibration plays at once.
    func prepare() {
        for generator in [light, medium, heavy, soft, rigid] {
            generator.prepare()
        }
        notification.prepare()
    }

    /// Plays the vibration for `moment` now. Bumps go through the limiter.
    func play(_ moment: HapticMoment) {
        if moment == .bump, !bumps.allow(at: ProcessInfo.processInfo.systemUptime) { return }
        switch HapticStyle.of(moment) {
        case .impact(let weight, let intensity):
            let generator = generator(for: weight)
            generator.impactOccurred(intensity: intensity)
            generator.prepare()
        case .success:
            notification.notificationOccurred(.success)
            notification.prepare()
        }
    }

    private func generator(for weight: HapticStyle.Weight) -> UIImpactFeedbackGenerator {
        switch weight {
        case .light: light
        case .medium: medium
        case .heavy: heavy
        case .soft: soft
        case .rigid: rigid
        }
    }
}
