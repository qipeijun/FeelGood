import Foundation

/// 一次主动记录所描述的感受维度。
public enum FeelingKind: String, CaseIterable, Identifiable, Sendable {
    case mood     // 此刻的情绪
    case pressure // 本人感受到的压力
    case energy   // 此刻的精力

    public var id: Self { self }

    public var title: String {
        switch self {
        case .mood: "心情"
        case .pressure: "自觉压力"
        case .energy: "精力"
        }
    }
}

/// 由本人选择的描述。原始值用于本地保存。
public enum Feeling: String, CaseIterable, Codable, Identifiable, Sendable {
    case veryLowMood   // 心情低落
    case lowMood       // 心情欠佳
    case calm          // 心情平静
    case happy         // 心情愉悦
    case veryHappy     // 心情很好
    case pressureLow   // 自觉压力较低
    case pressureMid   // 自觉压力一般
    case pressureHigh  // 自觉压力偏高
    case tired         // 感到疲惫
    case energyMid     // 精力一般
    case energetic     // 感觉有精神

    public var id: Self { self }

    public var descriptor: (kind: FeelingKind, title: String) {
        switch self {
        case .veryLowMood: (.mood, "低落")
        case .lowMood: (.mood, "欠佳")
        case .calm: (.mood, "平静")
        case .happy: (.mood, "愉悦")
        case .veryHappy: (.mood, "很好")
        case .pressureLow: (.pressure, "较低")
        case .pressureMid: (.pressure, "一般")
        case .pressureHigh: (.pressure, "偏高")
        case .tired: (.energy, "疲惫")
        case .energyMid: (.energy, "一般")
        case .energetic: (.energy, "有精神")
        }
    }
}

public enum FeelingSource: String, Codable, Sendable {
    case watchSelfReport // 本人在 Apple Watch 上主动填写
    case iPhoneSelfReport // 本人在 iPhone 上主动填写

    public var title: String {
        switch self {
        case .watchSelfReport: "本人记录 · Apple Watch"
        case .iPhoneSelfReport: "本人记录 · iPhone"
        }
    }
}

public struct FeelingEntry: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let feeling: Feeling
    public let occurredAt: Date
    public let recordedAt: Date
    public let note: String
    public let source: FeelingSource

    /// 旧版本没有全天心情字段，读取时沿用即时感受。
    public let allDay: Bool?
    public let timeZoneID: String?

    public init(
        id: UUID = UUID(), feeling: Feeling, occurredAt: Date, recordedAt: Date,
        note: String, source: FeelingSource = .iPhoneSelfReport, allDay: Bool = false,
        timeZoneID: String? = nil
    ) {
        self.id = id
        self.feeling = feeling
        self.occurredAt = occurredAt
        self.recordedAt = recordedAt
        self.note = note
        self.source = source
        self.allDay = allDay
        self.timeZoneID = timeZoneID
    }
}
