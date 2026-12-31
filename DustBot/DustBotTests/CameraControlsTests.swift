//
//  CameraControlsTests.swift
//  DustBotTests
//

import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import DustBot

struct CameraControlsTests {

    private let travel: CGFloat = 32

    private func turn(_ x: CGFloat, _ y: CGFloat) -> Double {
        ThumbStick.turn(for: CGSize(width: x, height: y), travel: travel)
    }

    // MARK: - Stick to turn

    @Test func straightUpDrivesStraightOn() {
        #expect(turn(0, -32) == 0)
    }

    @Test func leftIsAFullLeftTurn() {
        #expect(abs(turn(-32, 0) - (-1)) < 1e-9)
    }

    @Test func rightIsAFullRightTurn() {
        #expect(abs(turn(32, 0) - 1) < 1e-9)
    }

    @Test func upAndRightTurnsRightMoreGently() {
        let amount = turn(20, -20)
        #expect(amount > 0)
        #expect(amount < 1)
    }

    @Test func downAndLeftIsAFullLeftTurn() {
        #expect(turn(-20, 20) == -1)
    }

    @Test func downAndRightIsAFullRightTurn() {
        #expect(turn(20, 20) == 1)
    }

    @Test func aStickInsideTheDeadZoneDoesNotTurn() {
        #expect(turn(2, 0) == 0)
        #expect(turn(-1, 1) == 0)
        #expect(turn(0, 0) == 0)
    }

    @Test(arguments: [(CGFloat(1), CGFloat(-2)), (-3, -1), (2, 1), (-1, 3)])
    func onlyTheDirectionCountsNotHowFarItIsPushed(direction: (CGFloat, CGFloat)) {
        let near = turn(direction.0 * 4, direction.1 * 4)
        let far = turn(direction.0 * 10, direction.1 * 10)
        #expect(abs(near - far) < 1e-12)
    }

    // MARK: - The knob

    @Test func theKnobFollowsAFingerInsideTheRing() {
        let touch = CGSize(width: 10, height: -12)
        #expect(ThumbStick.knobOffset(for: touch, travel: travel) == touch)
    }

    @Test func theKnobStaysInsideTheRingWhenTheFingerGoesPastIt() {
        let knob = ThumbStick.knobOffset(for: CGSize(width: 60, height: -80), travel: travel)
        let length = (knob.width * knob.width + knob.height * knob.height).squareRoot()
        #expect(abs(length - travel) < 1e-9)
        // Still pointing the way the finger is.
        #expect(abs(knob.width / knob.height - 60.0 / -80.0) < 1e-9)
    }

    @Test func theKnobTravelsFromTheRingsCentreToItsEdge() {
        #expect(ThumbStick.travel == (ThumbStick.ringDiameter - ThumbStick.knobDiameter) / 2)
        #expect(ThumbStick.ringDiameter == 128)
        #expect(ThumbStick.knobDiameter == 64)
    }

    // MARK: - The home button's rings

    @Test func aRingStartsAtTheButtonsEdgeFullySeen() {
        #expect(HomeButtonPulse.scale(at: 0) == 1)
        #expect(HomeButtonPulse.opacity(at: 0) == 1)
    }

    @Test func aRingEndsAtOnePointSevenTimesTheButtonFullyFaded() {
        #expect(abs(HomeButtonPulse.scale(at: 1) - 1.7) < 1e-9)
        #expect(HomeButtonPulse.opacity(at: 1) == 0)
    }

    @Test func aRingGrowsAndFadesAsItGoes() {
        let steps = stride(from: 0.0, through: 1.0, by: 0.1).map { $0 }
        for (a, b) in zip(steps, steps.dropFirst()) {
            #expect(HomeButtonPulse.scale(at: b) > HomeButtonPulse.scale(at: a))
            #expect(HomeButtonPulse.opacity(at: b) < HomeButtonPulse.opacity(at: a))
        }
    }

    @Test(arguments: [0.0, 0.2, 0.5, 0.75, 0.99])
    func theSecondRingIsHalfAPulseBehindTheFirst(progress: Double) {
        #expect(HomeButtonPulse.ringCount == 2)
        let first = HomeButtonPulse.progress(ofRing: 0, at: progress)
        let second = HomeButtonPulse.progress(ofRing: 1, at: progress)
        #expect(abs(first - progress) < 1e-9)
        let behind = (first - second + 1).truncatingRemainder(dividingBy: 1)
        #expect(abs(behind - 0.5) < 1e-9)
        #expect((0..<1).contains(second))
    }

