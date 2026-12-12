import Foundation

public struct StressMeasurement: Identifiable, Sendable {
    public enum State: Equatable, Sendable {
        case unsupported // 当前设备不支持
        case waiting // 等待请求后采集的样本
        case success(Date) // 已取得本次评估，关联时间线窗口
        case failed // 截止时未取得新样本
        case cancelled // 本人取消，晚到结果无效
    }

    public let id = UUID()
    public let source: String
    public let start: Date
    public private(set) var state: State

    public init(source: String, start: Date, supported: Bool) {
        self.source = source
        self.start = start
        state = supported ? .waiting : .unsupported
    }

    public mutating func cancel() {
        if state == .waiting { state = .cancelled }
    }

    /// 只接受采集端归属于本次请求的回调。普通同步不得用此接口伪装主动采集。
    public mutating func finish(request: UUID, assessment: StressAssessment?, now: Date) {
        guard state == .waiting, request == id else { return }
        guard let row = assessment, row.model != nil, row.received <= now,
              row.source == source, row.samples.allSatisfy({ $0.measured > start }) else {
            state = .failed
            return
        }
        state = .success(row.id)
    }
}

public struct StressAlertPolicy: Sendable {
    public let enabled: Bool
    public let authorized: Bool
    public let quiet: Bool
    public let freshness: TimeInterval
    public let cooldown: TimeInterval
    public let consecutive: Int

    public init(enabled: Bool, authorized: Bool, quiet: Bool, freshness: TimeInterval,
                cooldown: TimeInterval, consecutive: Int) {
        self.enabled = enabled
        self.authorized = authorized
        self.quiet = quiet
        self.freshness = freshness
        self.cooldown = cooldown
        self.consecutive = max(2, consecutive)
    }
}

/// 单一判定端按采样顺序处理。只留研究事件，不调度正式通知。
public struct StressAlertTracker: Codable, Sendable {
    public enum Decision: String, Codable, Sendable {
        case disabled // 未授权或已关闭
        case stale // 过期或补传
        case duplicate // 重复窗口或连续事件已提醒
        case unsuitable // 无有效估算或未偏高
        case awaitingEvidence // 等待独立新证据
        case muted // 免打扰或冷却
        case silentCandidate // 仅记录候选，不实际推送
    }

    private var lastWindow: Date?
    private var source: String?
    private var streak = 0
    private var handled = false
    private var lastCandidate: Date?

    public init() {}

    public mutating func observe(_ row: StressAssessment, at now: Date,
                                 policy: StressAlertPolicy, confirmed: Bool = false) -> Decision {
        guard row.received <= now, !row.late, now.timeIntervalSince(row.measured) <= policy.freshness else {
            return .stale
        }
        if let lastWindow, row.id <= lastWindow { return .duplicate }
        let continuous = lastWindow?.addingTimeInterval(StressReplay.seconds) == row.id && source == row.source
        lastWindow = row.id
        source = row.source
        let high = row.candidate == .veryHigh || row.candidate == .elevated
        if !continuous || !high || !policy.enabled || !policy.authorized {
            streak = 0
            handled = false
        }
        guard policy.enabled && policy.authorized else { return .disabled }
        guard high else { return .unsuitable }
        if handled { return .duplicate }
        streak += 1
        guard streak >= policy.consecutive || (row.candidate == .veryHigh && confirmed) else {
            return .awaitingEvidence
        }
        if policy.quiet || lastCandidate.map({ now.timeIntervalSince($0) < policy.cooldown }) == true {
            return .muted
        }
        handled = true
        lastCandidate = now
        return .silentCandidate
    }
}

/// 创建练习时固定标识，结束重试和补充反馈沿用同一条记录。
public struct CarePractice: Sendable {
    public let id = UUID()
    public let kind: Relaxation.Kind
    public let start: Date

    public init(kind: Relaxation.Kind, start: Date) {
        self.kind = kind
        self.start = start
    }

    public func finish(at end: Date, completed: Bool, feedback: Relaxation.Feedback? = nil) -> Relaxation {
        Relaxation(id: id, kind: kind, start: start, end: end, completed: completed, feedback: feedback)
    }
}

public extension StressJournal {
    /// 持久化成功后才更新内存，失败可用原记录重试。
    mutating func save(_ practice: Relaxation, persist: (StressJournal) throws -> Void) rethrows {
        var updated = self
        updated.record(practice)
        guard updated.revision != revision else { return }
        try persist(updated)
        self = updated
    }
}

public struct Relaxation: Codable, Sendable, Identifiable, Equatable {
    public enum Kind: String, Codable, Sendable {
        case breathing // 专业呼吸练习
        case interaction // 趣味互动
    }
    public enum Feedback: String, Codable, Sendable {
        case lighter // 轻松一些
        case same // 差不多
        case tenser // 更紧张
    }

    public let id: UUID
    public let kind: Kind
    public let start: Date
    public let end: Date
    public let completed: Bool
    public let feedback: Feedback?

    public init(id: UUID, kind: Kind, start: Date, end: Date, completed: Bool, feedback: Feedback?) {
        self.id = id
        self.kind = kind
        self.start = start
        self.end = end
        self.completed = completed && end > start
        self.feedback = self.completed ? feedback : nil
    }
}
