import Combine
import Foundation

struct CustomModelCalibration: Equatable {
    static let defaultScale = 1.0
    static let defaultOffsetX = 0.0
    static let defaultOffsetY = 0.0
    static let defaultOffsetZ = 0.0
    static let defaultRotationXDegrees = 0.0
    static let defaultRotationYDegrees = 0.0
    static let defaultRotationZDegrees = 0.0

    static let `default` = CustomModelCalibration()

    var scale: Double = Self.defaultScale
    var offsetX: Double = Self.defaultOffsetX
    var offsetY: Double = Self.defaultOffsetY
    var offsetZ: Double = Self.defaultOffsetZ
    var rotationXDegrees: Double = Self.defaultRotationXDegrees
    var rotationYDegrees: Double = Self.defaultRotationYDegrees
    var rotationZDegrees: Double = Self.defaultRotationZDegrees
}

enum CharacterChoice: String, CaseIterable, Identifiable {
    case trainingDummy
    case jellyCube
    case orbBot

    var id: String { rawValue }

    var title: String {
        switch self {
        case .trainingDummy:
            return "训练木偶"
        case .jellyCube:
            return "果冻方块"
        case .orbBot:
            return "机器人球"
        }
    }

    var subtitle: String {
        switch self {
        case .trainingDummy:
            return "木质假人，动作最夸张"
        case .jellyCube:
            return "软弹果冻，形变最明显"
        case .orbBot:
            return "圆滚机器人，晃动最强"
        }
    }
}

final class SettingsStore: ObservableObject {
    private static let bundledCustomModelPath = "/Users/hymanhai/Downloads/robot.usdz"

    private enum Keys {
        static let selectedCharacter = "selectedCharacter"
        static let useCustomModel = "useCustomModel"
        static let customModelPath = "customModelPath"
        static let customModelScale = "customModelScale"
        static let customModelOffsetX = "customModelOffsetX"
        static let customModelOffsetY = "customModelOffsetY"
        static let customModelOffsetZ = "customModelOffsetZ"
        static let customModelRotationXDegrees = "customModelRotationXDegrees"
        static let customModelRotationYDegrees = "customModelRotationYDegrees"
        static let customModelRotationZDegrees = "customModelRotationZDegrees"
        static let minimumAmplitude = "minimumAmplitude"
        static let cooldownMilliseconds = "cooldownMilliseconds"
        static let masterVolume = "masterVolume"
        static let enableShake = "enableShake"
        static let enableComboBoost = "enableComboBoost"
        static let useFastPreset = "useFastPreset"
        static let spankExecutablePath = "spankExecutablePath"
    }

    private let defaults: UserDefaults

    @Published var selectedCharacter: CharacterChoice {
        didSet { defaults.set(selectedCharacter.rawValue, forKey: Keys.selectedCharacter) }
    }

    @Published var useCustomModel: Bool {
        didSet { defaults.set(useCustomModel, forKey: Keys.useCustomModel) }
    }

    @Published var customModelPath: String {
        didSet { defaults.set(customModelPath, forKey: Keys.customModelPath) }
    }

    @Published var customModelScale: Double {
        didSet { defaults.set(customModelScale, forKey: Keys.customModelScale) }
    }

    @Published var customModelOffsetX: Double {
        didSet { defaults.set(customModelOffsetX, forKey: Keys.customModelOffsetX) }
    }

    @Published var customModelOffsetY: Double {
        didSet { defaults.set(customModelOffsetY, forKey: Keys.customModelOffsetY) }
    }

    @Published var customModelOffsetZ: Double {
        didSet { defaults.set(customModelOffsetZ, forKey: Keys.customModelOffsetZ) }
    }

    @Published var customModelRotationXDegrees: Double {
        didSet { defaults.set(customModelRotationXDegrees, forKey: Keys.customModelRotationXDegrees) }
    }

    @Published var customModelRotationYDegrees: Double {
        didSet { defaults.set(customModelRotationYDegrees, forKey: Keys.customModelRotationYDegrees) }
    }

    @Published var customModelRotationZDegrees: Double {
        didSet { defaults.set(customModelRotationZDegrees, forKey: Keys.customModelRotationZDegrees) }
    }

    @Published var minimumAmplitude: Double {
        didSet { defaults.set(minimumAmplitude, forKey: Keys.minimumAmplitude) }
    }

    @Published var cooldownMilliseconds: Int {
        didSet { defaults.set(cooldownMilliseconds, forKey: Keys.cooldownMilliseconds) }
    }

