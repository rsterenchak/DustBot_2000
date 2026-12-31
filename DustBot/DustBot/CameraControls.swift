//
//  CameraControls.swift
//  DustBot
//

import Observation
import SwiftUI

/// The maths of the Camera view's thumb stick, kept apart from the drawing so
/// it can be checked without a screen.
///
/// The stick steers like a steering wheel. Only its direction counts: straight
/// up drives straight on, left and right are full turns, a diagonal turns more
/// gently, and a stick pointing backward is a full turn toward the side it
/// leans. How far it is pushed never matters beyond the dead zone.
enum ThumbStick {
    /// The width of the frosted ring.
    static let ringDiameter: CGFloat = 128
    /// The width of the knob that rides inside it.
    static let knobDiameter: CGFloat = 64
    /// How far the ring sits in from the left of the screen's safe area.
    static let leadingInset = CleanButtonsLayout.margin + 12
    /// How far the knob's centre can travel from the ring's centre.
    static var travel: CGFloat { (ringDiameter - knobDiameter) / 2 }

    /// The turn for a knob at `offset` from the ring's centre, in screen
    /// points with y down: −1 full left through 0 straight on to +1 full
    /// right. A knob within the dead zone of the centre gives 0.
    static func turn(for offset: CGSize, travel: CGFloat = travel) -> Double {
        let x = Double(offset.width)
        let y = Double(offset.height)
        guard travel > 0, (x * x + y * y).squareRoot() > HomeWorld.stickDeadZone * Double(travel) else { return 0 }
        // The stick's angle from straight up, positive to the right.
        let fromUp = atan2(x, -y)
        return min(max(fromUp / (Double.pi / 2), -1), 1)
    }

    /// Where the knob sits for a finger at `touch` from the ring's centre:
    /// toward the finger, held inside the ring.
    static func knobOffset(for touch: CGSize, travel: CGFloat = travel) -> CGSize {
        let length = (touch.width * touch.width + touch.height * touch.height).squareRoot()
        guard length > travel, length > 0 else { return touch }
        let scale = travel / length
        return CGSize(width: touch.width * scale, height: touch.height * scale)
    }
}

/// Whether the clean is paused, and the only way time passes in it.
///
/// Every tick of a clean goes through here. While it is paused the world is
/// not ticked at all, so the robot, the mess in flight, the wait for the hint
/// and the celebration all hold still, and carrying on picks up exactly where
/// they were.
@Observable
final class CleanPause {
    private(set) var isPaused = false

    /// Pauses the clean of `world` and lets go of the stick, so a thumb lifted
    /// while it is paused cannot leave the robot turning. Returns whether this
    /// press did so: false when already paused or once the robot has docked
    /// with no mess left, when the clean is over. A parked robot's clean is
    /// still going on, so it can be paused.
    @discardableResult
    func pause(_ world: HomeWorld) -> Bool {
        guard !isPaused, !world.isOffDuty else { return false }
        world.letGo()
        isPaused = true
        return true
    }

    /// Ends the pause, whether to carry on or to leave the clean. Returns
    /// whether this press did so: false when nothing was paused, so a second
    /// tap on either button does nothing.
    @discardableResult
    func end() -> Bool {
        guard isPaused else { return false }
        isPaused = false
        return true
    }

    /// Moves `world` on by `dt` seconds, or not at all while paused.
    func tick(_ world: HomeWorld, dt: TimeInterval) {
        guard !isPaused else { return }
        world.tick(dt: dt)
    }
}

/// The player's hold on the thumb stick: where the knob sits, and the only way
/// the stick steers the robot or lets go of it.
///
/// A touch can end without being lifted: a second finger or Control Centre
/// cancels it, and opening the Map takes the stick away from under it. Each of
/// those must release the stick, or the robot goes on turning with no finger
/// there. Releasing twice does no harm, so every one of them simply does it.
///
/// The home and auto clean buttons take the robot over from a thumb still on
/// the stick. That touch has given way: it steers nothing more until it ends,
/// or its next tiny movement would undo the press.
@Observable
final class StickHold {
    /// Where the knob sits from the ring's centre.
    private(set) var knob: CGSize = .zero
    /// Whether a finger is holding the knob.
    private(set) var isHeld = false
    /// Whether a touch is on the stick, steering or not. It outlasts a pause
    /// and a release: only the end of the touch clears it.
    private var isTouchDown = false
    /// Whether the touch on the stick has given way to a button.
    private var hasGivenWay = false

    /// A finger is at `touch` from the ring's centre: the knob goes toward it
    /// and the robot turns that way. Does nothing while the clean is paused,
    /// or once this touch has given way to a button.
    func hold(at touch: CGSize, in world: HomeWorld, pause: CleanPause) {
        isTouchDown = true
        guard !hasGivenWay, !pause.isPaused else { return }
        isHeld = true
        knob = ThumbStick.knobOffset(for: touch)
        world.turn(ThumbStick.turn(for: knob))
    }

    /// Lets go of the stick: the knob goes back to the middle and the robot
    /// drives straight on. The touch itself may still be down, as in a pause.
    func release(in world: HomeWorld) {
        isHeld = false
        knob = .zero
        world.letGo()
    }

    /// The touch is over, however it ended: the stick is released, and the
    /// next touch steers whether or not this one had given way.
    func endTouch(in world: HomeWorld) {
        isTouchDown = false
        hasGivenWay = false
        release(in: world)
    }

    /// A button is taking the robot over: a touch on the stick lets go of it
    /// and steers nothing more until it ends. With no touch there it does
    /// nothing.
    func giveWay(in world: HomeWorld) {
        guard isTouchDown else { return }
        hasGivenWay = true
        release(in: world)
    }

    /// Opens the Map with `showMap`, letting go of the stick first.
    func openMap(in world: HomeWorld, showMap: () -> Void) {
        release(in: world)
        showMap()
    }
}