    @Test func theRingsKeepTimeWithTheLeftoverMessPulse() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        #expect(MessPulse.progress(at: start) == 0)
        let half = Date(timeIntervalSinceReferenceDate: MessPulse.period / 2)
        #expect(abs(HomeButtonPulse.progress(ofRing: 0, at: MessPulse.progress(at: half)) - 0.5) < 1e-9)
    }
}

@MainActor
struct CleanPauseTests {

    private let frame = 1.0 / 60

    /// A clean under way in the living room with every mess still there.
    private func cleaning() -> HomeWorld {
        let world = HomeWorld()
        world.place(at: HomePoint(x: 60, y: 210), heading: 0)
        return world
    }

    // MARK: - Pausing

    @Test func aPausedCleanHoldsStillAndCarriesOnFromTheSamePlace() {
        let world = cleaning()
        let pause = CleanPause()
        #expect(world.go(to: HomePoint(x: 420, y: 100)))
        // Until a mess is on its way into the robot, so one is held in flight.
        for _ in 0..<(60 * 30) where world.pickUps.isEmpty { pause.tick(world, dt: frame) }
        #expect(!world.pickUps.isEmpty)

        #expect(pause.pause(world))
        #expect(pause.isPaused)
        let position = world.robotPosition
        let heading = world.heading
        let driving = world.driving
        let messes = world.messes.map(\.id)
        let flights = world.pickUpFlights.map(\.scale)
        let hintWait = world.timeSinceLastPickUp
        for _ in 0..<(60 * 30) { pause.tick(world, dt: frame) }
        #expect(world.robotPosition == position)
        #expect(world.heading == heading)
        #expect(world.driving == driving)
        #expect(world.messes.map(\.id) == messes)
        #expect(world.pickUpFlights.map(\.scale) == flights)
        #expect(world.timeSinceLastPickUp == hintWait)

        #expect(pause.end())
        #expect(!pause.isPaused)
        pause.tick(world, dt: frame)
        let moved = world.robotPosition.distance(to: position)
        #expect(moved > 0)
        #expect(moved <= HomeWorld.driveSpeed * frame + 1e-9)
    }

    @Test func theCelebrationHoldsStillWhilePaused() {
        let world = cleaning()
        let pause = CleanPause()
        for _ in 0..<20 {
            guard let mess = world.messes.first else { break }
            #expect(world.go(to: mess.position))
            for _ in 0..<(60 * 60) where world.messes.contains(mess) { pause.tick(world, dt: frame) }
        }
        #expect(world.isAllClean)
        #expect(pause.pause(world))
        let elapsed = world.timeSinceAllClean
        for _ in 0..<60 { pause.tick(world, dt: frame) }
        #expect(world.timeSinceAllClean == elapsed)
    }

    @Test func pausingLetsGoOfTheStick() {
        let world = cleaning()
        let pause = CleanPause()
        world.turn(1)
        #expect(pause.pause(world))
        #expect(world.turnAmount == 0)
        #expect(!world.isSteering)
        let heading = world.heading
        pause.end()
        pause.tick(world, dt: frame)
        #expect(world.heading == heading)
    }

    @Test func onlyTheFirstPressOfEachButtonCounts() {
        let world = cleaning()
        let pause = CleanPause()
        #expect(!pause.end())
        #expect(pause.pause(world))
        #expect(!pause.pause(world))
        #expect(pause.isPaused)
        #expect(pause.end())
        #expect(!pause.end())
        #expect(!pause.isPaused)
    }

    @Test func aDockedRobotCannotBePaused() {
        let pause = CleanPause()
        #expect(!pause.pause(HomeWorld()))
        #expect(!pause.isPaused)
    }

    @Test func aParkedRobotCanBePausedAndIsStillParkedAfterwards() {
        let world = cleaning()
        let pause = CleanPause()
        #expect(world.pressHome())
        for _ in 0..<(60 * 30) where !world.isDocked { pause.tick(world, dt: frame) }
        #expect(world.isParked)
        let messes = world.messes

        #expect(pause.pause(world))
        #expect(pause.isPaused)
        for _ in 0..<60 { pause.tick(world, dt: frame) }
        #expect(pause.end())
        for _ in 0..<60 { pause.tick(world, dt: frame) }
        #expect(world.isParked)
        #expect(world.robotPosition == world.plan.dockPosition)
        #expect(world.messes == messes)
    }

