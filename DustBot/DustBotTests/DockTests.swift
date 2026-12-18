//
//  DockTests.swift
//  DustBotTests
//

import Testing
@testable import DustBot

struct DockTests {

    @Test
    func theDockWaitsForAPress() {
        #expect(!DockLaunch().isRevving)
    }

    @Test
    func theFirstPressRevsTheRobot() {
        var launch = DockLaunch()
        let started = launch.press()
        #expect(started)
        #expect(launch.isRevving)
    }

    @Test
    func pressesWhileRevvingAreIgnored() {
        var launch = DockLaunch()
        launch.press()
        let second = launch.press()
        let third = launch.press()
        #expect(!second)
        #expect(!third)
        #expect(launch.isRevving)
    }
}