/// Where the pause button, the home button and the auto clean button sit at
/// the top left of the Camera view and the Map view, measured from the row's
/// own corner: the pause button first, the auto clean button right beside it
/// in the Camera view only, and the home button last. All are level, and the
/// home button is far enough off that its widest pulse ring stays clear of the
/// button before it. Each keeps its place while another is away.
struct CleanButtonsLayout: Equatable {
    /// How far the row sits from the screen's edges.
    static let margin: CGFloat = 20
    /// The pause button's width, which is also its touch area.
    static let pauseDiameter: CGFloat = 44
    /// The auto clean button's width, which is also its touch area.
    static let autoDiameter: CGFloat = 44
    /// The space left between the widest ring and the button before it.
    private static let ringGap: CGFloat = 2
    /// The space left between the pause button and the auto clean button.
    private static let autoGap: CGFloat = 10

    static let camera = CleanButtonsLayout(homeDiameter: 60, hasAutoButton: true)
    static let map = CleanButtonsLayout(homeDiameter: 64, hasAutoButton: false)

    let homeDiameter: CGFloat
    let hasAutoButton: Bool

    var pauseFrame: CGRect {
        CGRect(x: 0, y: (homeDiameter - Self.pauseDiameter) / 2, width: Self.pauseDiameter, height: Self.pauseDiameter)
    }

    var homeFrame: CGRect {
        CGRect(x: (autoFrame ?? pauseFrame).maxX + Self.ringGap + ringReach, y: 0,
               width: homeDiameter, height: homeDiameter)
    }

    /// The home button's pulse ring at its widest.
    var widestRingFrame: CGRect { homeFrame.insetBy(dx: -ringReach, dy: -ringReach) }

    /// The auto clean button's place, or nil in a view without one.
    var autoFrame: CGRect? {
        guard hasAutoButton else { return nil }
        return CGRect(x: pauseFrame.maxX + Self.autoGap, y: (homeDiameter - Self.autoDiameter) / 2,
                      width: Self.autoDiameter, height: Self.autoDiameter)
    }

    /// The room the buttons take up, rings aside.
    var size: CGSize { CGSize(width: homeFrame.maxX, height: homeDiameter) }

    /// How far past the home button's edge its rings spread.
    private var ringReach: CGFloat { homeDiameter * (HomeButtonPulse.maxScale - 1) / 2 }
}

/// The pause button, the auto clean button where `layout` has a place for it
/// and mess is left, and the view's own `home` button. The home button is away
/// while the robot is parked and pops in again as it leaves; all are gone once
/// it has docked with no mess left.
struct CleanButtons<Home: View>: View {
    let world: HomeWorld
    let layout: CleanButtonsLayout
    /// Called as the auto clean button is pressed, before the press counts.
    var beforeAutoClean: () -> Void = {}
    let onPause: () -> Void
    @ViewBuilder let home: Home

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let pauseFrame = layout.pauseFrame
        let homeFrame = layout.homeFrame
        ZStack(alignment: .topLeading) {
            ZStack {
                if !world.isOffDuty {
                    pauseButton.transition(.opacity)
                }
            }
            .frame(width: pauseFrame.width, height: pauseFrame.height)
            .offset(x: pauseFrame.minX, y: pauseFrame.minY)
            .animation(.easeOut(duration: 0.2), value: world.isOffDuty)

            if let autoFrame = layout.autoFrame {
                ZStack {
                    if world.isAutoButtonShowing {
                        AutoCleanButton(world: world, beforePress: beforeAutoClean).transition(.opacity)
                    }
                }
                .frame(width: autoFrame.width, height: autoFrame.height)
                .offset(x: autoFrame.minX, y: autoFrame.minY)
                .animation(.easeOut(duration: 0.2), value: world.isAutoButtonShowing)
            }

            ZStack {
                if world.isHomeButtonShowing {
                    home.transition(reduceMotion ? .opacity : .scale(scale: 0.3).combined(with: .opacity))
                }
            }
            .frame(width: homeFrame.width, height: homeFrame.height)
            .offset(x: homeFrame.minX, y: homeFrame.minY)
            .animation(.spring(response: 0.35, dampingFraction: 0.6), value: world.isHomeButtonShowing)
        }
        .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
    }

    private var pauseButton: some View {
        Button(action: onPause) {
            Image(systemName: "pause.fill")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Color(hex: 0x2A2F36))
                .frame(width: CleanButtonsLayout.pauseDiameter, height: CleanButtonsLayout.pauseDiameter)
                .background { FrostedCircle() }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Pause")
    }
}

/// Turns auto clean on and off: a round frosted button with a play picture,
/// filled teal while the robot drives itself. No text; it has a spoken label
/// only.
private struct AutoCleanButton: View {
    let world: HomeWorld
    let beforePress: () -> Void

    var body: some View {
        let isOn = world.isAutoCleaning
        let diameter = CleanButtonsLayout.autoDiameter
        Button {
            beforePress()
            world.setAutoCleaning(!isOn)
        } label: {
            Image(systemName: "play.fill")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Color(hex: 0x2A2F36))
                // A triangle looks centred a little right of its box's middle.
                .offset(x: diameter * 0.03)
                .frame(width: diameter, height: diameter)
                .background {
                    FrostedCircle()
                        .overlay(Circle().fill(Color.accentTeal).opacity(isOn ? 1 : 0))
                        .animation(.easeOut(duration: 0.15), value: isOn)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Clean by itself")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The frosted face of the pause button, of the auto clean button, of the pause
/// screen's two buttons and of the finished clean's tick.
private struct FrostedCircle: View {
    var body: some View {
        Circle()
            .fill(.ultraThinMaterial)
            .overlay(Circle().fill(.white.opacity(0.78)))
            .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1))
            .shadow(color: .black.opacity(0.28), radius: 14, y: 4)
    }
}

/// Where the pause screen's two buttons sit for a screen size: side by side in
/// the middle, each as wide as the Dock's start button.
struct PauseLayout: Equatable {
    let carryOnFrame: CGRect
    let backToDockFrame: CGRect