    // MARK: - Where the buttons sit

    @Test(arguments: [CleanButtonsLayout.camera, .map])
    func thePauseButtonIsEasyToTouchAndClearOfTheHomeButtonsWidestRing(layout: CleanButtonsLayout) {
        #expect(layout.pauseFrame.width >= 44)
        #expect(layout.pauseFrame.height >= 44)
        #expect(abs(layout.widestRingFrame.width - layout.homeDiameter * HomeButtonPulse.maxScale) < 1e-9)
        #expect(!layout.widestRingFrame.intersects(layout.pauseFrame))
        #expect(layout.pauseFrame.maxX < layout.homeFrame.minX)
        #expect(layout.pauseFrame.midY == layout.homeFrame.midY)
        #expect(CGRect(origin: .zero, size: layout.size).contains(layout.pauseFrame.union(layout.homeFrame)))
    }

    @Test func theAutoButtonIsEasyToTouchAndRightBesideThePauseButton() throws {
        let layout = CleanButtonsLayout.camera
        let auto = try #require(layout.autoFrame)
        #expect(auto.width >= 44)
        #expect(auto.height >= 44)
        #expect(auto.minX > layout.pauseFrame.maxX)
        #expect(auto.minX - layout.pauseFrame.maxX <= 12)
        #expect(!auto.intersects(layout.pauseFrame))
        #expect(auto.midY == layout.pauseFrame.midY)
        #expect(CGRect(origin: .zero, size: layout.size).contains(auto.union(layout.homeFrame)))
        // The Map view has none, and its row takes no more room than before.
        #expect(CleanButtonsLayout.map.autoFrame == nil)
        #expect(CleanButtonsLayout.map.size.width == CleanButtonsLayout.map.homeFrame.maxX)
    }

    /// On a screen with nothing cut out of it, and on one that loses 62 points
    /// to the camera on each side and 21 to the home indicator.
    @Test(arguments: [CGSize(width: 568, height: 320), CGSize(width: 844, height: 390), CGSize(width: 932, height: 430)],
          [CGSize.zero, CGSize(width: 62, height: 21)])
    func theAutoButtonIsClearOfTheMiniMapAndTheThumbStick(size: CGSize, safeArea: CGSize) throws {
        let margin = CleanButtonsLayout.margin
        let auto = try #require(CleanButtonsLayout.camera.autoFrame)
            .offsetBy(dx: safeArea.width + margin, dy: margin)
        // The mini map's card is 140 wide and 96 tall.
        let miniMap = CGRect(x: size.width - safeArea.width - margin - 140, y: margin, width: 140, height: 96)
        let ring = ThumbStick.ringDiameter
        let stick = CGRect(x: safeArea.width + ThumbStick.leadingInset,
                           y: size.height - safeArea.height - margin - ring, width: ring, height: ring)
        #expect(!auto.intersects(miniMap))
        #expect(!auto.intersects(stick))
    }

    /// On the same screens. The button lies inside its widest ring, so the ring
    /// being clear of something means the button is too.
    @Test(arguments: [CGSize(width: 568, height: 320), CGSize(width: 844, height: 390), CGSize(width: 932, height: 430)],
          [CGSize.zero, CGSize(width: 62, height: 21)])
    func theCamerasHomeButtonIsRightOfAutoCleanAndClearOfEverything(size: CGSize, safeArea: CGSize) throws {
        let margin = CleanButtonsLayout.margin
        let layout = CleanButtonsLayout.camera
        let auto = try #require(layout.autoFrame)
        #expect(layout.homeFrame.minX > auto.maxX)
        #expect(layout.homeFrame.midY == auto.midY)
        #expect(layout.widestRingFrame.contains(layout.homeFrame))
        #expect(!layout.widestRingFrame.intersects(auto))

        let ring = layout.widestRingFrame.offsetBy(dx: safeArea.width + margin, dy: margin)
        let miniMap = CGRect(x: size.width - safeArea.width - margin - 140, y: margin, width: 140, height: 96)
        let stickRing = ThumbStick.ringDiameter
        let stick = CGRect(x: safeArea.width + ThumbStick.leadingInset,
                           y: size.height - safeArea.height - margin - stickRing, width: stickRing, height: stickRing)
        #expect(!ring.intersects(miniMap))
        #expect(!ring.intersects(stick))
    }

