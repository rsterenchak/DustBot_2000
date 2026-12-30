//
//  GameFlowTests.swift
//  DustBotTests
//

import Testing
@testable import DustBot

@MainActor
struct GameFlowTests {

    /// Every transition method, so a test can call each one from every screen.
    private static let transitions: [(name: String, run: @MainActor (GameFlow) -> Void)] = [
        ("play", { $0.play() }),
        ("finishBuild", { $0.finishBuild() }),
        ("start", { $0.start() }),
        ("openShelf", { $0.openShelf() }),
        ("closeShelf", { $0.closeShelf() }),
        ("showMap", { $0.showMap() }),
        ("showCamera", { $0.showCamera() }),
        ("returnHome", { $0.returnHome() }),
        ("backToDock", { $0.backToDock() }),
        ("finishClean", { $0.finishClean() }),
    ]

    /// The full transition table: for each screen, where each method leads.
    /// A method missing from a screen's row must leave the screen unchanged.
    private static let table: [GameScreen: [String: GameScreen]] = [
        .entrance: ["play": .buildBench],
        .buildBench: ["finishBuild": .dock],
        .dock: ["start": .camera, "openShelf": .shelf],
        .shelf: ["closeShelf": .dock],
        .camera: ["showMap": .map, "returnHome": .homeAgain, "backToDock": .dock],
        .map: ["showCamera": .camera, "returnHome": .homeAgain, "backToDock": .dock],
        .homeAgain: ["finishClean": .buildBench],
    ]

    @Test func opensOnTheEntrance() {
        #expect(GameFlow().screen == .entrance)
    }

    @Test func playLeadsFromTheEntranceToTheBuildBench() {
        let flow = GameFlow()
        flow.play()
        #expect(flow.screen == .buildBench)
    }

    @Test func playDoesNothingAwayFromTheEntrance() {
        for screen in Self.table.keys where screen != .entrance {
            let flow = GameFlow(screen: screen)
            flow.play()
            #expect(flow.screen == screen, "play moved \(screen) to \(flow.screen)")
        }
    }

    @Test func everyTransitionFollowsTheTable() {
        for (from, row) in Self.table {
            for transition in Self.transitions {
                let flow = GameFlow(screen: from)
                transition.run(flow)
                let expected = row[transition.name] ?? from
                #expect(
                    flow.screen == expected,
                    "\(transition.name) from \(from) went to \(flow.screen), expected \(expected)"
                )
            }
        }
    }

    @Test func everyScreenHasAWayOnward() {
        for (from, row) in Self.table {
            #expect(row.values.contains { $0 != from }, "\(from) has no way onward")
        }
    }

    @Test func aFullPlayLoopsBackToTheBuildBench() {
        let flow = GameFlow()
        flow.play()
        #expect(flow.screen == .buildBench)
        flow.finishBuild()
        #expect(flow.screen == .dock)
        flow.start()
        #expect(flow.screen == .camera)
        flow.showMap()
        #expect(flow.screen == .map)
        flow.showCamera()
        #expect(flow.screen == .camera)
        flow.returnHome()
        #expect(flow.screen == .homeAgain)
        flow.finishClean()
        #expect(flow.screen == .buildBench)
        // The next play starts straight away; the entrance is not shown again.
        flow.finishBuild()
        #expect(flow.screen == .dock)
    }

    @Test func theShelfOpensFromTheDockAndGoesBackToItReadyToStart() {
        let flow = GameFlow(screen: .dock)
        flow.openShelf()
        #expect(flow.screen == .shelf)
        flow.start()
        #expect(flow.screen == .shelf)
        flow.closeShelf()
        #expect(flow.screen == .dock)
        flow.start()
        #expect(flow.screen == .camera)
    }

    @Test(arguments: [GameScreen.entrance, .buildBench, .camera, .map, .homeAgain])
    func neitherShelfMoveWorksFromAnyOtherScreen(screen: GameScreen) {
        let flow = GameFlow(screen: screen)
        flow.openShelf()
        #expect(flow.screen == screen)
        flow.closeShelf()
        #expect(flow.screen == screen)
    }

    @Test func returnHomeWorksFromTheMap() {
        let flow = GameFlow(screen: .map)
        flow.returnHome()
        #expect(flow.screen == .homeAgain)
    }

    @Test(arguments: [GameScreen.camera, .map])
    func leavingACleanGoesToTheDockWhereAnotherCanStart(screen: GameScreen) {
        let flow = GameFlow(screen: screen)
        flow.backToDock()
        #expect(flow.screen == .dock)
        flow.start()
        #expect(flow.screen == .camera)
    }

    @Test(arguments: [GameScreen.entrance, .buildBench, .dock, .shelf, .homeAgain])
    func leavingACleanDoesNothingAwayFromTheCleaningScreens(screen: GameScreen) {
        let flow = GameFlow(screen: screen)
        flow.backToDock()
        #expect(flow.screen == screen)
    }

    @Test(arguments: [GameScreen.camera, .map])
    func comingBackToACleanStartsTheMotorAgain(screen: GameScreen) {
        let flow = GameFlow(screen: screen)
        #expect(flow.restartsMotor(wasInBackground: true, isPaused: false, isDocked: false))
        #expect(flow.screen == screen)
    }

    @Test(arguments: [GameScreen.camera, .map])
    func comingBackToAPausedOrDockedCleanStartsNoMotor(screen: GameScreen) {
        let flow = GameFlow(screen: screen)
        #expect(!flow.restartsMotor(wasInBackground: true, isPaused: true, isDocked: false))
        #expect(!flow.restartsMotor(wasInBackground: true, isPaused: false, isDocked: true))
        #expect(!flow.restartsMotor(wasInBackground: true, isPaused: true, isDocked: true))
    }

    @Test(arguments: [GameScreen.entrance, .buildBench, .dock, .shelf, .homeAgain])
    func comingBackToAnyOtherScreenStartsNoMotor(screen: GameScreen) {
        let flow = GameFlow(screen: screen)
        for isPaused in [false, true] {
            for isDocked in [false, true] {
                #expect(!flow.restartsMotor(wasInBackground: true, isPaused: isPaused, isDocked: isDocked))
            }
        }
    }

    /// Control Centre and Notification Centre cover the game without sending
    /// it to the background.
    @Test func aReturnThatWasNeverInTheBackgroundStartsNoMotor() {
        for screen in Self.table.keys {
            let flow = GameFlow(screen: screen)
            for isPaused in [false, true] {
                for isDocked in [false, true] {
                    #expect(!flow.restartsMotor(wasInBackground: false, isPaused: isPaused, isDocked: isDocked),
                            "\(screen), paused \(isPaused), docked \(isDocked)")
                }
            }
        }
    }
}