    init(size: CGSize) {
        let diameter = DockLayout.startDiameter(height: size.height)
        let gap = diameter * 0.4
        let top = (size.height - diameter) / 2
        carryOnFrame = CGRect(x: size.width / 2 - gap / 2 - diameter, y: top, width: diameter, height: diameter)
        backToDockFrame = CGRect(x: size.width / 2 + gap / 2, y: top, width: diameter, height: diameter)
    }
}

/// The pause screen, laid over the Camera view or the Map view: a soft dark
/// veil the clean still shows through, and two large picture buttons. The left
/// one, a play triangle in a teal ring, carries on; the right one, the robot on
/// its dock, leaves the clean. A tap anywhere else lands on the veil and does
/// nothing. No text.
struct PauseScreen: View {
    let model: RobotModel
    let colour: RobotColour
    let onCarryOn: () -> Void
    let onBackToDock: () -> Void

    var body: some View {
        ZStack {
            Color(hex: 0x1E2227).opacity(0.5)
                .ignoresSafeArea()
                .accessibilityHidden(true)

            GeometryReader { geometry in
                let layout = PauseLayout(size: geometry.size)
                carryOnButton(size: layout.carryOnFrame.width)
                    .position(x: layout.carryOnFrame.midX, y: layout.carryOnFrame.midY)
                backToDockButton(size: layout.backToDockFrame.width)
                    .position(x: layout.backToDockFrame.midX, y: layout.backToDockFrame.midY)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    private func carryOnButton(size: CGFloat) -> some View {
        Button(action: onCarryOn) {
            Image(systemName: "play.fill")
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(Color(hex: 0x2A2F36))
                // A triangle looks centred a little right of its box's middle.
                .offset(x: size * 0.03)
                .frame(width: size, height: size)
                .background { FrostedCircle() }
                .overlay(Circle().strokeBorder(Color.accentTeal, lineWidth: 6))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Carry on cleaning")
    }

    private func backToDockButton(size: CGFloat) -> some View {
        let robot = size * 0.5
        return Button(action: onBackToDock) {
            // The Dock's own picture, small: the robot against its dock,
            // facing the open floor.
            HStack(spacing: -robot * 0.06) {
                DockArt()
                    .frame(width: robot * 0.3, height: robot * 1.1)
                Canvas { context, canvasSize in
                    context.scaleBy(x: canvasSize.width / 300, y: canvasSize.height / 300)
                    RobotTopArt.draw(model.bodyShape, colour: colour, glowing: false, in: context)
                }
                .frame(width: robot, height: robot)
                .rotationEffect(.degrees(90))
                .shadow(color: .black.opacity(0.22), radius: 4, y: 3)
                .offset(x: -RobotTopArt.dockShift(model.bodyShape, side: robot))
                .zIndex(1)
            }
            .frame(width: size, height: size)
            .background { FrostedCircle() }
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Back to the dock")
    }
}

/// The controls laid over the Camera view, as in docs/mockups/camera-view.html:
/// the pause, auto clean and home buttons top left, the mini map top right, the
/// thumb stick bottom left and the robot's own bumper along the bottom edge,
/// which slides away while auto clean shows the robot from behind. Once no
/// mess is left the auto clean button goes and the home button glows teal as a
/// hint. No text; each control has a spoken label only.
struct CameraControls: View {
    let world: HomeWorld
    let pause: CleanPause
    let colour: RobotColour
    let onPause: () -> Void
    let onShowMap: () -> Void

    @State private var stick = StickHold()

    var body: some View {
        ZStack {
            CameraBumper(world: world, colour: colour)
                .ignoresSafeArea()

            VStack(alignment: .leading) {
                HStack(alignment: .top) {
                    CleanButtons(world: world, layout: .camera, beforeAutoClean: { stick.giveWay(in: world) },
                                 onPause: onPause) { homeButton }
                    Spacer()
                    MiniMap(world: world) { stick.openMap(in: world, showMap: onShowMap) }
                }
                Spacer()
                ThumbStickControl(world: world, pause: pause, stick: stick)
                    .padding(.leading, ThumbStick.leadingInset - CleanButtonsLayout.margin)
            }
            .padding(CleanButtonsLayout.margin)
        }
    }

    private var homeButton: some View {
        Button {
            stick.giveWay(in: world)
            HomeButton.press(in: world)
        } label: {
            Image(systemName: "house")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(Color(hex: 0x2A2F36))
                .frame(width: CleanButtonsLayout.camera.homeDiameter, height: CleanButtonsLayout.camera.homeDiameter)
                .background {
                    Circle()
                        .fill(.ultraThinMaterial)
                        .overlay(Circle().fill(.white.opacity(0.78)))
                        .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1))
                        .shadow(color: .black.opacity(0.28), radius: 14, y: 4)
                }
                .homeHintGlow(world.isAllClean, pulsing: world.isShowingWayHome)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Send the robot home to its dock")
    }
}

/// What a press of the home button does, the same in the Camera view and the
/// Map view.
enum HomeButton {
    /// Sends the robot home, heard and felt when that starts a trip. A press
    /// that starts nothing is silent.
    @MainActor
    static func press(in world: HomeWorld) {
        guard world.pressHome() else { return }
        GameAudio.shared.playHeadingHome()
        GameHaptics.shared.play(.headingHome)
    }
}

extension View {
    /// The teal hint glow on a round home button: a tinted face, a teal ring
    /// and a soft teal halo, shown while `isOn`. While `isPulsing` two teal
    /// rings also spread out from the button's edge and fade, keeping time
    /// with the dock's pulse; with Reduce Motion on they stay away and the
    /// still ring is all that shows.
    func homeHintGlow(_ isOn: Bool, pulsing isPulsing: Bool = false) -> some View {
        modifier(HomeHintGlow(isOn: isOn, isPulsing: isPulsing))
    }
}

private struct HomeHintGlow: ViewModifier {
    let isOn: Bool
    let isPulsing: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let spreading = isOn && isPulsing && !reduceMotion
        content
            .overlay {
                if isOn {
                    Circle()
                        .fill(Color.accentTeal.opacity(0.25))
                        .overlay(Circle().strokeBorder(Color.accentTeal, lineWidth: 4))
                        .shadow(color: Color.accentTeal.opacity(0.8), radius: 12)
                        .allowsHitTesting(false)
                }
            }
            .overlay {
                if spreading {
                    TimelineView(.animation) { timeline in
                        let progress = MessPulse.progress(at: timeline.date)
                        ZStack {
                            ForEach(0..<HomeButtonPulse.ringCount, id: \.self) { ring in
                                let ringProgress = HomeButtonPulse.progress(ofRing: ring, at: progress)
                                Circle()
                                    .strokeBorder(Color.accentTeal, lineWidth: 3)
                                    .scaleEffect(HomeButtonPulse.scale(at: ringProgress))
                                    .opacity(HomeButtonPulse.opacity(at: ringProgress))
                            }
                        }
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .animation(.easeOut(duration: 0.3), value: isOn)
    }
}

/// The two teal rings that spread from the home button while the way home is
/// shown. Each starts at the button's edge fully seen and grows to
/// `maxScale` times its width as it fades away, over one `MessPulse.period`;
/// the second runs half a pulse behind the first.
enum HomeButtonPulse {
    /// How many rings spread at once.
    static let ringCount = 2
    /// How wide a ring has grown by the end of its pulse, as a share of the
    /// button's width.
    static let maxScale = 1.7

    /// How far through its own pulse ring `ring` is when the pulse is at
    /// `progress`, from 0 to 1. Each ring after the first is a further share
    /// of a pulse behind.
    static func progress(ofRing ring: Int, at progress: Double) -> Double {
        let behind = progress - Double(ring) / Double(ringCount)
        let wrapped = behind.truncatingRemainder(dividingBy: 1)
        return wrapped < 0 ? wrapped + 1 : wrapped
    }

    /// How large a ring is at `progress` through its pulse.
    static func scale(at progress: Double) -> Double {
        1 + (maxScale - 1) * progress
    }

    /// How strongly a ring shows at `progress` through its pulse.
    static func opacity(at progress: Double) -> Double {
        1 - progress
    }
}

/// The teal ring that pulses around leftover mess while the hint shows: it
/// grows from the mess and fades as it goes, over and over.
enum MessPulse {
    /// How long one pulse takes, in seconds.
    static let period = 1.2

    /// How far through its pulse the ring is at `time`, from 0 to 1.
    static func progress(at time: Date) -> Double {
        let seconds = time.timeIntervalSinceReferenceDate
        return (seconds.truncatingRemainder(dividingBy: period)) / period
    }
}

/// The frosted ring and its knob. Touching anywhere in the ring pulls the
/// knob toward the finger and turns the robot; letting go springs the knob
/// back and the robot drives straight on, and so does a touch that is cancelled
/// or a stick that leaves the screen. While the clean is paused the knob rests
/// in the middle and a thumb still on it steers nothing, and after a press of
/// the home or auto clean button it does so until it is lifted.
private struct ThumbStickControl: View {
    let world: HomeWorld
    let pause: CleanPause
    let stick: StickHold

    /// Whether a touch is on the stick. SwiftUI puts this back when the touch
    /// is cancelled as well as when it is lifted; `onEnded` is only called for
    /// a lift.
    @GestureState private var isTouched = false

    var body: some View {
        let ring = ThumbStick.ringDiameter
        ZStack {
            Circle()
                .fill(.white.opacity(0.3))
                .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 2))
            Circle()
                .fill(RadialGradient(
                    colors: [.white, Color(hex: 0xD2D6DB)],
                    center: UnitPoint(x: 0.35, y: 0.3),
                    startRadius: 0,
                    endRadius: ThumbStick.knobDiameter * 0.8
                ))
                .frame(width: ThumbStick.knobDiameter, height: ThumbStick.knobDiameter)
                .shadow(color: .black.opacity(0.4), radius: 7, y: 6)
                .offset(stick.knob)
                // Springs back when let go, but keeps right under a finger.
                .animation(stick.isHeld ? nil : .spring(response: 0.25, dampingFraction: 0.6), value: stick.knob)
        }
        .frame(width: ring, height: ring)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .updating($isTouched) { _, touched, _ in touched = true }
                .onChanged { drag in
                    let touch = CGSize(width: drag.location.x - ring / 2, height: drag.location.y - ring / 2)
                    stick.hold(at: touch, in: world, pause: pause)
                }
                .onEnded { _ in stick.endTouch(in: world) }
        )
        .onChange(of: isTouched) { _, touched in
            if !touched { stick.endTouch(in: world) }
        }
        .onChange(of: pause.isPaused) { _, paused in
            if paused { stick.release(in: world) }
        }
        .onDisappear { stick.endTouch(in: world) }
        .accessibilityElement()
        .accessibilityLabel("Steering stick")
    }
}

/// A small frosted card with the home from above: its outline and inner
/// walls, closed rooms in flat grey behind their oak doors, the cleaned floor
/// in teal, each mess left as a small dark dot, a sticky spill as a honey
/// puddle and its prints as small honey marks, and the robot as a dot with
/// its heading. While the hint shows, a teal ring pulses around each mess
/// left. Once no mess is left the reward parcel waits beside the dock in a
/// teal ring, and while the way home is shown a teal ring pulses around the
/// dock in time with the home button. It is placed with the same `MapLayout` the Map view uses, so the
/// robot sits where it does there and faces the same way. Tapping it opens
/// the Map view.
private struct MiniMap: View {
    let world: HomeWorld
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Read here, in the body, so the card redraws as the robot moves.
        let robot = world.robotPosition
        let heading = world.heading
        let cleaned = world.cleanedRuns
        let messes = world.restingMesses
        let pickUps = world.pickUpFlights
        let hint = world.isHintShowing
        let plan = world.plan
        let parcel = world.parcelSpot
        let parcelScale = world.parcelScale
        let wayHome = world.isShowingWayHome
        let trail = world.trailHome
        let still = reduceMotion

        Button(action: action) {
            TimelineView(.animation(paused: !hint && !(wayHome && !still))) { timeline in
                let pulse = hint ? MessPulse.progress(at: timeline.date) : nil
                let dockPulse = wayHome ? DockPulse.progress(at: timeline.date, still: still) : nil
                Canvas { context, size in
                    let layout = MapLayout(planSize: plan.size, fitting: CGRect(origin: .zero, size: size).insetBy(dx: 4, dy: 4))
                    MiniMapArt.draw(plan: plan, cleaned: cleaned, messes: messes, pickUps: pickUps, pulse: pulse,
                                    dockPulse: dockPulse, trail: trail,
                                    parcel: parcel, parcelScale: parcelScale,
                                    robot: robot, heading: heading, layout: layout, in: context)
                }
            }
            .frame(width: 124, height: 80)
            .padding(8)
            .background {
                RoundedRectangle(cornerRadius: 18)
                    .fill(.ultraThinMaterial)
                    .overlay(RoundedRectangle(cornerRadius: 18).fill(.white.opacity(0.78)))
                    .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.9), lineWidth: 1))
                    .shadow(color: .black.opacity(0.28), radius: 14, y: 4)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open the map view")
    }
}

/// Draws the mini map in screen points, so its lines keep their weight
/// however small the home is scaled.
private enum MiniMapArt {
    private static let ink = Color(hex: 0x2A2F36)

