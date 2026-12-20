//
//  EntranceTests.swift
//  DustBotTests
//

import CoreGraphics
import Testing
@testable import DustBot

@MainActor
struct EntranceTests {

    /// A small iPhone, two larger iPhones and an iPad, all in landscape.
    static let screens: [CGSize] = [
        CGSize(width: 667, height: 375),
        CGSize(width: 844, height: 390),
        CGSize(width: 932, height: 430),
        CGSize(width: 1366, height: 1024),
    ]

    @Test(arguments: screens)
    func theRobotNameAndButtonLieInsideTheScreenWithAMargin(screen: CGSize) {
        let layout = EntranceLayout(size: screen)
        let safe = CGRect(origin: .zero, size: screen).insetBy(dx: EntranceLayout.margin, dy: EntranceLayout.margin)
        #expect(safe.contains(layout.robotFrame), "robot \(layout.robotFrame) on \(screen)")
        #expect(safe.contains(layout.playButtonFrame), "play button \(layout.playButtonFrame) on \(screen)")
        #expect(safe.contains(layout.nameFrame), "name \(layout.nameFrame) on \(screen)")
        #expect(safe.contains(layout.namePosition))
    }

    @Test(arguments: screens)
    func nothingOverlapsTheRobot(screen: CGSize) {
        let layout = EntranceLayout(size: screen)
        #expect(!layout.robotFrame.intersects(layout.playButtonFrame), "on \(screen)")
        #expect(!layout.robotFrame.intersects(layout.nameFrame), "on \(screen)")
        #expect(!layout.nameFrame.intersects(layout.playButtonFrame), "on \(screen)")
    }

    @Test(arguments: screens)
    func theNameSitsAboveThePlayButton(screen: CGSize) {
        let layout = EntranceLayout(size: screen)
        #expect(layout.namePosition.y < layout.playButtonFrame.minY)
        #expect(abs(layout.namePosition.x - layout.playButtonFrame.midX) < 1)
    }

    @Test(arguments: screens)
    func theRobotIsLargeAndLeftOfCentre(screen: CGSize) {
        let robot = EntranceLayout(size: screen).robotFrame
        #expect(robot.width == robot.height)
        #expect(robot.width >= screen.height * 0.5)
        #expect(robot.width <= screen.height * 0.6 + 0.001)
        #expect(abs(robot.midX - screen.width * 0.38) < 1)
        #expect(abs(robot.midY - screen.height / 2) < 1)
    }

    @Test func thePlayButtonIsFullSizeOnEveryPhoneAndTablet() {
        for screen in Self.screens {
            let button = EntranceLayout(size: screen).playButtonFrame
            #expect(button.width == EntranceLayout.fullPlayButtonSize, "on \(screen)")
            #expect(button.width == button.height)
        }
    }

    @Test func theNameFitsItsLine() {
        for screen in Self.screens {
            let layout = EntranceLayout(size: screen)
            #expect(layout.nameFontSize >= 24, "on \(screen)")
            #expect(layout.nameFontSize * EntranceLayout.nameLength * 0.62 <= layout.nameFrame.width + 0.001)
        }
    }
}