    @Test(arguments: [CGSize(width: 568, height: 320), CGSize(width: 844, height: 390), CGSize(width: 932, height: 430)])
    func thePauseScreensButtonsSitSideBySideInTheMiddle(size: CGSize) {
        let layout = PauseLayout(size: size)
        let start = DockLayout(size: size, colourCount: 0, placeCount: 0).startFrame
        #expect(layout.carryOnFrame.size == start.size)
        #expect(layout.backToDockFrame.size == start.size)
        #expect(layout.carryOnFrame.maxX < layout.backToDockFrame.minX)
        let both = layout.carryOnFrame.union(layout.backToDockFrame)
        #expect(abs(both.midX - size.width / 2) < 1e-9)
        #expect(abs(both.midY - size.height / 2) < 1e-9)
        #expect(CGRect(origin: .zero, size: size).contains(both))
    }
}

/// The player's hold on the thumb stick, and every way it is let go.
@MainActor
struct StickHoldTests {

    private let frame = 1.0 / 60
    /// A finger well to the right of the ring's centre: a full right turn.
    private let right = CGSize(width: 30, height: 0)

    /// A clean under way in the living room with every mess still there.
    private func cleaning() -> HomeWorld {
        let world = HomeWorld()
        world.place(at: HomePoint(x: 60, y: 210), heading: 0)
        return world
    }

    /// The living room with its one mess just caught, so everything is clean
    /// and the robot is out on the floor.
    private func allClean() -> HomeWorld {
        let standard = FloorPlan.standard
        let world = HomeWorld(plan: FloorPlan(
            size: standard.size, rooms: standard.rooms, walls: standard.walls, doorways: standard.doorways,
            openRooms: standard.openRooms, furniture: standard.furniture,
            dockPosition: standard.dockPosition, dockHeading: standard.dockHeading,
            parcelPosition: standard.parcelPosition, messPositions: [HomePoint(x: 150, y: 250)]
        ))
        world.place(at: HomePoint(x: 100, y: 250), heading: 0)
        for _ in 0..<60 { world.tick(dt: frame) }
        return world
    }

    // MARK: - Holding

    @Test func holdingTheStickMovesTheKnobAndTurnsTheRobot() {
        let world = cleaning()
        let stick = StickHold()
        stick.hold(at: right, in: world, pause: CleanPause())
        #expect(stick.isHeld)
        #expect(stick.knob == right)
        #expect(world.isSteering)
        #expect(world.turnAmount == 1)
    }

    @Test func aFingerThatMovesOutsideTheRingGoesOnSteering() {
        let world = cleaning()
        let stick = StickHold()
        let pause = CleanPause()
        stick.hold(at: right, in: world, pause: pause)
        let outside = CGSize(width: -300, height: 0)
        stick.hold(at: outside, in: world, pause: pause)
        #expect(stick.isHeld)
        #expect(stick.knob == ThumbStick.knobOffset(for: outside))
        #expect(world.isSteering)
        #expect(world.turnAmount == -1)
    }

    @Test func aThumbStillOnThePausedStickSteersNothing() {
        let world = cleaning()
        let stick = StickHold()
        let pause = CleanPause()
        stick.hold(at: right, in: world, pause: pause)
        #expect(pause.pause(world))
        stick.release(in: world)
        stick.hold(at: right, in: world, pause: pause)
        #expect(!stick.isHeld)
        #expect(stick.knob == .zero)
        #expect(!world.isSteering)

        // Carrying on, the thumb steers again once it moves.
        #expect(pause.end())
        stick.hold(at: right, in: world, pause: pause)
        #expect(world.isSteering)
    }

    // MARK: - Letting go

    @Test func aHoldReleasedWithoutAnEndStopsTurningTheRobot() {
        let world = cleaning()
        let stick = StickHold()
        stick.hold(at: right, in: world, pause: CleanPause())
        world.tick(dt: frame)

        stick.release(in: world)
        #expect(!stick.isHeld)
        #expect(stick.knob == .zero)
        #expect(world.turnAmount == 0)
        #expect(!world.isSteering)
        let heading = world.heading
        world.tick(dt: frame)
        #expect(world.heading == heading)
    }

