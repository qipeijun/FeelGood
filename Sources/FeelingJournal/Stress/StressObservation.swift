import Foundation

/// 研究参数必须由本轮方案明确提供，不作为正式提醒的默认策略。
public struct StressStudyPolicy: Codable, Sendable {
    public let version: String
    public let freshness: TimeInterval
    public let cooldown: TimeInterval
    public let consecutive: Int
    public let recovery: TimeInterval

    public init?(version: String, freshness: TimeInterval, cooldown: TimeInterval,
                 consecutive: Int, recovery: TimeInterval) {
        guard !version.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              freshness.isFinite, freshness > 0, cooldown.isFinite, cooldown >= 0,
              consecutive >= 2, recovery.isFinite, recovery >= 0 else { return nil }
        self.version = version
        self.freshness = freshness
        self.cooldown = cooldown
        self.consecutive = consecutive
        self.recovery = recovery
    }
}

public struct StressObservation: Codable, Sendable {
    struct Result: Codable, Sendable {
        let window: Date
        let source: String
        let measured: Date
        let received: Date
        let judged: Date
        let model: StressModel?
        let gap: StressGap?
        let pulseRank: Double?
        let sdnnRank: Double?
        let decision: StressAlertTracker.Decision
    }

    public let id: UUID
    public let start: Date
    public let policy: StressStudyPolicy
    public let modelVersion: String
    public private(set) var lastRun: Date?
    private(set) var results: [Result] = []
    private var combinedTracker = StressAlertTracker()
    private var pulseTracker = StressAlertTracker()

    init(start: Date, policy: StressStudyPolicy) {
        id = UUID()
        self.start = start
        self.policy = policy
        modelVersion = StressAssessment.researchVersion
    }

    mutating func refresh(_ rows: [StressAssessment], at now: Date) {
        guard now >= start, modelVersion == StressAssessment.researchVersion else { return }
        lastRun = now
        let seen = Set(results.map(\.window))
        // 此处授权仅指参加静默研究。跟踪器无投递能力，不读取或更改系统通知权限。
        let rules = StressAlertPolicy(enabled: true, authorized: true, quiet: false,
                                      freshness: policy.freshness, cooldown: policy.cooldown,
                                      consecutive: policy.consecutive)
        func record(_ row: StressAssessment, _ decision: StressAlertTracker.Decision) -> Result {
            .init(window: row.id, source: row.source, measured: row.measured,
                  received: row.received, judged: now, model: row.model,
                  gap: row.unavailable, pulseRank: row.pulseReference?.rank,
                  sdnnRank: row.sdnnReference?.rank, decision: decision)
        }
        for row in rows where row.measured >= start && !seen.contains(row.id) {
            guard row.model != nil else {
                results.append(record(row, .unsuitable))
                continue
            }
            if row.model == .combined {
                results.append(record(row, combinedTracker.observe(row, at: now, policy: rules)))
            }
            // B 的测量和时效均只看心率，不借用同窗较晚的 HRV 延长寿命。
            let pulse = StressAssessment(id: row.id, samples: row.samples.filter { $0.metric == .pulse },
                                         pulseReference: row.pulseReference, sdnnReference: nil, unavailable: nil)
            if pulse.measured >= start {
                results.append(record(pulse, pulseTracker.observe(pulse, at: now, policy: rules)))
            }
        }
    }
}
