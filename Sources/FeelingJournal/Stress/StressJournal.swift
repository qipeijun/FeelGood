import Foundation

/// 仅保存本机历史及独立的人为记录，原始健康数据以系统重新查询为准。
public struct StressJournal: Codable, Sendable {
    public var care: CareLedger?
    public private(set) var history: [StressAssessment] = []
    public private(set) var corrections: [Date: String] = [:]
    public private(set) var relaxations: [UUID: Relaxation] = [:]
    public var calibration: StressCalibration? {
        didSet {
            if oldValue?.id != calibration?.id || oldValue?.exited != calibration?.exited ||
                oldValue?.invitations.map(\.status) != calibration?.invitations.map(\.status) {
                revision += 1
            }
        }
    }
    private var alerts = StressAlertTracker()
    public enum Change: String, Codable, Sendable {
        case readings // 健康记录或个人参照变化
        case context // 本人更正或撤回情境
        case relaxation // 放松记录或反馈变化
    }

    public private(set) var lastChange: Change?
    public private(set) var refreshed: Date?
    public private(set) var revision = 0
    private struct Receipt: Codable, Sendable {
        let measured: Date
        let received: Date
    }
    private var firstSeen: [UUID: Receipt] = [:]

    public init() {}

    public mutating func observeLatest(at time: Date, policy: StressAlertPolicy,
                                       confirmed: Bool = false) -> StressAlertTracker.Decision {
        guard let row = history.last else { return .unsuitable }
        let result = alerts.observe(row, at: time, policy: policy, confirmed: confirmed)
        if result == .silentCandidate { calibration?.noteCandidate(row.id, at: time) }
        return result
    }

    public private(set) var observation: StressObservation?

    public mutating func startObservation(consented: Bool, at start: Date, policy: StressStudyPolicy) {
        guard consented, observation == nil, start >= refreshed ?? .distantPast else { return }
        observation = StressObservation(start: start, policy: policy)
    }

    public mutating func withdrawObservation() {
        observation = nil
    }

    public mutating func ingest(_ input: StressInput, interval: DateInterval, calendar: Calendar,
                                clock: () -> Date = { Date() }) {
        guard input.received >= refreshed ?? .distantPast else { return }
        let begin = calendar.date(byAdding: .day, value: -28, to: calendar.startOfDay(for: interval.start))!
        let earliest = calendar.date(byAdding: .day, value: -56, to: input.received)!
        var seen = firstSeen.filter { _, item in
            item.measured >= earliest && (item.measured < begin || item.measured >= interval.end)
        }
        let readings = input.samples.map { sample in
            let time = firstSeen[sample.id]?.received ?? sample.received
            if sample.measured >= earliest {
                seen[sample.id] = Receipt(measured: sample.measured, received: time)
            }
            return sample.observed(at: time)
        }
        firstSeen = seen
        replace(readings, interval: interval, now: input.received, calendar: calendar)
        if observation?.policy.recovery == input.recovery, refreshed == input.received {
            observation?.refresh(history, at: clock())
        }
    }

    /// 完整读取成功后全量替换健康快照。输入须含此前 28 天参照，不用空数组代替查询失败。
    public mutating func replace(_ samples: [StressSample], interval: DateInterval,
                                 now: Date, calendar: Calendar) {
        guard now >= refreshed ?? .distantPast, interval.start < min(now, interval.end) else { return }
        let first = StressReplay.windowStart(interval.start)
        let range = DateInterval(start: first, end: interval.end)
        let previous = Dictionary(uniqueKeysWithValues: history.map { ($0.id, $0) })
        let replay = StressReplay(samples: samples, interval: range, asOf: now, calendar: calendar)
        let updated = replay.records
        refreshed = now
        applyHistory(updated, previous: previous)
    }

    /// 只合入后台计算的传感器结果，保留计算期间新到的答复、更正和练习记录。
    public mutating func mergeReadings(from computed: Self) {
        guard let updatedAt = computed.refreshed, updatedAt >= (refreshed ?? .distantPast) else { return }
        firstSeen = computed.firstSeen
        if observation?.id == computed.observation?.id {
            observation = computed.observation
        }
        refreshed = updatedAt
        applyHistory(computed.history, previous: Dictionary(uniqueKeysWithValues: history.map { ($0.id, $0) }))
    }

    private mutating func applyHistory(_ updated: [StressAssessment], previous: [Date: StressAssessment]) {
        guard updated != history else { return }
        history = updated
        lastChange = .readings
        calibration?.reconcile(updated)
        let continuous = Set(history.compactMap { row -> Date? in
            guard let old = previous[row.id], old.source == row.source,
                  !Set(old.sampleIDs).isDisjoint(with: row.sampleIDs) else { return nil }
            return row.id
        })
        corrections = corrections.filter { continuous.contains($0.key) }
        revision += 1
    }

    public mutating func correct(_ id: Date, context: String?) {
        guard history.contains(where: { $0.id == id }), corrections[id] != context else { return }
        corrections[id] = context
        lastChange = .context
        revision += 1
    }