    @Test func releasingTwiceDoesNoHarm() {
        let world = cleaning()
        let stick = StickHold()
        stick.hold(at: right, in: world, pause: CleanPause())
        stick.release(in: world)
        // Off on a route by the time the second release comes.
        #expect(world.go(to: HomePoint(x: 420, y: 100)))
        let driving = world.driving
        stick.release(in: world)
        #expect(stick.knob == .zero)
        #expect(world.turnAmount == 0)
        #expect(!world.isSteering)
        #expect(world.driving == driving)
    }

    @Test func openingTheMapLetsGoOfTheStickFirst() {
        let world = cleaning()
        let stick = StickHold()
        stick.hold(at: right, in: world, pause: CleanPause())
        var wasSteeringAsTheMapOpened: Bool?
        stick.openMap(in: world) { wasSteeringAsTheMapOpened = world.isSteering }
        #expect(wasSteeringAsTheMapOpened == false)
        #expect(!stick.isHeld)
        #expect(stick.knob == .zero)
        #expect(world.turnAmount == 0)
    }

    @Test func withEverythingCleanTheRobotDocksOnceTheStickIsReleasedAndNotBefore() {
        let world = allClean()
        #expect(world.isAllClean)
        let stick = StickHold()
        stick.hold(at: right, in: world, pause: CleanPause())
        for _ in 0..<(60 * 30) { world.tick(dt: frame) }
        #expect(world.driving == .free)
        #expect(!world.isDocked)

        stick.release(in: world)
        for _ in 0..<(60 * 40) where !world.isDocked { world.tick(dt: frame) }
        #expect(world.isDocked)
    }

    // MARK: - Giving way to a button

    @Test func aThumbLeftOnTheStickDoesNotEndTheTripHome() {
        let world = cleaning()
        let stick = StickHold()
        let pause = CleanPause()
        stick.hold(at: right, in: world, pause: pause)
        stick.giveWay(in: world)
        #expect(!stick.isHeld)
        #expect(stick.knob == .zero)
        #expect(!world.isSteering)
        #expect(world.pressHome())

        // The thumb stirs on every frame of the way.
        for _ in 0..<(60 * 40) where world.isOnTripHome {
            stick.hold(at: right, in: world, pause: pause)
            world.tick(dt: frame)
        }
        #expect(world.isParked)
        #expect(!stick.isHeld)
        #expect(stick.knob == .zero)
    }

    @Test func aThumbLeftOnTheStickDoesNotEndAutoCleanUntilItTouchesAnew() {
        let world = cleaning()
        let stick = StickHold()
        let pause = CleanPause()
        stick.hold(at: right, in: world, pause: pause)
        stick.giveWay(in: world)
        world.setAutoCleaning(true)
        for _ in 0..<60 {
            stick.hold(at: right, in: world, pause: pause)
            world.tick(dt: frame)
        }
        #expect(world.isAutoCleaning)
        #expect(!world.isSteering)
        #expect(!stick.isHeld)
        #expect(stick.knob == .zero)

        // Lifting the thumb leaves auto clean be; a new touch ends it.
        stick.endTouch(in: world)
        #expect(world.isAutoCleaning)
        stick.hold(at: right, in: world, pause: pause)
        #expect(!world.isAutoCleaning)
        #expect(world.isSteering)
        #expect(stick.isHeld)
        #expect(stick.knob == right)
    }

    @Test func aPauseDoesNotGiveTheOldTouchItsSteeringBack() {
        let world = cleaning()
        let stick = StickHold()
        let pause = CleanPause()
        stick.hold(at: right, in: world, pause: pause)
        stick.giveWay(in: world)
        #expect(world.pressHome())

        #expect(pause.pause(world))
        stick.release(in: world)
        stick.hold(at: right, in: world, pause: pause)
        #expect(pause.end())
        stick.hold(at: right, in: world, pause: pause)
        #expect(world.isOnTripHome)
        #expect(!world.isSteering)
        #expect(!stick.isHeld)

        stick.endTouch(in: world)
        stick.hold(at: right, in: world, pause: pause)
        #expect(!world.isOnTripHome)
        #expect(world.isSteering)
    }

