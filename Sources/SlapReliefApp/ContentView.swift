import SceneKit
import SwiftUI

struct ContentView: View {
    @ObservedObject private var model: AppModel
    @ObservedObject private var settings: SettingsStore

    init(model: AppModel) {
        self.model = model
        self.settings = model.settings
    }

    var body: some View {
        HStack(spacing: 20) {
            controlPanel
                .frame(width: 340)

            stagePanel
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(24)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 0.05, green: 0.06, blue: 0.09),
                    Color(red: 0.10, green: 0.12, blue: 0.17),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
    }

    private var controlPanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("拍打解压实验室")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)

                    Text("基于 Apple Silicon 拍打检测，把命中力度映射为 3D 动作和夸张音效。")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.72))
                }

                statusCard
                actionCard
                settingsCard
                recentHitsCard
            }
        }
        .scrollIndicators(.hidden)
    }

    private var statusCard: some View {
        card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("监听状态")
                        .font(.headline)
                        .foregroundStyle(.white)

                    Spacer()

                    Label(model.monitorState.title, systemImage: "bolt.heart")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(statusColor.opacity(0.2), in: Capsule())
                        .foregroundStyle(statusColor)
                }

                Text(model.statusText)
                    .font(.system(size: 13))
                    .foregroundStyle(Color.white.opacity(0.78))

                if model.needsRestartHint {
                    Text("灵敏度、冷却时间和快速模式修改后，需要重新点击“启动监听”才能应用。")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.orange.opacity(0.92))
                }
            }
        }
    }

    private var actionCard: some View {
        card {
            VStack(alignment: .leading, spacing: 14) {
                Text("控制台")
                    .font(.headline)
                    .foregroundStyle(.white)

                HStack(spacing: 12) {
                    Button {
                        model.startMonitoring()
                    } label: {
                        Label("启动监听", systemImage: "waveform")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PrimaryActionButtonStyle())

                    Button {
                        model.stopMonitoring()
                    } label: {
                        Label("停止", systemImage: "stop.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SecondaryActionButtonStyle())
                }

                HStack(spacing: 12) {
                    Button("模拟确认") {
                        model.simulateHit(amplitude: 0.09)
                    }
                    .buttonStyle(SecondaryActionButtonStyle())

                    Button("模拟爆发") {
                        model.simulateHit(amplitude: 0.27)
                    }
                    .buttonStyle(SecondaryActionButtonStyle())

                    Button("模拟终结") {
                        model.simulateHit(amplitude: 0.58)
                    }
                    .buttonStyle(SecondaryActionButtonStyle())
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("spank 路径")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.white.opacity(0.72))

                    TextField("/opt/homebrew/bin/spank", text: $settings.spankExecutablePath)
                        .textFieldStyle(.plain)
                        .padding(10)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                        .foregroundStyle(.white)
                }
            }
        }
    }

    private var settingsCard: some View {
        card {
            VStack(alignment: .leading, spacing: 16) {
                Text("角色与参数")
                    .font(.headline)
                    .foregroundStyle(.white)

                VStack(alignment: .leading, spacing: 10) {
                    Text("3D 形象")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.white.opacity(0.72))

                    Picker("角色", selection: $settings.selectedCharacter) {
                        ForEach(CharacterChoice.allCases) { character in
                            Text(character.title).tag(character)
                        }
                    }
                    .pickerStyle(.segmented)

                    Text(model.activeCharacterSubtitle)
                        .font(.caption)
                        .foregroundStyle(Color.white.opacity(0.62))
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Toggle("使用自定义模型", isOn: $settings.useCustomModel)
                            .toggleStyle(.switch)
                            .foregroundStyle(.white)
                            .disabled(settings.customModelPath.isEmpty)

                        Spacer()

                        if !settings.customModelPath.isEmpty {
                            Text(settings.customModelDisplayName)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Color.white.opacity(0.82))
                        }
                    }

                    HStack(spacing: 10) {
                        Button("导入模型") {
                            model.importCustomModel()
                        }
                        .buttonStyle(SecondaryActionButtonStyle())

                        Button("移除模型") {
                            model.clearCustomModel()
                        }
                        .buttonStyle(SecondaryActionButtonStyle())
                        .disabled(settings.customModelPath.isEmpty)
                    }

                    Text("支持 `usdz / scn / dae / obj`。导入模型会套用当前打击反馈系统，但不会自动做骨骼绑定。")
                        .font(.caption)
                        .foregroundStyle(Color.white.opacity(0.56))

                    if !settings.customModelPath.isEmpty {
                        customModelCalibrationCard
                    }
                }

                sliderRow(
                    title: "灵敏度阈值",
                    value: $settings.minimumAmplitude,
                    range: 0.05...0.35,
                    step: 0.01,
                    format: "%.2fg"
                )

                intSliderRow(
                    title: "冷却时间",
                    value: $settings.cooldownMilliseconds,
                    range: 200...1000,
                    step: 50,
                    unit: "ms"
                )

                sliderRow(
                    title: "总音量",
                    value: $settings.masterVolume,
                    range: 0.1...1.0,
                    step: 0.05,
                    format: "%.0f%%",
                    transform: { $0 * 100 }
                )

                Toggle("快速模式", isOn: $settings.useFastPreset)
                    .toggleStyle(.switch)
                    .foregroundStyle(.white)

                Toggle("开启连击增幅", isOn: $settings.enableComboBoost)
                    .toggleStyle(.switch)
                    .foregroundStyle(.white)

                Toggle("开启画面震动", isOn: $settings.enableShake)
                    .toggleStyle(.switch)
                    .foregroundStyle(.white)
            }
        }
    }

    private var stagePanel: some View {
        card {
            ZStack {
                SceneView(
                    scene: model.sceneController.scene,
                    pointOfView: model.sceneController.cameraNode,
                    options: [.rendersContinuously]
                )
                .clipShape(RoundedRectangle(cornerRadius: 28))
                .offset(model.stageOffset)
                .scaleEffect(model.stageScale)
                .animation(.spring(response: 0.22, dampingFraction: 0.72), value: model.stageOffset)
                .animation(.spring(response: 0.20, dampingFraction: 0.68), value: model.stageScale)

                impactEffectsOverlay
                    .clipShape(RoundedRectangle(cornerRadius: 28))
                    .allowsHitTesting(false)

                VStack {
                    HStack(alignment: .top) {
                        stageHeadline
                        Spacer()
                        if let combo = model.comboBanner {
                            Text(combo)
                                .font(.system(size: 18, weight: .heavy, design: .rounded))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .background(Color.orange.opacity(0.88), in: Capsule())
                                .foregroundStyle(.black)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    Spacer()
                    eventOverlay
                }
                .padding(22)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var customModelCalibrationCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("模型校准")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.white.opacity(0.82))

                    Text("拖动后会实时更新当前自定义模型的位置、朝向和大小。")
                        .font(.caption2)
                        .foregroundStyle(Color.white.opacity(0.52))
                }

                Spacer()

                Button("重置校准") {
                    model.resetCustomModelCalibration()
                }
                .buttonStyle(SecondaryActionButtonStyle())
            }

            sliderRow(
                title: "整体缩放",
                value: $settings.customModelScale,
                range: 0.2...3.0,
                step: 0.01,
                format: "%.2fx"
            )

            axisSliderGroup(
                title: "位置偏移",
                x: $settings.customModelOffsetX,
                y: $settings.customModelOffsetY,
                z: $settings.customModelOffsetZ,
                range: -2.0...2.0,
                step: 0.01,
                format: "%.2f"
            )

            axisSliderGroup(
                title: "旋转角度",
                x: $settings.customModelRotationXDegrees,
                y: $settings.customModelRotationYDegrees,
                z: $settings.customModelRotationZDegrees,
                range: -180.0...180.0,
                step: 1.0,
                format: "%.0f°"
            )
        }
        .padding(14)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 18))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(Color.white.opacity(0.06), lineWidth: 1)
        )
    }

    private var impactEffectsOverlay: some View {
        ZStack {
            Rectangle()
                .fill(Color.white.opacity(model.impactWhiteFlashOpacity))
                .blendMode(.plusLighter)

            Rectangle()
                .fill(Color.black.opacity(model.impactBlackFlashOpacity))
                .blendMode(.multiply)

            Rectangle()
                .fill(
                    RadialGradient(
                        colors: [
                            model.impactTint.opacity(model.impactFlashOpacity),
                            Color.white.opacity(model.impactFlashOpacity * 0.56),
                            Color.clear,
                        ],
                        center: .center,
                        startRadius: 10,
                        endRadius: 480
                    )
                )
                .blendMode(.screen)

            impactBurstRayOverlay
            impactSpeedlineOverlay
            impactSlashOverlay

            Circle()
                .stroke(model.impactTint.opacity(model.impactShockwaveOpacity), lineWidth: 10)
                .frame(width: 200, height: 200)
                .scaleEffect(model.impactShockwaveScale)
                .blur(radius: 1.5)
                .blendMode(.screen)

            Circle()
                .stroke(Color.white.opacity(model.impactShockwaveOpacity * 0.72), lineWidth: 3)
                .frame(width: 140, height: 140)
                .scaleEffect(model.impactShockwaveScale * 1.16)
                .blur(radius: 0.8)
                .blendMode(.plusLighter)

            Circle()
                .stroke(model.impactTint.opacity(model.impactSecondaryShockwaveOpacity), lineWidth: 5)
                .frame(width: 250, height: 250)
                .scaleEffect(model.impactSecondaryShockwaveScale)
                .blur(radius: 1.4)
                .blendMode(.screen)

            Circle()
                .stroke(Color.red.opacity(model.impactColorSplitOpacity), lineWidth: 4)
                .frame(width: 180, height: 180)
                .scaleEffect(model.impactColorSplitScale)
                .offset(x: 6)
                .blur(radius: 0.8)
                .blendMode(.screen)

            Circle()
                .stroke(Color.cyan.opacity(model.impactColorSplitOpacity), lineWidth: 4)
                .frame(width: 180, height: 180)
                .scaleEffect(model.impactColorSplitScale)
                .offset(x: -6)
                .blur(radius: 0.8)
                .blendMode(.screen)

            if let glyph = model.impactGlyph {
                Text(glyph)
                    .font(.system(size: 108, weight: .black, design: .rounded))
                    .foregroundStyle(model.impactTint.opacity(model.impactGlyphOpacity))
                    .shadow(color: .white.opacity(model.impactGlyphOpacity * 0.48), radius: 18)
                    .scaleEffect(model.impactGlyphScale)
                    .rotationEffect(.degrees(-8))
                    .blendMode(.screen)
            }

            VStack {
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.black.opacity(model.cinematicOverlayOpacity * 0.96),
                                Color.clear,
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(height: 90)
                Spacer()
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.clear,
                                Color.black.opacity(model.cinematicOverlayOpacity * 0.96),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(height: 110)
            }
        }
    }

    private var impactSpeedlineOverlay: some View {
        GeometryReader { proxy in
            let longestSide = max(proxy.size.width, proxy.size.height)
            let phase = model.impactPhase ?? .confirmation
            let metrics = speedlineMetrics(for: phase)

            ZStack {
                ForEach(0..<metrics.lineCount, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 999)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.clear,
                                    model.impactTint.opacity(model.impactSpeedlineOpacity * (index.isMultiple(of: 3) ? 1.0 : 0.78)),
                                    Color.white.opacity(model.impactSpeedlineOpacity * 0.62),
                                    Color.clear,
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(
                            width: longestSide * metrics.widthFactor,
                            height: index.isMultiple(of: 4) ? metrics.baseHeight + 3 : metrics.baseHeight
                        )
                        .rotationEffect(.degrees(Double(index) * (phase == .finisher ? 10 : 16) - (phase == .confirmation ? 44 : 72)))
                        .offset(
                            x: longestSide * metrics.xOffsetFactor,
                            y: CGFloat(index - metrics.lineCount / 2) * (phase == .finisher ? 10 : 14)
                        )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .scaleEffect(model.impactSpeedlineScale)
            .opacity(model.impactSpeedlineOpacity)
            .blur(radius: 0.8)
            .blendMode(.screen)
        }
    }

    private var impactBurstRayOverlay: some View {
        GeometryReader { proxy in
            let longestSide = max(proxy.size.width, proxy.size.height)
            let phase = model.impactPhase ?? .confirmation
            let rayCount = phase == .finisher ? 18 : phase == .burst ? 12 : phase == .impact ? 8 : 0

            ZStack {
                ForEach(0..<rayCount, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 999)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(model.impactBurstRayOpacity * 0.88),
                                    model.impactTint.opacity(model.impactBurstRayOpacity),
                                    Color.clear,
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: phase == .finisher ? 14 : 10, height: longestSide * 0.62)
                        .offset(y: -(longestSide * 0.18))
                        .rotationEffect(.degrees(Double(index) * 360 / Double(max(rayCount, 1))))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .scaleEffect(model.impactBurstRayScale)
            .opacity(model.impactBurstRayOpacity)
            .blur(radius: phase == .finisher ? 0.8 : 1.4)
            .blendMode(.screen)
        }
    }

    private var impactSlashOverlay: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height

            ZStack {
                RoundedRectangle(cornerRadius: 999)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.clear,
                                Color.white.opacity(model.impactSlashOpacity * 0.85),
                                model.impactTint.opacity(model.impactSlashOpacity),
                                Color.clear,
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: width * 0.86, height: 24)
                    .rotationEffect(.degrees(-16))
                    .offset(x: width * 0.06, y: -height * 0.03)

                RoundedRectangle(cornerRadius: 999)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.clear,
                                model.impactTint.opacity(model.impactSlashOpacity * 0.68),
                                Color.white.opacity(model.impactSlashOpacity * 0.92),
                                Color.clear,
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: width * 0.74, height: 14)
                    .rotationEffect(.degrees(18))
                    .offset(x: -width * 0.04, y: height * 0.05)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .scaleEffect(model.impactSlashScale)
            .opacity(model.impactSlashOpacity)
            .blur(radius: 1.0)
            .blendMode(.screen)
        }
    }

    private var stageHeadline: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(model.activeCharacterTitle)
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .foregroundStyle(.white)

            HStack(spacing: 10) {
                statPill(title: "命中总数", value: "\(model.totalHits)")
                statPill(title: "最高连击", value: "x\(max(model.maxComboCount, 0))")
                if let latest = model.latestHit {
                    statPill(title: "当前档位", value: "T\(latest.finalTier)")
                    statPill(title: "阶段", value: latest.phase.badge)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(.ultraThinMaterial.opacity(0.65), in: RoundedRectangle(cornerRadius: 18))
    }

    private var eventOverlay: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let hit = model.latestHit {
                Text("最近一次反馈")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.white.opacity(0.74))

                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(hit.baseTier.label)
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)

                    Text(hit.cinematicLabel)
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(impactBadgeColor(for: hit).opacity(0.24), in: Capsule())
                        .foregroundStyle(impactBadgeColor(for: hit))
                }

                Text(hit.reactionLine)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Color.white.opacity(0.72))

                Text("振幅 \(String(format: "%.3f", hit.amplitude))g  ·  终态等级 \(hit.finalTier)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.white.opacity(0.82))

                HStack(spacing: 8) {
                    smallTag(hit.phase.title, tone: impactBadgeColor(for: hit).opacity(0.28))
                    smallTag(hit.comboLabel, tone: hit.comboTier > 0 ? impactBadgeColor(for: hit).opacity(0.24) : .white.opacity(0.18))
                    smallTag("T\(hit.finalTier)", tone: impactBadgeColor(for: hit).opacity(0.18))
                    smallTag("严重度 \(hit.severity)", tone: impactBadgeColor(for: hit).opacity(0.22))
                }
            } else {
                Text("等待第一次命中")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)

                Text("点击“启动监听”后拍打机身，或者先用模拟按钮预览动画与音效。")
                    .font(.subheadline)
                    .foregroundStyle(Color.white.opacity(0.72))
            }
        }
        .frame(maxWidth: 340, alignment: .leading)
        .padding(18)
        .background(.ultraThinMaterial.opacity(0.66), in: RoundedRectangle(cornerRadius: 20))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var recentHitsCard: some View {
        card {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("命中轨迹")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Spacer()
                    Text("最近 8 次")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.white.opacity(0.56))
                }

                if model.recentHits.isEmpty {
                    Text("还没有命中记录。先用模拟按钮，或者启动真实拍打监听。")
                        .font(.system(size: 13))
                        .foregroundStyle(Color.white.opacity(0.68))
                } else {
                    VStack(spacing: 8) {
                        ForEach(model.recentHits) { hit in
                            HStack(spacing: 10) {
                                Circle()
                                    .fill(impactBadgeColor(for: hit))
                                    .frame(width: 8, height: 8)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(hit.compactDebugLine)
                                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                                        .foregroundStyle(.white)
                                    Text(hit.reactionLine)
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(Color.white.opacity(0.58))
                                }

                                Spacer()

                                Text(hit.comboTier > 0 ? "x\(hit.comboCount)" : "普通")
                                    .font(.system(size: 11, weight: .bold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(impactBadgeColor(for: hit).opacity(0.20), in: Capsule())
                                    .foregroundStyle(impactBadgeColor(for: hit))
                            }
                        }
                    }
                }
            }
        }
    }

    private var statusColor: Color {
        switch model.monitorState {
        case .idle:
            return .gray
        case .requestingPermission:
            return .yellow
        case .starting:
            return .blue
        case .ready:
            return .green
        case .failed:
            return .red
        }
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(18)
            .background(
                RoundedRectangle(cornerRadius: 28)
                    .fill(Color.white.opacity(0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 28)
                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
            )
    }

    private func statPill(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.52))
            Text(value)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }

    private func smallTag(_ text: String, tone: Color) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .bold))
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(tone, in: Capsule())
            .foregroundStyle(.white)
    }

    private func impactBadgeColor(for hit: HitEvent) -> Color {
        switch hit.finalTier {
        case 7:
            return Color(red: 1.0, green: 0.18, blue: 0.16)
        case 6:
            return Color(red: 1.0, green: 0.34, blue: 0.18)
        case 5:
            return Color(red: 1.0, green: 0.48, blue: 0.18)
        case 4:
            return Color(red: 0.98, green: 0.67, blue: 0.22)
        case 3:
            return Color(red: 0.86, green: 0.77, blue: 0.30)
        case 2:
            return Color(red: 0.70, green: 0.86, blue: 1.0)
        default:
            return Color(red: 0.50, green: 0.90, blue: 0.96)
        }
    }

    private func speedlineMetrics(for phase: HitPhase) -> (lineCount: Int, widthFactor: CGFloat, baseHeight: CGFloat, xOffsetFactor: CGFloat) {
        switch phase {
        case .confirmation:
            return (6, 0.38, 5, 0.04)
        case .impact:
            return (12, 0.62, 7, 0.10)
        case .burst:
            return (18, 0.86, 9, 0.16)
        case .finisher:
            return (24, 1.12, 11, 0.22)
        }
    }

    private func sliderRow(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        format: String,
        transform: @escaping (Double) -> Double = { $0 }
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.white.opacity(0.72))

                Spacer()

                Text(String(format: format, transform(value.wrappedValue)))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
            }

            Slider(value: value, in: range, step: step)
                .tint(.orange)
        }
    }

    private func intSliderRow(
        title: String,
        value: Binding<Int>,
        range: ClosedRange<Int>,
        step: Int,
        unit: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.white.opacity(0.72))

                Spacer()

                Text("\(value.wrappedValue)\(unit)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
            }

            Slider(
                value: Binding(
                    get: { Double(value.wrappedValue) },
                    set: { value.wrappedValue = Int($0) }
                ),
                in: Double(range.lowerBound)...Double(range.upperBound),
                step: Double(step)
            )
            .tint(.orange)
        }
    }

    private func axisSliderGroup(
        title: String,
        x: Binding<Double>,
        y: Binding<Double>,
        z: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        format: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.white.opacity(0.72))

            calibrationAxisSlider(label: "X", value: x, range: range, step: step, format: format)
            calibrationAxisSlider(label: "Y", value: y, range: range, step: step, format: format)
            calibrationAxisSlider(label: "Z", value: z, range: range, step: step, format: format)
        }
    }

    private func calibrationAxisSlider(
        label: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        format: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color.orange.opacity(0.96))

                Spacer()

                Text(String(format: format, value.wrappedValue))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
            }

            Slider(value: value, in: range, step: step)
                .tint(.orange)
        }
    }
}

private struct PrimaryActionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .bold))
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .foregroundStyle(.black)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(Color.orange.opacity(configuration.isPressed ? 0.72 : 0.96))
            )
    }
}

private struct SecondaryActionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .foregroundStyle(.white)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(Color.white.opacity(configuration.isPressed ? 0.08 : 0.13))
            )
    }
}