    /// Draws the card. `pulse` is how far through its pulse the hint ring
    /// is, or nil when the hint is not showing, and `dockPulse` the same for
    /// the ring around the dock while the way home is shown. `trail` is the
    /// dots leading to the dock, empty unless the way home is shown.
    static func draw(plan: FloorPlan, cleaned: [CleanedRun], messes: [Mess], pickUps: [PickUpFlight],
                     pulse: Double?, dockPulse: Double?, trail: [HomePoint], parcel: HomePoint?, parcelScale: Double,
                     robot: HomePoint, heading: Double, layout: MapLayout, in context: GraphicsContext) {
        let home = layout.homeFrame
        context.fill(Path(roundedRect: home, cornerRadius: 4), with: .color(Color(hex: 0xF2F3F5)))
        for room in plan.closedRooms {
            let corner = layout.screenPoint(for: HomePoint(x: room.frame.minX, y: room.frame.minY))
            let size = CGSize(width: room.frame.width * layout.scale, height: room.frame.height * layout.scale)
            context.fill(Path(CGRect(origin: corner, size: size)), with: .color(ClosedRoomArt.floor))
        }

        var band = Path()
        for run in cleaned {
            let frame = run.frame
            let corner = layout.screenPoint(for: HomePoint(x: frame.minX, y: frame.minY))
            band.addRect(CGRect(x: corner.x, y: corner.y,
                                width: frame.width * layout.scale, height: frame.height * layout.scale))
        }
        var floor = context
        floor.clip(to: Path(home))
        floor.fill(band, with: .color(Color(hex: 0x7FD6CC)))

        var walls = Path()
        for wall in plan.walls {
            walls.move(to: layout.screenPoint(for: wall.start))
            walls.addLine(to: layout.screenPoint(for: wall.end))
        }
        context.stroke(walls, with: .color(ink), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        for doorway in plan.closedDoorways {
            ClosedRoomArt.drawDoor(from: layout.screenPoint(for: doorway.span.start),
                                   to: layout.screenPoint(for: doorway.span.end), width: 2.5,
                                   of: plan.place, in: context)
        }
        context.stroke(Path(roundedRect: home, cornerRadius: 4), with: .color(ink), lineWidth: 3)

        var crumbs = Path()
        var prints = Path()
        var rings = Path()
        /// Adds a mess at `position`, `size` of its full size. A puddle is
        /// drawn at once, so it lies under the crumbs and prints.
        func add(_ mess: Mess, at position: HomePoint, size: Double) {
            let spot = layout.screenPoint(for: position)
            let radius = 1.5 * size
            let mark = CGRect(x: spot.x - radius, y: spot.y - radius, width: 2 * radius, height: 2 * radius)
            switch mess.kind {
            case .crumb: crumbs.addEllipse(in: mark)
            case .spill(let radius):
                SpillArt.drawPuddle(centre: position, radius: radius, size: size, layout: layout, in: context)
            case .wheelPrint: prints.addRect(mark)
            }
        }
        for mess in messes {
            add(mess, at: mess.position, size: 1)
            if let pulse {
                let spot = layout.screenPoint(for: mess.position)
                let radius = HintRing.miniMapRadius(around: mess, at: pulse, scale: layout.scale)
                rings.addEllipse(in: CGRect(x: spot.x - radius, y: spot.y - radius, width: 2 * radius, height: 2 * radius))
            }
        }
        // Caught crumbs and prints slide into the robot, shrinking as they
        // go, and a cleaned spill shrinks where it lies.
        for pickUp in pickUps where pickUp.scale > 0 {
            add(pickUp.mess, at: pickUp.position, size: pickUp.scale)
        }
        context.fill(prints, with: .color(SpillArt.colour))
        context.fill(crumbs, with: .color(ink))
        if let pulse {
            context.stroke(rings, with: .color(Color.accentTeal.opacity(1 - pulse)), lineWidth: 1.5)
        }

        context.fill(TrailDots.path(for: trail.map(layout.screenPoint(for:)), radius: TrailDots.miniMapRadius),
                     with: .color(Color.accentTeal.opacity(TrailDots.opacity)))

        let dock = layout.screenPoint(for: plan.dockPosition)
        context.fill(Path(roundedRect: CGRect(x: dock.x - 6, y: dock.y - 4, width: 8, height: 8), cornerRadius: 2),
                     with: .color(ink))
        if let dockPulse {
            let radius = DockPulse.miniMapRadius(at: dockPulse)
            let centre = CGPoint(x: dock.x - 2, y: dock.y)
            context.stroke(Path(ellipseIn: CGRect(x: centre.x - radius, y: centre.y - radius,
                                                  width: 2 * radius, height: 2 * radius)),
                           with: .color(Color.accentTeal.opacity(DockPulse.opacity(at: dockPulse))), lineWidth: 1.5)
        }
        if let parcel {
            ParcelMarkArt.draw(at: layout.screenPoint(for: parcel), side: 7 * parcelScale, lineWidth: 1.5, in: context)
        }

        let centre = layout.screenPoint(for: robot)
        let ahead = HomePoint(angle: heading)
        var nose = Path()
        nose.move(to: centre)
        nose.addLine(to: CGPoint(x: centre.x + ahead.x * 11, y: centre.y + ahead.y * 11))
        context.stroke(nose, with: .color(ink), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        let dot = Path(ellipseIn: CGRect(x: centre.x - 6, y: centre.y - 6, width: 12, height: 12))
        context.fill(dot, with: .color(.accentTeal))
        context.stroke(dot, with: .color(ink), lineWidth: 2)
    }
}

/// Where the robot's bumper and what is on it sit in the Camera view, for the
/// size of the whole screen.
struct CameraBumperLayout: Equatable {
    /// How far the bumper rises from the bottom of the screen.
    static let rise: CGFloat = 46
    /// How far down the bumper slides, with all that is on it, to be out of
    /// sight while the robot is seen from behind.
    static let slide = rise + 4
    /// How tall the dust bin's window is.
    static let binWindowHeight: CGFloat = 24
    /// The width of the teal light.
    static let lightDiameter: CGFloat = 8
    /// How far the splashes stay from the bottom of the screen, and from the
    /// window beside them.
    private static let splashMargin: CGFloat = 3
    private static let splashGap: CGFloat = 6
    /// The splashes on each side of the window, from the window outward. `at`
    /// is where a splash's middle is and `width` how wide it is, as shares of
    /// the room between the window and the bumper's end; `height` and `lift`,
    /// how far it sits above the lowest it can, are shares of the band the
    /// splashes lie in. The two sides differ, so they look splashed on.
    private static let leftSplashes: [(at: CGFloat, width: CGFloat, height: CGFloat, lift: CGFloat)] = [
        (0.16, 0.30, 0.80, 0.10), (0.51, 0.24, 0.55, 0), (0.83, 0.32, 0.75, 0.05),
    ]
    private static let rightSplashes: [(at: CGFloat, width: CGFloat, height: CGFloat, lift: CGFloat)] = [
        (0.14, 0.24, 0.60, 0), (0.48, 0.34, 0.85, 0.15), (0.85, 0.24, 0.55, 0.05),
    ]

    /// The whole ellipse the bumper is the top of; the rest of it dips below
    /// the screen.
    let arc: CGRect
    /// The clear window of the dust bin, in the middle of the bumper.
    let binWindow: CGRect
    /// The teal light, just above the window.
    let light: CGRect
    /// The splashes sticky wheels throw up: a few along the bumper's lower
    /// edge on both sides of the window.
    let splashes: [CGRect]

    init(size: CGSize) {
        // As wide as in the mockup, but leaving the stick its corner.
        let width = max(0, min(500, size.width - 2 * 190))
        let midX = size.width / 2
        arc = CGRect(x: midX - width / 2, y: size.height - Self.rise, width: width, height: Self.rise * 4)

        let windowWidth = min(150, width * 0.3)
        binWindow = CGRect(x: midX - windowWidth / 2, y: size.height - 6 - Self.binWindowHeight,
                           width: windowWidth, height: Self.binWindowHeight)
        light = CGRect(x: midX - Self.lightDiameter / 2, y: binWindow.minY - 2 - Self.lightDiameter,
                       width: Self.lightDiameter, height: Self.lightDiameter)

        // The room for splashes ends where the top of their band meets the
        // bumper's curve, so every splash lies inside it.
        let band = min(20, width * 0.07)
        let floor = size.height - Self.splashMargin
        let inner = windowWidth / 2 + Self.splashGap
        let rise = arc.height > 0 ? (arc.midY - (floor - band)) / (arc.height / 2) : 1
        let outer = width / 2 * max(0, 1 - rise * rise).squareRoot()
        let room = max(0, outer - inner)
        func frames(_ splashes: [(at: CGFloat, width: CGFloat, height: CGFloat, lift: CGFloat)],
                    side: CGFloat) -> [CGRect] {
            splashes.map { splash in
                let size = CGSize(width: room * splash.width, height: band * splash.height)
                return CGRect(x: midX + side * (inner + room * splash.at) - size.width / 2,
                              y: floor - band * splash.lift - size.height, width: size.width, height: size.height)
            }
        }
        self.splashes = frames(Self.leftSplashes, side: -1) + frames(Self.rightSplashes, side: 1)
    }
}

/// A splash of a sticky spill on the robot's bumper: a lumpy blob with a drop
/// beside it, in the colours of the spill itself.
enum SplashArt {
    /// The round parts of a splash, as shares of its frame.
    private static let parts = [
        CGRect(x: 0.14, y: 0.12, width: 0.58, height: 0.76), CGRect(x: 0, y: 0.45, width: 0.38, height: 0.48),
        CGRect(x: 0.46, y: 0.42, width: 0.42, height: 0.58), CGRect(x: 0.82, y: 0.04, width: 0.18, height: 0.26),
    ]
    /// The lighter sheen on the blob, as a share of its frame.
    private static let sheen = CGRect(x: 0.26, y: 0.24, width: 0.26, height: 0.22)

    /// The splash's outline, filling `frame` and never leaving it.
    static func path(in frame: CGRect) -> Path {
        var path = Path()
        for part in parts { path.addEllipse(in: place(part, in: frame)) }
        return path
    }

    /// Draws a splash over each of `frames`, `strength` from 0, unseen, to 1.
    static func draw(in frames: [CGRect], strength: Double, in context: GraphicsContext) {
        guard strength > 0 else { return }
        var layer = context
        layer.opacity = min(strength, 1)
        for frame in frames {
            layer.fill(path(in: frame), with: .color(SpillArt.colour))
            layer.fill(Path(ellipseIn: place(sheen, in: frame)), with: .color(SpillArt.sheenColour))
        }
    }

    private static func place(_ share: CGRect, in frame: CGRect) -> CGRect {
        CGRect(x: frame.minX + frame.width * share.minX, y: frame.minY + frame.height * share.minY,
               width: frame.width * share.width, height: frame.height * share.height)
    }
}

/// The robot's dust bin seen through its clear window: a pale glassy face with
/// a thin dark edge, and behind it the crumbs caught so far. The heap's top is
/// uneven and there are no marks on the glass, so it reads as a part of the
/// robot and not as a gauge. The Camera view's bumper and the robot on the map
/// both draw it.
enum DustBinArt {
    /// The furthest the heap's top strays from its level, as a share of the
    /// window's height.
    static let maxUnevenness = 0.12

    /// How high the heap stands at `x` across the window when the bin is
    /// `fill` full, all from 0 to 1. The unevenness fades out toward both
    /// ends, so an empty bin shows no crumbs and a full one no gap, and the
    /// heap rises everywhere as the bin fills.
    static func heapHeight(at x: Double, fill: Double) -> Double {
        let fill = min(max(fill, 0), 1)
        let unevenness = maxUnevenness * min(1, 4 * min(fill, 1 - fill))
        // One broad mound in the middle with smaller lumps on it.
        let mound = 0.5 * cos(2 * .pi * (x - 0.5))
        let lumps = 0.3 * sin(2 * .pi * 3 * x + 0.8) + 0.2 * sin(2 * .pi * 7 * x)
        return min(max(fill + unevenness * (mound + lumps), 0), 1)
    }

    /// Draws the window over `frame` with the bin `fill` full.
    static func draw(fill: Double, in frame: CGRect, cornerRadius: CGFloat, edgeWidth: CGFloat,
                     in context: GraphicsContext) {
        guard frame.width > 0, frame.height > 0 else { return }
        let window = Path(roundedRect: frame, cornerRadius: cornerRadius)
        context.fill(window, with: .linearGradient(
            Gradient(colors: [Color(hex: 0xF7FAFC), Color(hex: 0xD3DCE3)]),
            startPoint: CGPoint(x: frame.midX, y: frame.minY), endPoint: CGPoint(x: frame.midX, y: frame.maxY)
        ))

        var glass = context
        glass.clip(to: window)
        if fill > 0 {
            glass.fill(heap(fill: fill, in: frame), with: .color(Color(hex: CameraScene.crumbHex)))
        }
        // Light catching the top of the glass, over the crumbs as well.
        glass.fill(Path(CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height * 0.3)),
                   with: .color(.white.opacity(0.3)))
        context.stroke(window, with: .color(Color(hex: 0x1E2227)), lineWidth: edgeWidth)
    }

    private static func heap(fill: Double, in frame: CGRect) -> Path {
        let steps = 48
        var path = Path()
        path.move(to: CGPoint(x: frame.minX, y: frame.maxY))
        for step in 0...steps {
            let x = Double(step) / Double(steps)
            path.addLine(to: CGPoint(x: frame.minX + frame.width * x,
                                     y: frame.maxY - frame.height * heapHeight(at: x, fill: fill)))
        }
        path.addLine(to: CGPoint(x: frame.maxX, y: frame.maxY))
        path.closeSubpath()
        return path
    }
}

/// The front of the robot's own bumper, seen from on top of it: a wide,
/// shallow arc in the robot's colour rising from the bottom edge, with the
/// clear window of its dust bin in the middle and a teal light above that.
/// While the wheels are sticky, splashes of the spill show either side of the
/// window and fade as the wheels run clean. It belongs to a clean the player
/// steers, so it slides off the bottom of the screen for the whole of auto
/// clean, whichever shot shows, in time with the view's glide, and back after;
/// with Reduce Motion on it goes and comes at once. Drawn flat over the scene;
/// it takes no touches.
private struct CameraBumper: View {
    let world: HomeWorld
    let colour: RobotColour

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isAway = world.isAutoCleaning
        // Read here, in the body, so the window redraws as the bin fills and
        // the splashes as the wheels run clean.
        let fill = world.binFill
        let stickiness = world.wheelStickiness
        GeometryReader { geometry in
            let shell = colour.shell
            let layout = CameraBumperLayout(size: geometry.size)
            let arc = layout.arc

            ZStack {
                Ellipse()
                    .fill(LinearGradient(colors: [shell.light, shell.dark],
                                         startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.3)))
                    .overlay(Ellipse().strokeBorder(.black.opacity(0.18), lineWidth: 2))
                    .frame(width: arc.width, height: arc.height)
                    .position(x: arc.midX, y: arc.midY)
                Canvas { context, _ in
                    SplashArt.draw(in: layout.splashes, strength: stickiness, in: context)
                    DustBinArt.draw(fill: fill, in: layout.binWindow, cornerRadius: 8, edgeWidth: 1.5, in: context)
                }
                Circle()
                    .fill(Color.accentTeal)
                    .frame(width: layout.light.width, height: layout.light.height)
                    .position(x: layout.light.midX, y: layout.light.midY)
            }
        }
        .offset(y: isAway ? CameraBumperLayout.slide : 0)
        .animation(reduceMotion ? nil : .easeInOut(duration: CameraScene.glideDuration), value: isAway)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The tick that says the clean is finished, laid over the Camera view or the
/// Map view once the dock has emptied the bin: a large teal tick in a round
/// frosted badge in the middle of the screen, drawn stroke by stroke, with
/// sparkles bursting from behind the badge as it completes. It stays until
/// Home again appears and takes no touches. With Reduce Motion on the tick
/// appears whole and there are no sparkles. No text; it has a spoken label
/// only.
struct AllCleanTick: View {
    let world: HomeWorld

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Read here, in the body, so the tick redraws as it is drawn.
        let elapsed = world.timeSinceDocked ?? 0
        let isShowing = DockingHold.isTickShowing(at: elapsed)
        GeometryReader { geometry in
            let size = geometry.size
            let diameter = TickLayout.badgeDiameter(in: size)
            ZStack {
                if TickBurst.isShowing(at: elapsed, reduceMotion: reduceMotion) {
                    sparkles(around: diameter, at: elapsed)
                }
                if isShowing {
                    badge(diameter: diameter, progress: DockingHold.tickProgress(at: elapsed, reduceMotion: reduceMotion))
                        .transition(reduceMotion ? .identity : .scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .frame(width: size.width, height: size.height)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isShowing)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private func badge(diameter: CGFloat, progress: Double) -> some View {
        TickLayout.path(diameter: diameter)
            .trim(from: 0, to: progress)
            .stroke(Color.accentTeal, style: StrokeStyle(lineWidth: diameter * TickLayout.lineWidth,
                                                         lineCap: .round, lineJoin: .round))
            .frame(width: diameter, height: diameter)
            .background { FrostedCircle() }
            .accessibilityElement()
            .accessibilityLabel("All clean")
            .accessibilityAddTraits(.isImage)
    }

    private func sparkles(around diameter: CGFloat, at elapsed: TimeInterval) -> some View {
        ZStack {
            ForEach(0..<TickBurst.count, id: \.self) { index in
                let side = diameter * TickBurst.size(of: index)
                let offset = TickBurst.offset(of: index, at: elapsed)
                SparkleGlyph(isTeal: false)
                    .frame(width: side, height: side)
                    .scaleEffect(SparkleGlyph.twinkle(at: elapsed, index: index))
                    .offset(x: diameter * offset.width, y: diameter * offset.height)
                    .opacity(TickBurst.opacity(at: elapsed))
            }
        }
        .accessibilityHidden(true)
    }
}

/// The shape of the tick inside its round badge: two strokes, short then long.
enum TickLayout {
    /// The badge's width as a share of the screen's shorter side.
    static let badgeShare: CGFloat = 0.42
    /// How thick the strokes are, as a share of the badge's width.
    static let lineWidth: CGFloat = 0.11
    /// Where the strokes start, turn and end, as shares of the badge's width
    /// from its top left corner.
    static let points = [CGPoint(x: 0.27, y: 0.53), CGPoint(x: 0.44, y: 0.69), CGPoint(x: 0.74, y: 0.35)]

    static func badgeDiameter(in size: CGSize) -> CGFloat {
        min(size.width, size.height) * badgeShare
    }

    /// The tick for a badge `diameter` across.
    static func path(diameter: CGFloat) -> Path {
        var path = Path()
        path.addLines(points.map { CGPoint(x: diameter * $0.x, y: diameter * $0.y) })
        return path
    }
}

/// The rules of the sparkles that burst out around the tick as it completes:
/// where each one is and how strongly it shows a given time after docking.
/// They fly out from behind the badge in every direction, slowing as they go,
/// and stay out until Home again appears. Places and sizes are shares of the
/// badge's width. With Reduce Motion on there are none.
enum TickBurst {
    static let count = 10
    /// How long the sparkles take to fly out, and to fade in.
    static let flight: TimeInterval = 0.35
    static let fadeIn: TimeInterval = 0.1
    /// How far from the badge's middle a sparkle starts, just inside the edge.
    static let startRadius = 0.42

    /// Whether the sparkles show `elapsed` seconds after docking.
    static func isShowing(at elapsed: TimeInterval, reduceMotion: Bool) -> Bool {
        !reduceMotion && elapsed >= DockingHold.tickEnd
    }

    /// How large sparkle `index` is: large and small by turns.
    static func size(of index: Int) -> CGFloat {
        index.isMultiple(of: 2) ? 0.2 : 0.13
    }

    /// Where sparkle `index` is from the badge's middle. The small ones fly
    /// further than the large ones between them.
    static func offset(of index: Int, at elapsed: TimeInterval) -> CGSize {
        let left = 1 - min(max((elapsed - DockingHold.tickEnd) / flight, 0), 1)
        let endRadius = index.isMultiple(of: 2) ? 0.7 : 0.88
        let radius = startRadius + (endRadius - startRadius) * (1 - left * left)
        let angle = 2 * Double.pi * (Double(index) + 0.5) / Double(count)
        return CGSize(width: radius * cos(angle), height: radius * sin(angle))
    }

    /// How strongly every sparkle shows, from 0 to 1.
    static func opacity(at elapsed: TimeInterval) -> Double {
        min(max((elapsed - DockingHold.tickEnd) / fadeIn, 0), 1)
    }
}

#Preview(traits: .landscapeLeft) {
    let world = HomeWorld()
    world.place(at: HomePoint(x: 150, y: 250), heading: -.pi / 3)
    return ZStack {
        Color(hex: 0xE6E3DE).ignoresSafeArea()
        CameraControls(world: world, pause: CleanPause(), colour: .white, onPause: {}, onShowMap: {})
    }
}

#Preview("Paused", traits: .landscapeLeft) {
    ZStack {
        Color(hex: 0xE6E3DE).ignoresSafeArea()
        PauseScreen(model: RobotCatalog.round, colour: .teal, onCarryOn: {}, onBackToDock: {})
    }
}