    /// A thumb that came down during a pause has steered nothing yet, but it is
    /// on the stick all the same.
    @Test func aThumbPutDownWhilePausedGivesWayToo() {
        let world = cleaning()
        let stick = StickHold()
        let pause = CleanPause()
        #expect(pause.pause(world))
        stick.hold(at: right, in: world, pause: pause)
        #expect(pause.end())
        stick.giveWay(in: world)
        #expect(world.pressHome())
        stick.hold(at: right, in: world, pause: pause)
        #expect(world.isOnTripHome)
        #expect(!world.isSteering)
    }

    @Test func givingWayWithNoTouchDownChangesNothingForTheNextHold() {
        let world = cleaning()
        let stick = StickHold()
        let pause = CleanPause()
        stick.giveWay(in: world)
        stick.hold(at: right, in: world, pause: pause)
        #expect(stick.isHeld)
        #expect(world.isSteering)

        // Nor after a touch that has come and gone.
        stick.endTouch(in: world)
        stick.giveWay(in: world)
        stick.hold(at: right, in: world, pause: pause)
        #expect(stick.isHeld)
        #expect(stick.knob == right)
        #expect(world.turnAmount == 1)
    }
}

/// The bumper along the bottom of the Camera view and the dust bin's window.
struct CameraBumperTests {

    private static let screens = [CGSize(width: 568, height: 320), CGSize(width: 844, height: 390),
                                  CGSize(width: 932, height: 430)]

    /// Whether `point` lies inside the ellipse filling `frame`.
    private func isInside(_ point: CGPoint, ellipse frame: CGRect) -> Bool {
        let x = (point.x - frame.midX) / (frame.width / 2)
        let y = (point.y - frame.midY) / (frame.height / 2)
        return x * x + y * y < 1
    }

    @Test(arguments: screens)
    func theBinWindowLiesInsideTheBumperWithTheLightAboveIt(size: CGSize) {
        let layout = CameraBumperLayout(size: size)
        let window = layout.binWindow
        #expect(window.height == 24)
        #expect(abs(window.width - min(150, layout.arc.width * 0.3)) < 1e-9)
        #expect(abs(window.midX - size.width / 2) < 1e-9)
        #expect(window.maxY < size.height)
        for part in [window, layout.light] {
            for corner in [CGPoint(x: part.minX, y: part.minY), CGPoint(x: part.maxX, y: part.minY),
                           CGPoint(x: part.minX, y: part.maxY), CGPoint(x: part.maxX, y: part.maxY)] {
                #expect(isInside(corner, ellipse: layout.arc))
            }
        }
        #expect(layout.light.maxY < window.minY)
    }

    /// On a screen with nothing cut out of it, and on one that loses 62 points
    /// to the camera at its side and 21 to the home indicator.
    @Test(arguments: screens, [CGSize.zero, CGSize(width: 62, height: 21)])
    func theBinWindowIsClearOfTheThumbStick(size: CGSize, safeArea: CGSize) {
        let ring = ThumbStick.ringDiameter
        let stick = CGRect(x: safeArea.width + ThumbStick.leadingInset,
                           y: size.height - safeArea.height - CleanButtonsLayout.margin - ring, width: ring, height: ring)
        #expect(!CameraBumperLayout(size: size).binWindow.intersects(stick))
    }

    /// While the robot is seen from behind, nothing of the bumper is left on
    /// the screen.
    @Test(arguments: screens)
    func theBumperSlidesWhollyOffTheScreen(size: CGSize) {
        let layout = CameraBumperLayout(size: size)
        for part in [layout.arc, layout.binWindow, layout.light] + layout.splashes {
            #expect(part.offsetBy(dx: 0, dy: CameraBumperLayout.slide).minY >= size.height)
        }
    }

    // MARK: - The splashes of sticky wheels

    @Test(arguments: screens)
    func theSplashesLieInsideTheBumperClearOfTheWindowAndTheLight(size: CGSize) {
        let layout = CameraBumperLayout(size: size)
        for splash in layout.splashes {
            #expect(splash.width > 4 && splash.height > 4)
            for corner in [CGPoint(x: splash.minX, y: splash.minY), CGPoint(x: splash.maxX, y: splash.minY),
                           CGPoint(x: splash.minX, y: splash.maxY), CGPoint(x: splash.maxX, y: splash.maxY)] {
                #expect(isInside(corner, ellipse: layout.arc))
            }
            #expect(splash.maxY <= size.height)
            #expect(!splash.intersects(layout.binWindow))
            #expect(!splash.intersects(layout.light))
        }
    }

