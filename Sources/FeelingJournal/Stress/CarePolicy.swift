import Foundation

public enum CareEvidence: Codable, Sendable {
    case pressure(StressReleaseScope, windows: Int, confirmedVeryHigh: Bool) // 静止期的连续独立压力窗口
    case sleep(main: TimeInterval?, confirmedNap: TimeInterval) // 主睡眠及本人确认的午睡秒数
    case fatigue(Feeling) // 本人快记精力
    case mood(Feeling) // 本人快记心情
    case activity(steps: Int?) // 同一观察时段内有可靠覆盖的步数
    case routine(shift: TimeInterval, comparable: Bool) // 与可比日期的作息时间差（秒）

    public var category: CareCategory {
        switch self {
        case .pressure: .pressure
        case .sleep: .sleep
        case .fatigue: .fatigue
        case .mood: .mood
        case .activity: .activity
        case .routine: .routine
        }
    }

    public var action: String {
        switch self {
        case .pressure: "试试放松练习"
        case .sleep: "核对睡眠和午睡记录"
        case .fatigue: "安排短暂休息"
        case .mood: "记下当时的感受"
        case .activity: "方便时起身走一走"
        case .routine: "对照当天和以往的作息"
        }
    }
}

public struct CareEvent: Codable, Sendable {
    public let occurred: Date
    public let received: Date
    public let evidence: CareEvidence
    public var category: CareCategory { evidence.category }
    let episode: Date
    let backfilled: Bool

    /// 从按时间排列的回放末尾回溯；不能把同窗重算或补传当作第二次证据。
    public static func pressure(_ history: [StressAssessment], confirmed: Bool = false) -> Self? {
        guard let last = history.last, !last.samples.isEmpty, let scope = last.releaseScope else { return nil }
        var cursor = last.id
        var ids = Set<UUID>()
        var count = 0
        for row in history.reversed() {
            guard row.id == cursor, !row.samples.isEmpty, row.releaseScope == scope,
                  row.candidate == .elevated || row.candidate == .veryHigh,
                  row.samples.allSatisfy({ $0.context == .still }),
                  ids.isDisjoint(with: row.sampleIDs), count == 0 || !row.late else { break }
            ids.formUnion(row.sampleIDs)
            count += 1
            cursor = cursor.addingTimeInterval(-StressReplay.seconds)
        }
        guard count > 0 else { return nil }
        return Self(occurred: last.measured, received: last.received,
                    evidence: .pressure(scope, windows: count, confirmedVeryHigh: confirmed && last.candidate == .veryHigh),
                    episode: cursor.addingTimeInterval(StressReplay.seconds), backfilled: last.late)
    }

    init(occurred: Date, received: Date, evidence: CareEvidence, episode: Date? = nil,
         backfilled: Bool = false) {
        self.occurred = occurred
        self.received = received
        self.evidence = evidence
        self.episode = episode ?? occurred
        self.backfilled = backfilled
    }

    public init?(entry: FeelingEntry, received: Date, backfilled: Bool) {
        let evidence: CareEvidence
        switch entry.feeling.descriptor.kind {
        case .energy: evidence = .fatigue(entry.feeling)
        case .mood: evidence = .mood(entry.feeling)
        case .pressure: return nil
        }
        self.init(occurred: entry.occurredAt, received: max(received, entry.recordedAt),
                  evidence: evidence, backfilled: backfilled)
    }
}

public enum CareSuppression: String, Codable, Sendable {
    case unreleased // 规则或真机验证未通过
    case disabled // 分类关闭或权限不可用
    case stale // 过期、补传或时间异常
    case insufficient // 缺少数据或未达到条件
    case unsuitable // 运动、睡眠、练习、恢复中或情境未知
    case calibration // 盲答邀请优先
    case quiet // 安静时段
    case cooldown // 冷却中
    case dailyLimit // 达到当日上限
    case duplicate // 同一事件已处理
}

public struct CarePolicy: Sendable {
    public var settings: CareSettings
    public let now: Date
    public let calendar: Calendar
    public var authorized: Bool
    public var context: StressContext
    public var calibrationDue: Bool
    // 仅隔离验证可注入；正式版没有获批的规则、免打扰及真机投递证据。
    var verified: Set<CareCategory> = []
    var gate = StressReleaseGate.production
    var minimumSleep: TimeInterval?
    var minimumSteps: Int?
    var minimumShift: TimeInterval?

    public init(settings: CareSettings, at now: Date, calendar: Calendar, authorized: Bool,
                context: StressContext, calibrationDue: Bool = false) {
        self.settings = settings
        self.now = now
        self.calendar = calendar
        self.authorized = authorized
        self.context = context
        self.calibrationDue = calibrationDue
    }

    func suppression(_ event: CareEvent) -> CareSuppression? {
        guard authorized, settings.enabled.contains(event.category) else { return .disabled }
        guard verified.contains(event.category) else { return .unreleased }
        guard context == .still else { return .unsuitable }
        guard !calibrationDue else { return .calibration }
        guard let freshness = settings.freshness, freshness.isFinite, freshness > 0,
              !event.backfilled, event.occurred <= event.received, event.received <= now,
              now.timeIntervalSince(event.occurred) <= freshness else { return .stale }
        switch event.evidence {
        case let .pressure(scope, windows, confirmed):
            guard gate.allowsReminder(scope) else { return .unreleased }
            guard let count = settings.consecutive, count >= 2,
                  confirmed || windows >= count else { return .insufficient }
        case let .sleep(main, nap):
            guard let main, main > 0, nap >= 0, let minimumSleep, minimumSleep.isFinite,
                  main + nap < minimumSleep else { return .insufficient }
        case let .fatigue(value):
            guard value == .tired else { return .insufficient }
        case let .mood(value):
            guard value == .veryLowMood || value == .lowMood else { return .insufficient }
        case let .activity(steps):
            guard let steps, steps >= 0, let minimumSteps, steps < minimumSteps else { return .insufficient }
        case let .routine(shift, comparable):
            guard comparable, shift.isFinite, let minimumShift, minimumShift > 0,
                  abs(shift) >= minimumShift else { return .insufficient }
        }
        return nil
    }
}
