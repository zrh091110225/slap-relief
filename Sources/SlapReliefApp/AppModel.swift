import AppKit
import Combine
import Foundation
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class AppModel: ObservableObject {
    @Published var monitorState: MonitorState = .idle
    @Published var statusText = "准备就绪。先选择角色，再启动拍打监听。"
    @Published var latestHit: HitEvent?
    @Published var comboBanner: String?
    @Published var totalHits = 0
    @Published var maxComboCount = 0
    @Published var recentHits: [HitEvent] = []
    @Published var stageOffset: CGSize = .zero
    @Published var stageScale: CGFloat = 1.0
    @Published var impactFlashOpacity: Double = 0
    @Published var impactWhiteFlashOpacity: Double = 0
    @Published var impactBlackFlashOpacity: Double = 0
    @Published var impactShockwaveOpacity: Double = 0
    @Published var impactShockwaveScale: CGFloat = 0.82
    @Published var impactSecondaryShockwaveOpacity: Double = 0
    @Published var impactSecondaryShockwaveScale: CGFloat = 0.96
    @Published var impactSpeedlineOpacity: Double = 0
    @Published var impactSpeedlineScale: CGFloat = 0.92
    @Published var impactSlashOpacity: Double = 0
    @Published var impactSlashScale: CGFloat = 0.86
    @Published var impactBurstRayOpacity: Double = 0
    @Published var impactBurstRayScale: CGFloat = 0.88
    @Published var impactColorSplitOpacity: Double = 0
    @Published var impactColorSplitScale: CGFloat = 0.90
    @Published var impactGlyph: String?
    @Published var impactGlyphOpacity: Double = 0
    @Published var impactGlyphScale: CGFloat = 0.80
    @Published var impactPhase: HitPhase?
    @Published var impactTint: Color = .orange
    @Published var cinematicOverlayOpacity: Double = 0
    @Published var needsRestartHint = false

    let settings: SettingsStore
    let sceneController: CharacterSceneController

    private let bridge = SpankBridge()
    private let comboTracker = ComboTracker()
    private var audioEngine: HitAudioEngine?
    private var impactEffectGeneration = 0
    private var cancellables: Set<AnyCancellable> = []
    private let timestampFormatter = ISO8601DateFormatter()

    init(settings: SettingsStore = SettingsStore()) {
        self.settings = settings
        self.sceneController = CharacterSceneController()

        refreshCharacterScene()

        bridge.onStateChange = { [weak self] state, message in
            self?.monitorState = state
            self?.statusText = message
            if case .failed = state {
                self?.needsRestartHint = false
            }
        }

        bridge.onEvent = { [weak self] message in
            self?.consume(message: message)
        }

        settings.$selectedCharacter
            .sink { [weak self] choice in
                self?.refreshCharacterScene()
            }
            .store(in: &cancellables)

        Publishers.MergeMany([
            settings.$useCustomModel.map { _ in () }.eraseToAnyPublisher(),
            settings.$customModelPath.map { _ in () }.eraseToAnyPublisher(),
        ])
        .dropFirst()
        .sink { [weak self] in
            self?.refreshCharacterScene()
        }
        .store(in: &cancellables)

        Publishers.MergeMany([
            settings.$customModelScale.map { _ in () }.eraseToAnyPublisher(),
            settings.$customModelOffsetX.map { _ in () }.eraseToAnyPublisher(),
            settings.$customModelOffsetY.map { _ in () }.eraseToAnyPublisher(),
            settings.$customModelOffsetZ.map { _ in () }.eraseToAnyPublisher(),
            settings.$customModelRotationXDegrees.map { _ in () }.eraseToAnyPublisher(),
            settings.$customModelRotationYDegrees.map { _ in () }.eraseToAnyPublisher(),
            settings.$customModelRotationZDegrees.map { _ in () }.eraseToAnyPublisher(),
        ])
        .dropFirst()
        .sink { [weak self] in
            guard let self else { return }
            self.sceneController.applyCustomModelCalibration(self.settings.customModelCalibration)
        }
        .store(in: &cancellables)

        settings.$masterVolume
            .sink { [weak self] volume in
                self?.audioEngine?.setMasterVolume(volume)
            }
            .store(in: &cancellables)

        Publishers.Merge3(
            settings.$minimumAmplitude.map { _ in () }.eraseToAnyPublisher(),
            settings.$cooldownMilliseconds.map { _ in () }.eraseToAnyPublisher(),
            settings.$useFastPreset.map { _ in () }.eraseToAnyPublisher()
        )
        .dropFirst()
        .sink { [weak self] in
            guard let self, self.monitorState == .ready || self.monitorState == .starting || self.monitorState == .requestingPermission else { return }
            self.needsRestartHint = true
            self.statusText = "检测参数已修改，重新启动监听后生效。"
        }
        .store(in: &cancellables)
    }

    func startMonitoring() {
        ensureAudioEngine()

        guard FileManager.default.isExecutableFile(atPath: settings.spankExecutablePath) else {
            monitorState = .failed("未找到可执行文件")
            statusText = "找不到 spank：\(settings.spankExecutablePath)"
            return
        }

        guard let silentAudioURL = Bundle.module.url(forResource: "silence", withExtension: "mp3") else {
            monitorState = .failed("缺少静音资源")
            statusText = "缺少 silence.mp3，无法静音运行 spank。"
            return
        }

        comboTracker.reset()
        latestHit = nil
        comboBanner = nil
        totalHits = 0
        maxComboCount = 0
        recentHits = []
        resetTransientEffects()
        needsRestartHint = false

        let configuration = SpankLaunchConfiguration(
            executablePath: settings.spankExecutablePath,
            silentAudioPath: silentAudioURL.path,
            minimumAmplitude: settings.minimumAmplitude,
            cooldownMilliseconds: settings.cooldownMilliseconds,
            useFastPreset: settings.useFastPreset
        )
        bridge.start(configuration: configuration)
    }

    func stopMonitoring() {
        bridge.stop()
    }

    func simulateHit(amplitude: Double) {
        let baseTier = HitClassifier.baseTier(for: amplitude)
        consume(message: SpankBridgeMessage(
            status: nil,
            timestamp: timestampFormatter.string(from: Date()),
            slapNumber: totalHits + 1,
            amplitude: amplitude,
            severity: baseTier.label,
            file: nil,
            error: nil
        ))
    }

    func importCustomModel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.sceneKitScene, .usdz, .colladaScene, .wavefrontObject]
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.prompt = "导入模型"
        panel.message = "支持 usdz / scn / dae / obj。导入后会用当前受击系统驱动整个模型。"

        guard panel.runModal() == .OK, let url = panel.url else { return }
        settings.customModelPath = url.path
        settings.useCustomModel = true
        statusText = "已导入模型：\(url.lastPathComponent)"
    }

    func clearCustomModel() {
        settings.useCustomModel = false
        settings.customModelPath = ""
        statusText = "已移除自定义模型，恢复为内置角色。"
    }

    func resetCustomModelCalibration() {
        settings.resetCustomModelCalibration()
        statusText = "已重置自定义模型校准。"
    }

    private func consume(message: SpankBridgeMessage) {
        guard let amplitude = message.amplitude else { return }
        ensureAudioEngine()

        let date = message.timestamp.flatMap(timestampFormatter.date(from:)) ?? Date()
        let baseTier = HitClassifier.baseTier(for: amplitude)
        let combo = comboTracker.registerHit(at: date, comboEnabled: settings.enableComboBoost)
        let finalTier = HitClassifier.finalTier(baseTier: baseTier, comboTier: combo.tier)

        let hit = HitEvent(
            sequence: message.slapNumber ?? (totalHits + 1),
            amplitude: amplitude,
            baseTier: baseTier,
            comboTier: combo.tier,
            finalTier: finalTier,
            comboCount: combo.count,
            severity: message.severity ?? baseTier.label,
            occurredAt: date
        )

        latestHit = hit
        totalHits += 1
        maxComboCount = max(maxComboCount, combo.count)
        recentHits = Array(([hit] + recentHits).prefix(8))

        sceneController.trigger(hit: hit)
        audioEngine?.play(hit: hit, volume: settings.masterVolume)

        if settings.enableShake {
            triggerShake(for: finalTier)
        }

        triggerCinematicEffects(for: hit)

        if combo.tier > 0 {
            showComboBanner(count: combo.count)
        }

        statusText = "第 \(hit.sequence) 次命中，振幅 \(String(format: "%.3f", amplitude))g，\(hit.baseTier.label)。"
    }

    private func ensureAudioEngine() {
        guard audioEngine == nil else { return }
        let engine = HitAudioEngine()
        engine.setMasterVolume(settings.masterVolume)
        audioEngine = engine
    }

    private func refreshCharacterScene() {
        let failure = sceneController.replaceCharacter(
            with: settings.selectedCharacter,
            customModelURL: settings.useCustomModel ? settings.customModelURL : nil,
            customModelCalibration: settings.customModelCalibration
        )

        if let failure {
            settings.useCustomModel = false
            statusText = failure
            sceneController.replaceCharacter(with: settings.selectedCharacter, customModelURL: nil)
        }
    }

    private func showComboBanner(count: Int) {
        comboBanner = count >= 8 ? "终局暴走 x\(count)" : count >= 6 ? "暴走连击 x\(count)" : "连击加成 x\(count)"

        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            self?.comboBanner = nil
        }
    }

    private func triggerShake(for finalTier: Int) {
        let tier = CGFloat(finalTier)
        let phase = HitClassifier.phase(forFinalTier: finalTier)
        let magnitude: CGFloat
        let reboundDelay: UInt64
        let settleDelay: UInt64

        switch phase {
        case .confirmation:
            magnitude = 3.8 + tier * 1.2
            reboundDelay = 42
            settleDelay = 118
        case .impact:
            magnitude = 7.2 + tier * 1.8
            reboundDelay = 52
            settleDelay = 154
        case .burst:
            magnitude = 11.0 + tier * 2.3
            reboundDelay = 58
            settleDelay = 192
        case .finisher:
            magnitude = 18.0 + tier * 2.8
            reboundDelay = 66
            settleDelay = 230
        }

        withAnimation(.easeOut(duration: 0.06)) {
            stageOffset = CGSize(width: magnitude, height: -magnitude / 3)
        }

        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(reboundDelay))
            withAnimation(.spring(response: 0.18, dampingFraction: 0.52)) {
                self?.stageOffset = CGSize(width: -magnitude / 2.6, height: magnitude / 4)
            }
        }

        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(settleDelay))
            withAnimation(.spring(response: 0.22, dampingFraction: 0.74)) {
                self?.stageOffset = .zero
            }
        }
    }

    private func triggerCinematicEffects(for hit: HitEvent) {
        let phase = hit.phase
        impactEffectGeneration += 1
        let generation = impactEffectGeneration

        impactPhase = phase
        impactTint = paletteColor(for: hit.finalTier, comboTier: hit.comboTier)
        impactGlyph = phase == .confirmation && hit.finalTier == 1 ? nil : arcadeGlyph(for: hit.finalTier)
        impactWhiteFlashOpacity = 0
        impactBlackFlashOpacity = 0
        impactFlashOpacity = 0
        impactShockwaveOpacity = 0
        impactSecondaryShockwaveOpacity = 0
        impactSpeedlineOpacity = 0
        impactSlashOpacity = 0
        impactBurstRayOpacity = 0
        impactColorSplitOpacity = 0
        impactGlyphOpacity = 0
        cinematicOverlayOpacity = 0

        switch phase {
        case .confirmation:
            impactShockwaveScale = hit.finalTier == 2 ? 0.84 : 0.88
            impactSecondaryShockwaveScale = 1.06
            impactSpeedlineScale = 0.98
            impactSlashScale = 0.94
            impactBurstRayScale = 0.96
            impactColorSplitScale = 0.96
            impactGlyphScale = 0.88
            impactWhiteFlashOpacity = hit.finalTier == 2 ? 0.14 : 0.08
            impactFlashOpacity = hit.finalTier == 2 ? 0.18 : 0.10
            impactShockwaveOpacity = hit.finalTier == 2 ? 0.30 : 0.18
            impactSlashOpacity = hit.finalTier == 2 ? 0.12 : 0.06
            impactGlyphOpacity = hit.finalTier == 2 ? 0.24 : 0
            cinematicOverlayOpacity = hit.finalTier == 2 ? 0.05 : 0.03

            withAnimation(.easeOut(duration: 0.07)) {
                stageScale = hit.finalTier == 2 ? 0.982 : 0.990
                impactShockwaveScale = hit.finalTier == 2 ? 1.18 : 1.06
                impactSlashScale = hit.finalTier == 2 ? 1.06 : 0.98
                impactGlyphScale = 1.02
            }

            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(46))
                guard let self, self.impactEffectGeneration == generation else { return }
                withAnimation(.spring(response: 0.18, dampingFraction: 0.56)) {
                    self.stageScale = 1.008
                }
            }

            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(118))
                guard let self, self.impactEffectGeneration == generation else { return }
                withAnimation(.easeOut(duration: 0.14)) {
                    self.stageScale = 1.0
                    self.impactWhiteFlashOpacity = 0
                    self.impactFlashOpacity = 0
                    self.impactGlyphOpacity = 0
                    self.impactShockwaveOpacity = 0
                    self.impactSlashOpacity = 0
                    self.cinematicOverlayOpacity = 0
                }
                self.impactGlyph = nil
                self.impactPhase = nil
            }

        case .impact:
            impactShockwaveScale = 0.80
            impactSecondaryShockwaveScale = 0.96
            impactSpeedlineScale = 0.90
            impactSlashScale = 0.84
            impactBurstRayScale = 0.90
            impactColorSplitScale = 0.94
            impactGlyphScale = 0.84
            impactWhiteFlashOpacity = 0.18
            impactBlackFlashOpacity = 0.05
            impactFlashOpacity = 0.28
            impactShockwaveOpacity = 0.54
            impactSecondaryShockwaveOpacity = 0.24
            impactSpeedlineOpacity = 0.44
            impactSlashOpacity = 0.42
            impactBurstRayOpacity = 0.18
            impactGlyphOpacity = 0.54
            cinematicOverlayOpacity = 0.12

            withAnimation(.easeOut(duration: 0.08)) {
                stageScale = 0.964
                impactShockwaveScale = 1.34
                impactSecondaryShockwaveScale = 1.62
                impactSpeedlineScale = 1.18
                impactSlashScale = 1.12
                impactBurstRayScale = 1.16
                impactGlyphScale = 1.08
            }

            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(62))
                guard let self, self.impactEffectGeneration == generation else { return }
                withAnimation(.spring(response: 0.18, dampingFraction: 0.54)) {
                    self.stageScale = 1.018
                }
            }

            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(138))
                guard let self, self.impactEffectGeneration == generation else { return }
                withAnimation(.easeOut(duration: 0.18)) {
                    self.stageScale = 1.0
                    self.impactWhiteFlashOpacity = 0
                    self.impactBlackFlashOpacity = 0
                    self.impactFlashOpacity = 0
                    self.impactGlyphOpacity = 0
                    self.cinematicOverlayOpacity = 0
                }
            }

            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(230))
                guard let self, self.impactEffectGeneration == generation else { return }
                withAnimation(.easeOut(duration: 0.20)) {
                    self.impactShockwaveOpacity = 0
                    self.impactSecondaryShockwaveOpacity = 0
                    self.impactSpeedlineOpacity = 0
                    self.impactSlashOpacity = 0
                    self.impactBurstRayOpacity = 0
                }
                self.impactGlyph = nil
                self.impactPhase = nil
            }

        case .burst:
            impactShockwaveScale = 0.74
            impactSecondaryShockwaveScale = 0.88
            impactSpeedlineScale = 0.84
            impactSlashScale = 0.80
            impactBurstRayScale = 0.84
            impactColorSplitScale = 0.90
            impactGlyphScale = 0.76
            impactWhiteFlashOpacity = 0.24
            impactBlackFlashOpacity = 0.10
            impactFlashOpacity = 0.40
            impactShockwaveOpacity = 0.72
            impactSecondaryShockwaveOpacity = 0.42
            impactSpeedlineOpacity = 0.62
            impactSlashOpacity = 0.66
            impactBurstRayOpacity = 0.56
            impactColorSplitOpacity = 0.38
            impactGlyphOpacity = 0.72
            cinematicOverlayOpacity = 0.22

            withAnimation(.easeOut(duration: 0.07)) {
                stageScale = 0.938
                impactShockwaveScale = 1.56
                impactSecondaryShockwaveScale = 1.92
                impactSpeedlineScale = 1.38
                impactSlashScale = 1.30
                impactBurstRayScale = 1.34
                impactColorSplitScale = 1.22
                impactGlyphScale = 1.22
            }

            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(68))
                guard let self, self.impactEffectGeneration == generation else { return }
                withAnimation(.spring(response: 0.19, dampingFraction: 0.52)) {
                    self.stageScale = 1.026
                }
            }

            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(158))
                guard let self, self.impactEffectGeneration == generation else { return }
                withAnimation(.easeOut(duration: 0.20)) {
                    self.stageScale = 1.0
                    self.impactWhiteFlashOpacity = 0
                    self.impactBlackFlashOpacity = 0
                    self.impactFlashOpacity = 0
                    self.impactGlyphOpacity = 0
                    self.cinematicOverlayOpacity = 0
                }
            }

            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(300))
                guard let self, self.impactEffectGeneration == generation else { return }
                withAnimation(.easeOut(duration: 0.22)) {
                    self.impactShockwaveOpacity = 0
                    self.impactSecondaryShockwaveOpacity = 0
                    self.impactSpeedlineOpacity = 0
                    self.impactSlashOpacity = 0
                    self.impactBurstRayOpacity = 0
                    self.impactColorSplitOpacity = 0
                }
            }

            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(380))
                guard let self, self.impactEffectGeneration == generation else { return }
                self.impactGlyph = nil
                self.impactPhase = nil
            }

        case .finisher:
            impactShockwaveScale = 0.68
            impactSecondaryShockwaveScale = 0.82
            impactSpeedlineScale = 0.78
            impactSlashScale = 0.76
            impactBurstRayScale = 0.78
            impactColorSplitScale = 0.86
            impactGlyphScale = 0.70
            impactWhiteFlashOpacity = 0.34
            impactFlashOpacity = 0.54
            impactShockwaveOpacity = 0.92
            impactSecondaryShockwaveOpacity = 0.78
            impactSpeedlineOpacity = 0.88
            impactSlashOpacity = 0.84
            impactBurstRayOpacity = 0.88
            impactColorSplitOpacity = 0.54
            impactGlyphOpacity = 0.96
            cinematicOverlayOpacity = 0.34

            withAnimation(.easeOut(duration: 0.05)) {
                stageScale = 0.900
                impactShockwaveScale = 1.78
                impactSecondaryShockwaveScale = 2.16
                impactSpeedlineScale = 1.56
                impactSlashScale = 1.42
                impactBurstRayScale = 1.56
                impactColorSplitScale = 1.36
                impactGlyphScale = 1.34
            }

            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(30))
                guard let self, self.impactEffectGeneration == generation else { return }
                withAnimation(.linear(duration: 0.03)) {
                    self.impactWhiteFlashOpacity = 0
                    self.impactBlackFlashOpacity = 0.18
                }
            }

            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(84))
                guard let self, self.impactEffectGeneration == generation else { return }
                withAnimation(.spring(response: 0.17, dampingFraction: 0.50)) {
                    self.stageScale = 1.040
                }
            }

            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(188))
                guard let self, self.impactEffectGeneration == generation else { return }
                withAnimation(.easeOut(duration: 0.20)) {
                    self.stageScale = 1.0
                    self.impactBlackFlashOpacity = 0
                    self.impactFlashOpacity = 0
                    self.impactGlyphOpacity = 0
                    self.cinematicOverlayOpacity = 0
                }
            }

            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(360))
                guard let self, self.impactEffectGeneration == generation else { return }
                withAnimation(.easeOut(duration: 0.24)) {
                    self.impactShockwaveOpacity = 0
                    self.impactSecondaryShockwaveOpacity = 0
                    self.impactSpeedlineOpacity = 0
                    self.impactSlashOpacity = 0
                    self.impactBurstRayOpacity = 0
                    self.impactColorSplitOpacity = 0
                }
            }

            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(460))
                guard let self, self.impactEffectGeneration == generation else { return }
                self.impactGlyph = nil
                self.impactPhase = nil
            }
        }
    }

    private func paletteColor(for finalTier: Int, comboTier: Int) -> Color {
        if comboTier >= 2 {
            return Color(red: 1.0, green: 0.30, blue: 0.14)
        }

        switch finalTier {
        case 7:
            return Color(red: 1.0, green: 0.22, blue: 0.14)
        case 6:
            return Color(red: 1.0, green: 0.37, blue: 0.16)
        case 5:
            return Color(red: 1.0, green: 0.53, blue: 0.18)
        case 4:
            return Color(red: 0.98, green: 0.67, blue: 0.20)
        case 3:
            return Color(red: 0.96, green: 0.79, blue: 0.24)
        case 2:
            return Color(red: 0.72, green: 0.88, blue: 1.0)
        default:
            return Color(red: 0.47, green: 0.88, blue: 0.98)
        }
    }

    private func arcadeGlyph(for finalTier: Int) -> String {
        switch finalTier {
        case 7:
            return "轰!"
        case 6:
            return "爆!"
        case 5:
            return "砰!"
        case 4:
            return "嘭!"
        case 3:
            return "啪!"
        case 2:
            return "咚!"
        default:
            return "嗒!"
        }
    }

    private func resetTransientEffects() {
        stageOffset = .zero
        stageScale = 1.0
        impactFlashOpacity = 0
        impactWhiteFlashOpacity = 0
        impactBlackFlashOpacity = 0
        impactShockwaveOpacity = 0
        impactShockwaveScale = 0.82
        impactSecondaryShockwaveOpacity = 0
        impactSecondaryShockwaveScale = 0.96
        impactSpeedlineOpacity = 0
        impactSpeedlineScale = 0.92
        impactSlashOpacity = 0
        impactSlashScale = 0.86
        impactBurstRayOpacity = 0
        impactBurstRayScale = 0.88
        impactColorSplitOpacity = 0
        impactColorSplitScale = 0.90
        impactGlyph = nil
        impactGlyphOpacity = 0
        impactGlyphScale = 0.80
        impactPhase = nil
        cinematicOverlayOpacity = 0
    }

    var activeCharacterTitle: String {
        settings.useCustomModel ? settings.customModelDisplayName : settings.selectedCharacter.title
    }

    var activeCharacterSubtitle: String {
        settings.useCustomModel
            ? "自定义模型，当前以整体验证受击反馈"
            : settings.selectedCharacter.subtitle
    }
}

private extension UTType {
    static let colladaScene = UTType(filenameExtension: "dae") ?? .data
    static let wavefrontObject = UTType(filenameExtension: "obj") ?? .data
}
