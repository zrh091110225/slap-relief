import Foundation
import Testing
@testable import SlapReliefApp

struct HitMappingTests {
    @Test
    func baseTierThresholds() {
        #expect(HitClassifier.baseTier(for: 0.08) == .light)
        #expect(HitClassifier.baseTier(for: 0.18) == .solid)
        #expect(HitClassifier.baseTier(for: 0.28) == .strong)
        #expect(HitClassifier.baseTier(for: 0.42) == .burst)
        #expect(HitClassifier.baseTier(for: 0.58) == .finisher)
    }

    @Test
    func comboTierThresholds() {
        #expect(HitClassifier.comboTier(for: 2, comboEnabled: true) == 0)
        #expect(HitClassifier.comboTier(for: 3, comboEnabled: true) == 1)
        #expect(HitClassifier.comboTier(for: 7, comboEnabled: true) == 2)
        #expect(HitClassifier.comboTier(for: 7, comboEnabled: false) == 0)
    }

    @Test
    func finalTierCapsAtSeven() {
        #expect(HitClassifier.finalTier(baseTier: .finisher, comboTier: 2) == 7)
        #expect(HitClassifier.finalTier(baseTier: .strong, comboTier: 1) == 4)
    }

    @Test
    func finalTierMapsToGameplayPhases() {
        #expect(HitClassifier.phase(forFinalTier: 1) == .confirmation)
        #expect(HitClassifier.phase(forFinalTier: 2) == .confirmation)
        #expect(HitClassifier.phase(forFinalTier: 3) == .impact)
        #expect(HitClassifier.phase(forFinalTier: 4) == .impact)
        #expect(HitClassifier.phase(forFinalTier: 5) == .burst)
        #expect(HitClassifier.phase(forFinalTier: 6) == .burst)
        #expect(HitClassifier.phase(forFinalTier: 7) == .finisher)
    }

    @Test
    func comboTrackerPrunesOldHits() {
        let tracker = ComboTracker(window: 6)
        let start = Date(timeIntervalSince1970: 10)

        _ = tracker.registerHit(at: start, comboEnabled: true)
        _ = tracker.registerHit(at: start.addingTimeInterval(1), comboEnabled: true)
        let activeCombo = tracker.registerHit(at: start.addingTimeInterval(2), comboEnabled: true)
        #expect(activeCombo.count == 3)
        #expect(activeCombo.tier == 1)

        let resetCombo = tracker.registerHit(at: start.addingTimeInterval(8), comboEnabled: true)
        #expect(resetCombo.count == 2)
        #expect(resetCombo.tier == 0)
    }
}