    @Test(arguments: screens)
    func thereAreAFewSplashesOnBothSidesOfTheWindow(size: CGSize) {
        let layout = CameraBumperLayout(size: size)
        #expect(layout.splashes.filter { $0.maxX < layout.binWindow.minX }.count == 3)
        #expect(layout.splashes.filter { $0.minX > layout.binWindow.maxX }.count == 3)
        #expect(layout.splashes.count == 6)
    }

    @Test func aSplashIsDrawnInsideItsFrame() {
        let frame = CGRect(x: 40, y: 300, width: 24, height: 16)
        let bounds = SplashArt.path(in: frame).boundingRect
        #expect(!bounds.isEmpty)
        #expect(frame.insetBy(dx: -1e-6, dy: -1e-6).contains(bounds))
    }

    // MARK: - The heap in the bin

    private let across = stride(from: 0.0, through: 1.0, by: 0.01).map { $0 }

    @Test func anEmptyBinShowsNoCrumbsAndAFullOneNoGap() {
        #expect(across.allSatisfy { DustBinArt.heapHeight(at: $0, fill: 0) == 0 })
        #expect(across.allSatisfy { DustBinArt.heapHeight(at: $0, fill: 1) == 1 })
    }

    @Test func theHeapsTopIsUnevenButStaysNearItsLevel() {
        let heights = across.map { DustBinArt.heapHeight(at: $0, fill: 0.5) }
        #expect(heights.allSatisfy { abs($0 - 0.5) <= DustBinArt.maxUnevenness })
        #expect(Set(heights).count > 10)
    }

    @Test func theHeapRisesEverywhereAsTheBinFills() {
        let fills = stride(from: 0.0, through: 1.0, by: 0.05).map { $0 }
        for (lower, higher) in zip(fills, fills.dropFirst()) {
            #expect(across.allSatisfy {
                DustBinArt.heapHeight(at: $0, fill: higher) > DustBinArt.heapHeight(at: $0, fill: lower)
            })
        }
    }

    @Test func theWindowOnTheMapsRobotStaysInsideItsBumper() {
        #expect(MapArt.binWindowSize.length / 2 < MapArt.bumperRadius - MapArt.bumperWidth / 2)
    }
}

/// The tick of a finished clean, and the sparkles around it.
struct AllCleanTickTests {

    private let screens = [CGSize(width: 667, height: 375), CGSize(width: 956, height: 440)]

    @Test func theTickLiesInsideItsBadge() {
        for point in TickLayout.points {
            let fromMiddle = hypot(point.x - 0.5, point.y - 0.5)
            #expect(fromMiddle + TickLayout.lineWidth / 2 < 0.5)
        }
    }

    @Test func theTicksFirstStrokeIsTheShortOne() {
        let points = TickLayout.points
        #expect(points.count == 3)
        let first = hypot(points[1].x - points[0].x, points[1].y - points[0].y)
        let second = hypot(points[2].x - points[1].x, points[2].y - points[1].y)
        #expect(first < second)
    }

    @Test func theSparklesWaitForTheWholeTick() {
        #expect(!TickBurst.isShowing(at: DockingHold.tickEnd - 0.01, reduceMotion: false))
        #expect(TickBurst.isShowing(at: DockingHold.tickEnd, reduceMotion: false))
        #expect(TickBurst.isShowing(at: DockingHold.homeAgainStart, reduceMotion: false))
        #expect(TickBurst.opacity(at: DockingHold.homeAgainStart) == 1)
    }

    @Test func withReduceMotionThereAreNoSparkles() {
        for elapsed in stride(from: 0.0, through: 3, by: 0.1) {
            #expect(!TickBurst.isShowing(at: elapsed, reduceMotion: true))
        }
    }

    @Test func theSparklesFlyOutClearOfTheBadgeAndStayOnTheScreen() {
        for index in 0..<TickBurst.count {
            let start = TickBurst.offset(of: index, at: DockingHold.tickEnd)
            let end = TickBurst.offset(of: index, at: DockingHold.homeAgainStart)
            let reach = hypot(end.width, end.height)
            let half = TickBurst.size(of: index) / 2
            #expect(hypot(start.width, start.height) < 0.5)
            #expect(reach - half > 0.5)
            for screen in screens {
                #expect((reach + half) * TickLayout.badgeDiameter(in: screen) < screen.height / 2)
            }
        }
    }
}