    public mutating func record(_ item: Relaxation) {
        guard item.end >= item.start, relaxations[item.id] != item else { return }
        relaxations[item.id] = item
        lastChange = .relaxation
        revision += 1
    }

    public func snapshot(at time: Date) -> WatchStressSnapshot {
        WatchStressSnapshot(generated: time, revision: revision, prompts: calibration?.prompts(at: time) ?? [],
                            points: history.suffix(96).map {
            .init(id: $0.id, measured: $0.measured, gap: $0.unavailable, tier: $0.publishedTier)
        })
    }

    public func report(interval: DateInterval, calendar: Calendar,
                       entries: [FeelingEntry] = [], sleep: [Date: TimeInterval] = [:],
                       workouts: [Date: Int] = [:]) -> StressReport {
        func included(_ time: Date) -> Bool { interval.start <= time && time < interval.end }
        let records = history.filter { included($0.measured) }
        let rows = Dictionary(grouping: records, by: { calendar.startOfDay(for: $0.measured) })
        let pressure = Dictionary(grouping: entries.filter {
            included($0.occurredAt) && $0.feeling.descriptor.kind == .pressure
        }, by: { calendar.startOfDay(for: $0.occurredAt) })
        let actions = Dictionary(grouping: relaxations.values.filter { included($0.start) },
                                 by: { calendar.startOfDay(for: $0.start) })
        let dates = Set(rows.keys).union(pressure.keys).union(actions.keys)
            .union(sleep.keys.filter(included)).union(workouts.keys.filter(included))
        let days = dates.sorted().map { date in
            StressReport.Day(id: date, weekend: calendar.isDateInWeekend(date),
                             timeline: rows[date] ?? [], pressure: pressure[date] ?? [],
                             sleep: sleep[date], workouts: workouts[date],
                             relaxation: (actions[date] ?? []).sorted { $0.start < $1.start })
        }
        let valid = records.filter { $0.model != nil }
        let startDay = calendar.startOfDay(for: interval.start)
        let endDay = calendar.startOfDay(for: interval.end)
        let fullDays = calendar.dateComponents([.day], from: startDay, to: endDay).day ?? 0
        let observedDays = interval.duration == 0 ? 0 : fullDays + (endDay < interval.end ? 1 : 0)
        return StressReport(interval: interval, revision: revision, change: lastChange, days: days, total: valid.count,
                            observedDays: observedDays, validDays: Set(valid.map { calendar.startOfDay(for: $0.measured) }).count,
                            hourly: Dictionary(grouping: valid, by: {
                                calendar.component(.hour, from: $0.measured)
                            }).mapValues(\.count),
                            tiers: Dictionary(grouping: valid.compactMap(\.publishedTier), by: { $0 }).mapValues(\.count))
    }
}

public struct StressReport: Sendable {
    public struct Day: Identifiable, Sendable {
        public let id: Date
        public let weekend: Bool
        public let timeline: [StressAssessment]
        public let pressure: [FeelingEntry]
        public let sleep: TimeInterval?
        public let workouts: Int?
        public let relaxation: [Relaxation]
    }

    public let interval: DateInterval
    public let revision: Int
    public let change: StressJournal.Change?
    public let days: [Day]
    public let total: Int
    public let observedDays: Int
    public let validDays: Int
    public let hourly: [Int: Int]
    public let tiers: [StressTier: Int]
    public var completed: Int { days.flatMap(\.relaxation).filter(\.completed).count }
    public var feedback: [Relaxation.Feedback: Int] {
        Dictionary(grouping: days.flatMap(\.relaxation).compactMap(\.feedback), by: { $0 }).mapValues(\.count)
    }
}

/// Watch 只收最近的窗口摘要；不携带样本标识、用户备注或研究候选。
public struct WatchStressSnapshot: Codable, Sendable, Equatable {
    public struct Prompt: Identifiable, Codable, Sendable, Equatable {
        public let id: UUID
        public let date: Date
        public let expires: Date
        public let deliveredAt: Date?
    }

    public struct Point: Identifiable, Codable, Sendable, Equatable {
        public let id: Date
        public let measured: Date
        public let gap: StressGap?
        public let tier: StressTier?
    }

    public let generated: Date
    public let revision: Int
    public let prompts: [Prompt]
    public let points: [Point]

    public enum State: Equatable, Sendable {
        case empty // 尚无可读记录
        case accumulating // 正在积累参照
        case unsuitable(StressGap) // 当前不能评估
        case historical // 仅有历史记录
        case validating // 有可读证据，但算法尚未放行
        case available(StressTier) // 已放行的档位
    }

    public func state(at time: Date, freshness: TimeInterval, calendar: Calendar) -> State {
        guard let point = points.last else { return .empty }
        guard time >= point.measured, calendar.isDate(time, inSameDayAs: point.measured),
              time.timeIntervalSince(point.measured) <= freshness else { return .historical }
        if point.gap == .baseline { return .accumulating }
        if let reason = point.gap { return .unsuitable(reason) }
        return point.tier.map(State.available) ?? .validating
    }

    public func supersedes(_ previous: Self?) -> Bool {
        guard let previous else { return true }
        return (generated, revision) > (previous.generated, previous.revision)
    }
}
