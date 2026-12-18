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
        ("finishBuild", { $0.finishBuild() }),
        ("start", { $0.start() }),
        ("showMap", { $0.showMap() }),
        ("showCamera", { $0.showCamera() }),
        ("returnHome", { $0.returnHome() }),
        ("finishClean", { $0.finishClean() }),
    ]

    /// The full transition table: for each screen, where each method leads.
    /// A method missing from a screen's row must leave the screen unchanged.
    private static let table: [GameScreen: [String: GameScreen]] = [
        .buildBench: ["finishBuild": .dock],
        .dock: ["start": .camera],
        .camera: ["showMap": .map, "returnHome": .homeAgain],
        .map: ["showCamera": .camera, "returnHome": .homeAgain],
        .homeAgain: ["finishClean": .buildBench],
    ]

    @Test func opensOnTheBuildBench() {
        #expect(GameFlow().screen == .buildBench)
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
    }

    @Test func returnHomeWorksFromTheMap() {
        let flow = GameFlow(screen: .map)
        flow.returnHome()
        #expect(flow.screen == .homeAgain)
    }
}
