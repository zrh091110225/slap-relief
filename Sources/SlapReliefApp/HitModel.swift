import Foundation

enum MonitorState: Equatable {
    case idle
    case requestingPermission
    case starting
    case ready
    case failed(String)

    var title: String {
        switch self {
        case .idle:
            return "未启动"
        case .requestingPermission:
            return "等待授权"
        case .starting:
            return "启动中"
        case .ready:
            return "监听中"
        case .failed:
            return "失败"
        }
    }
}

enum HitTier: Int, Equatable {
    case light = 1
    case solid = 2
    case strong = 3
    case burst = 4
    case finisher = 5

    var label: String {
        switch self {
        case .light:
            return "轻击"
        case .solid:
            return "扎实"
        case .strong:
            return "强击"
        case .burst:
            return "爆裂"
        case .finisher:
            return "终结"
        }
    }
}

enum HitPhase: Equatable {
    case confirmation
    case impact
    case burst
    case finisher

    var title: String {
        switch self {
        case .confirmation:
            return "确认段"
        case .impact:
            return "重击段"
        case .burst:
            return "爆发段"
        case .finisher:
            return "终结段"
        }
    }

    var badge: String {
        switch self {
        case .confirmation:
            return "确认"
        case .impact:
            return "重击"
        case .burst:
            return "爆发"
        case .finisher:
            return "终结"
        }
    }
}

struct SpankBridgeMessage: Decodable {
    let status: String?
    let timestamp: String?
    let slapNumber: Int?
    let amplitude: Double?
    let severity: String?
    let file: String?
    let error: String?
}

struct HitEvent: Identifiable {
    let id = UUID()
    let sequence: Int
    let amplitude: Double
    let baseTier: HitTier
    let comboTier: Int
    let finalTier: Int
    let comboCount: Int
    let severity: String
    let occurredAt: Date

    var phase: HitPhase {
        HitClassifier.phase(forFinalTier: finalTier)
    }

    var comboLabel: String {
        guard comboTier > 0 else { return "普通命中" }
        return comboTier >= 2 ? "暴走连击 x\(comboCount)" : "连击加成 x\(comboCount)"
    }

    var cinematicLabel: String {
        switch finalTier {
        case 7:
            return "终局处决"
        case 6:
            return "超限暴击"
        case 5:
            return "破防爆发"
        case 4:
            return "街机重炮"
        case 3:
            return "炮芯命中"
        case 2:
            return "压手确认"
        default:
            return "打点确认"
        }
    }

    var reactionLine: String {
        switch finalTier {
        case 7:
            return "黑闪停顿 + 终结爆字 + 全屏放射线"
        case 6:
            return "双层爆风 + 重锤镜头 + 失真暴击音"
        case 5:
            return "爆风压屏，角色进入暴走态"
        case 4:
            return "方向斩线 + 炮击冲击环同步拉满"
        case 3:
            return "动作与低频一起抬升，正式进重击段"
        case 2:
            return "轻压屏 + 清脆命中，确认感更扎实"
        default:
            return "小闪白 + 小抖动，主打命中确认"
        }
    }

    var compactDebugLine: String {
        "#\(sequence)  \(baseTier.label)  \(String(format: "%.3f", amplitude))g  T\(finalTier)"
    }
}

enum HitClassifier {
    private static let baseThresholds: [(upperBound: Double, tier: HitTier)] = [
        (0.12, .light),
        (0.20, .solid),
        (0.30, .strong),
        (0.45, .burst),
    ]

    static func baseTier(for amplitude: Double) -> HitTier {
        for threshold in baseThresholds where amplitude < threshold.upperBound {
            return threshold.tier
        }
        return .finisher
    }

    static func comboTier(for hitCount: Int, comboEnabled: Bool) -> Int {
        guard comboEnabled else { return 0 }

        switch hitCount {
        case 6...:
            return 2
        case 3...:
            return 1
        default:
            return 0
        }
    }

    static func finalTier(baseTier: HitTier, comboTier: Int) -> Int {
        min(baseTier.rawValue + comboTier, 7)
    }

    static func phase(forFinalTier finalTier: Int) -> HitPhase {
        switch finalTier {
        case ...2:
            return .confirmation
        case 3...4:
            return .impact
        case 5...6:
            return .burst
        default:
            return .finisher
        }
    }
}

final class ComboTracker {
    private let window: TimeInterval
    private var timestamps: [Date] = []

    init(window: TimeInterval = 6) {
        self.window = window
    }

    func registerHit(at date: Date, comboEnabled: Bool) -> (count: Int, tier: Int) {
        timestamps.append(date)
        prune(relativeTo: date)
        return (timestamps.count, HitClassifier.comboTier(for: timestamps.count, comboEnabled: comboEnabled))
    }

    func reset() {
        timestamps.removeAll()
    }

    private func prune(relativeTo date: Date) {
        let threshold = date.addingTimeInterval(-window)
        timestamps.removeAll(where: { $0 < threshold })
    }
}
