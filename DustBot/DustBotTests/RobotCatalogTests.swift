//
//  RobotCatalogTests.swift
//  DustBotTests
//

import Testing
@testable import DustBot

@MainActor
struct RobotCatalogTests {

    @Test func theRoundAndSquareFrontModelsMopAndTheCompactDoesNot() {
        #expect(RobotCatalog.round.mops)
        #expect(RobotCatalog.squareFront.mops)
        #expect(!RobotCatalog.compact.mops)
    }

    @Test func theSweeperDoesNotMop() {
        #expect(!RobotCatalog.sweeper.mops)
    }

    @Test func theSlimRobotDoesNotMop() {
        #expect(!RobotCatalog.slim.mops)
    }

    @Test func theScrubberMops() {
        #expect(RobotCatalog.scrubber.mops)
    }

    @Test func theDrumVacuumDoesNotMop() {
        #expect(!RobotCatalog.drumVac.mops)
    }
}
