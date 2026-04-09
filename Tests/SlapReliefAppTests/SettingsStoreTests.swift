import Foundation
import Testing
@testable import SlapReliefApp

struct SettingsStoreTests {
    @Test
    func customModelCalibrationPersistsAndResets() {
        let suiteName = "SlapReliefAppTests.SettingsStore.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            Issue.record("无法创建测试用 UserDefaults")
            return
        }

        defaults.removePersistentDomain(forName: suiteName)

        let store = SettingsStore(defaults: defaults)
        #expect(store.customModelCalibration == .default)

        store.customModelScale = 1.42
        store.customModelOffsetX = 0.18
        store.customModelOffsetY = -0.24
        store.customModelOffsetZ = 0.33
        store.customModelRotationXDegrees = 12
        store.customModelRotationYDegrees = -36
        store.customModelRotationZDegrees = 90

        let reloaded = SettingsStore(defaults: defaults)
        #expect(reloaded.customModelScale == 1.42)
        #expect(reloaded.customModelOffsetX == 0.18)
        #expect(reloaded.customModelOffsetY == -0.24)
        #expect(reloaded.customModelOffsetZ == 0.33)
        #expect(reloaded.customModelRotationXDegrees == 12)
        #expect(reloaded.customModelRotationYDegrees == -36)
        #expect(reloaded.customModelRotationZDegrees == 90)

        reloaded.resetCustomModelCalibration()
        #expect(reloaded.customModelCalibration == .default)

        defaults.removePersistentDomain(forName: suiteName)
    }
}
