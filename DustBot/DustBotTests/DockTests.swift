//
//  DockTests.swift
//  DustBotTests
//

import CoreGraphics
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

@MainActor
struct DockChoicesTests {

    private func state(colours: [RobotColour], selected: RobotColour = .charcoal,
                       rooms: [Room] = [.livingRoom], place: Place = .home) -> CollectionState {
        var state = CollectionState.starting
        state.colours = colours
        state.selectedColour = selected
        state.rooms = rooms
        state.selectedPlace = place
        return state
    }

    @Test func aStartingCollectionOffersNoChoices() {
        let choices = DockChoices(.starting)
        #expect(choices.colours.isEmpty)
        #expect(choices.places.isEmpty)
    }

    @Test func oneColourAndOnePlaceOfferNoChoices() {
        let choices = DockChoices(state(colours: [.charcoal], rooms: [.livingRoom, .kitchen, .bedroom]))
        #expect(choices.colours.isEmpty)
        #expect(choices.places.isEmpty)
    }

    @Test func theColourRowHoldsExactlyTheOwnedColoursInOrderWithThePickedOneMarked() {
        // Owned out of order, as they would be after a save edited by hand.
        let choices = DockChoices(state(colours: [.charcoal, .red, .white, .teal], selected: .white))
        #expect(choices.colours.map(\.colour) == [.charcoal, .white, .teal, .red])
        #expect(choices.colours.filter(\.isSelected).map(\.colour) == [.white])
        #expect(choices.colours.map(\.spokenName) == ["Charcoal", "White", "Teal", "Red"])
    }

    @Test func thePlaceRowHoldsOnlyPlacesWithAnOwnedRoom() {
        let home = DockChoices(state(colours: [.charcoal], rooms: [.livingRoom, .kitchen]))
        #expect(home.places.isEmpty)

        let both = DockChoices(state(colours: [.charcoal], rooms: [.livingRoom, .kitchen, .loadingBay],
                                     place: .warehouse))
        #expect(both.places.map(\.place) == [.home, .warehouse])
        #expect(both.places.filter(\.isSelected).map(\.place) == [.warehouse])
        #expect(both.places.map(\.spokenName) == ["Home", "Warehouse"])
        #expect(both.places[0].plan == FloorPlan.standard.opening(only: [.livingRoom, .kitchen]))
        #expect(both.places[1].plan == FloorPlan.warehouse.opening(only: [.loadingBay]))
    }

    @Test func aPlaceWithNoOwnedRoomIsNeverListed() {
        // Only the warehouse is ever earned apart from the home, so a
        // collection owning only home rooms lists neither.
        let choices = DockChoices(state(colours: [.charcoal, .white], rooms: [.livingRoom, .bedroom]))
        #expect(!choices.places.contains { $0.place == .warehouse })
    }
}

struct DockLayoutTests {

    static let screens = [CGSize(width: 568, height: 320), CGSize(width: 844, height: 390),
                          CGSize(width: 932, height: 430)]

    @Test(arguments: screens)
    func withNoChoicesTheRobotAndStartButtonSitWhereTheyAlwaysHave(size: CGSize) {
        let layout = DockLayout(size: size, colourCount: 0, placeCount: 0)
        let robot = min(size.height * 0.62, size.width * 0.36)
        let button = min(140, size.height * 0.36)
        let leftCentre = (size.width - button - size.width * 0.1) / 2
        #expect(abs(layout.robotFrame.width - robot) < 0.001)
        #expect(abs(layout.robotFrame.midX - (leftCentre + robot * 0.12)) < 0.001)
        #expect(abs(layout.robotFrame.midY - size.height / 2) < 0.001)
        #expect(abs(layout.dockedRobotFrame.midX - leftCentre) < 0.001)
        #expect(abs(layout.startFrame.width - button) < 0.001)
        #expect(abs(layout.startFrame.maxX - size.width * 0.9) < 0.001)
        #expect(abs(layout.startFrame.midY - size.height / 2) < 0.001)
        #expect(layout.colourFrames.isEmpty)
        #expect(layout.placeFrames.isEmpty)
    }

    @Test(arguments: screens)
    func sixColoursAndTwoPlacesAllFitWithoutOverlapping(size: CGSize) {
        let layout = DockLayout(size: size, colourCount: 6, placeCount: 2)
        #expect(layout.colourFrames.count == 6)
        #expect(layout.placeFrames.count == 2)

        let screen = CGRect(origin: .zero, size: size)
        let frames = [layout.dockedRobotFrame, layout.startFrame] + layout.colourFrames + layout.placeFrames
        for frame in frames {
            #expect(screen.contains(frame), "\(frame) leaves \(size)")
        }
        for i in frames.indices {
            for j in frames.indices where j > i {
                #expect(!frames[i].intersects(frames[j]), "\(frames[i]) overlaps \(frames[j]) on \(size)")
            }
        }
        for frame in layout.colourFrames + layout.placeFrames {
            #expect(frame.width >= DockLayout.minimumTouch && frame.height >= DockLayout.minimumTouch)
        }
    }

    @Test(arguments: screens)
    func theDotsSitInOneRowUnderTheRobotAndTheTilesAboveTheStartButton(size: CGSize) {
        let layout = DockLayout(size: size, colourCount: 6, placeCount: 2)
        #expect(Set(layout.colourFrames.map(\.midY)).count == 1)
        #expect(layout.colourFrames[0].minY > layout.dockedRobotFrame.maxY)
        let row = layout.colourFrames[0].union(layout.colourFrames[5])
        #expect(abs(row.midX - layout.robotFrame.midX) < 1)

        #expect(Set(layout.placeFrames.map(\.midY)).count == 1)
        #expect(layout.placeFrames[0].maxX < layout.placeFrames[1].minX)
        #expect(layout.placeFrames[0].maxY < layout.startFrame.minY)
    }

    @Test(arguments: screens)
    func eitherRowAloneAlsoFits(size: CGSize) {
        let screen = CGRect(origin: .zero, size: size)
        for (colours, places) in [(6, 0), (2, 0), (0, 2)] {
            let layout = DockLayout(size: size, colourCount: colours, placeCount: places)
            let frames = [layout.dockedRobotFrame, layout.startFrame] + layout.colourFrames + layout.placeFrames
            for frame in frames { #expect(screen.contains(frame)) }
            for i in frames.indices {
                for j in frames.indices where j > i { #expect(!frames[i].intersects(frames[j])) }
            }
        }
    }

    @Test(arguments: screens + [CGSize(width: 667, height: 375), CGSize(width: 712, height: 354),
                                CGSize(width: 1024, height: 768), CGSize(width: 1366, height: 1024)])
    func theShelfButtonIsInTheTopLeftClearOfEverythingElse(size: CGSize) {
        let screen = CGRect(origin: .zero, size: size)
        for (colours, places) in [(0, 0), (2, 0), (6, 0), (0, 2), (6, 2)] {
            let layout = DockLayout(size: size, colourCount: colours, placeCount: places)
            let shelf = layout.shelfFrame
            #expect(screen.contains(shelf))
            #expect(shelf.width >= DockLayout.minimumTouch && shelf.height >= DockLayout.minimumTouch)
            #expect(shelf.maxX < layout.dockedRobotFrame.minX)
            #expect(shelf.maxY < size.height / 2)
            for frame in [layout.dockedRobotFrame, layout.startFrame] + layout.colourFrames + layout.placeFrames {
                #expect(!shelf.intersects(frame), "\(shelf) overlaps \(frame) on \(size)")
            }
        }
    }
}