    @Published var masterVolume: Double {
        didSet { defaults.set(masterVolume, forKey: Keys.masterVolume) }
    }

    @Published var enableShake: Bool {
        didSet { defaults.set(enableShake, forKey: Keys.enableShake) }
    }

    @Published var enableComboBoost: Bool {
        didSet { defaults.set(enableComboBoost, forKey: Keys.enableComboBoost) }
    }

    @Published var useFastPreset: Bool {
        didSet { defaults.set(useFastPreset, forKey: Keys.useFastPreset) }
    }

    @Published var spankExecutablePath: String {
        didSet { defaults.set(spankExecutablePath, forKey: Keys.spankExecutablePath) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let hasBundledCustomModel = FileManager.default.fileExists(atPath: Self.bundledCustomModelPath)

        if let raw = defaults.string(forKey: Keys.selectedCharacter),
           let choice = CharacterChoice(rawValue: raw) {
            selectedCharacter = choice
        } else {
            selectedCharacter = .trainingDummy
        }

        let customEnabled = defaults.object(forKey: Keys.useCustomModel) as? Bool ?? hasBundledCustomModel
        useCustomModel = customEnabled

        customModelPath = defaults.string(forKey: Keys.customModelPath) ?? (hasBundledCustomModel ? Self.bundledCustomModelPath : "")
        customModelScale = defaults.object(forKey: Keys.customModelScale) as? Double ?? CustomModelCalibration.defaultScale
        customModelOffsetX = defaults.object(forKey: Keys.customModelOffsetX) as? Double ?? CustomModelCalibration.defaultOffsetX
        customModelOffsetY = defaults.object(forKey: Keys.customModelOffsetY) as? Double ?? CustomModelCalibration.defaultOffsetY
        customModelOffsetZ = defaults.object(forKey: Keys.customModelOffsetZ) as? Double ?? CustomModelCalibration.defaultOffsetZ
        customModelRotationXDegrees = defaults.object(forKey: Keys.customModelRotationXDegrees) as? Double ?? CustomModelCalibration.defaultRotationXDegrees
        customModelRotationYDegrees = defaults.object(forKey: Keys.customModelRotationYDegrees) as? Double ?? CustomModelCalibration.defaultRotationYDegrees
        customModelRotationZDegrees = defaults.object(forKey: Keys.customModelRotationZDegrees) as? Double ?? CustomModelCalibration.defaultRotationZDegrees

        let amplitude = defaults.object(forKey: Keys.minimumAmplitude) as? Double ?? 0.05
        minimumAmplitude = amplitude

        let cooldown = defaults.object(forKey: Keys.cooldownMilliseconds) as? Int ?? 350
        cooldownMilliseconds = cooldown

        let volume = defaults.object(forKey: Keys.masterVolume) as? Double ?? 0.82
        masterVolume = volume

        let shake = defaults.object(forKey: Keys.enableShake) as? Bool ?? true
        enableShake = shake

        let combo = defaults.object(forKey: Keys.enableComboBoost) as? Bool ?? true
        enableComboBoost = combo

        let fast = defaults.object(forKey: Keys.useFastPreset) as? Bool ?? true
        useFastPreset = fast

        spankExecutablePath = defaults.string(forKey: Keys.spankExecutablePath) ?? "/opt/homebrew/bin/spank"
    }

    var customModelURL: URL? {
        guard !customModelPath.isEmpty else { return nil }
        return URL(fileURLWithPath: customModelPath)
    }

    var customModelDisplayName: String {
        guard let url = customModelURL else { return "未导入模型" }
        return url.deletingPathExtension().lastPathComponent
    }

    var customModelCalibration: CustomModelCalibration {
        CustomModelCalibration(
            scale: customModelScale,
            offsetX: customModelOffsetX,
            offsetY: customModelOffsetY,
            offsetZ: customModelOffsetZ,
            rotationXDegrees: customModelRotationXDegrees,
            rotationYDegrees: customModelRotationYDegrees,
            rotationZDegrees: customModelRotationZDegrees
        )
    }

    func resetCustomModelCalibration() {
        customModelScale = CustomModelCalibration.defaultScale
        customModelOffsetX = CustomModelCalibration.defaultOffsetX
        customModelOffsetY = CustomModelCalibration.defaultOffsetY
        customModelOffsetZ = CustomModelCalibration.defaultOffsetZ
        customModelRotationXDegrees = CustomModelCalibration.defaultRotationXDegrees
        customModelRotationYDegrees = CustomModelCalibration.defaultRotationYDegrees
        customModelRotationZDegrees = CustomModelCalibration.defaultRotationZDegrees
    }
}
