//
//  GameHapticsTests.swift
//  DustBotTests
//

import Foundation
import Testing
@testable import DustBot

@MainActor
struct GameHapticsTests {

    @Test func thereAreTwelveMoments() {
        #expect(HapticMoment.allCases.count == 12)
    }

    @Test func theBinEmptyingIsAMediumTapUnlikeTheOtherTwo() {
        guard case .impact(.medium, _) = HapticStyle.of(.binEmptying) else {
            Issue.record("the bin emptying should be a medium tap")
            return
        }
        #expect(HapticStyle.of(.binEmptying) != HapticStyle.of(.docking))
        #expect(HapticStyle.of(.binEmptying) != HapticStyle.of(.headingHome))
    }

    @Test func pickingAChoiceOnTheDockIsALightTap() {
        #expect(HapticStyle.of(.choicePicked) == .impact(.light, intensity: 0.6))
    }

    @Test(arguments: HapticMoment.allCases)
    func everyMomentHasAStyleThatCanBeFelt(moment: HapticMoment) {
        switch HapticStyle.of(moment) {
        case .impact(_, let intensity):
            #expect(intensity > 0 && intensity <= 1)
        case .success:
            #expect(moment == .lastMess || moment == .connected)
        }
    }

    @Test func theLastMessGetsTheSuccessPattern() {
        #expect(HapticStyle.of(.lastMess) == .success)
    }

    @Test func theHomeButtonIsAMediumTapAndConnectingIsTheSuccessPattern() {
        guard case .impact(.medium, _) = HapticStyle.of(.headingHome) else {
            Issue.record("the home button should be a medium tap")
            return
        }
        #expect(HapticStyle.of(.headingHome) != HapticStyle.of(.docking))
        #expect(HapticStyle.of(.connected) == .success)
    }

    @Test func snapsPickUpsAndBumpsAllFeelDifferent() {
        let styles = [HapticMoment.partSnap, .messCleaned, .bump].map(HapticStyle.of)
        #expect(styles[0] != styles[1])
        #expect(styles[0] != styles[2])
        #expect(styles[1] != styles[2])
    }

    @Test func theFirmMomentsAreHeavierThanTheFrequentOnes() {
        #expect(HapticStyle.of(.start) == .impact(.heavy, intensity: 1))
        #expect(HapticStyle.of(.docking) == .impact(.medium, intensity: 1))
        guard case .impact(.heavy, _) = HapticStyle.of(.parcelOpen) else {
            Issue.record("the parcel opening should be a heavy thump")
            return
        }
    }

    @Test func aRewardLandingIsOneFirmTapUnlikeTheFrequentOnes() {
        let landing = HapticStyle.of(.rewardLands)
        #expect(landing == .impact(.rigid, intensity: 1))
        for frequent in [HapticMoment.partSnap, .messCleaned, .bump] {
            #expect(HapticStyle.of(frequent) != landing)
        }
    }

    @Test func theBumpLimiterLetsThroughOneBumpPerFourTenthsOfASecond() {
        var limiter = BumpLimiter()
        let times: [TimeInterval] = [0, 0.1, 0.2, 0.39, 0.4, 0.5, 0.79, 0.81, 2.0, 2.05]
        let allowed = times.filter { limiter.allow(at: $0) }
        #expect(allowed == [0, 0.4, 0.81, 2.0])
    }

    @Test func aSteadyStreamOfBumpsIsThinnedToTheLimit() {
        var limiter = BumpLimiter()
        // A bump every frame for three seconds.
        let allowed = (0..<180).filter { limiter.allow(at: Double($0) / 60) }
        #expect(allowed.count <= Int(3 / BumpLimiter.minimumGap) + 1)
        #expect(allowed.count >= Int(3 / BumpLimiter.minimumGap) - 1)
    }

    @Test func preparingAndPlayingEveryMomentDoesNotCrash() {
        let haptics = GameHaptics()
        haptics.prepare()
        for moment in HapticMoment.allCases {
            haptics.play(moment)
        }
    }
}
