import Foundation

public enum StressMetric: String, Codable, Sendable {
    case pulse // 心率，次/分
    case sdnn // 心率变异性，毫秒
}

public enum StressContext: String, Codable, Sendable {
    case still // 已确认静止
    case unknown // 无法判断活动状态
    case exercise // 运动或活动明显
    case recovery // 运动恢复期
    case asleep // 睡眠期间
    case practice // 呼吸等练习期间
}

public enum StressGap: String, Codable, Sendable {
    case unknown // 缺少可靠的心率或情境
    case exercise // 运动排除
    case recovery // 恢复期排除
    case asleep // 睡眠排除
    case practice // 练习排除
    case baseline // 可比历史不足
    case mixedSources // 不同设备在同一窗口重叠
}

public enum StressModel: String, Codable, Sendable {
    case combined // A：心率及同窗 SDNN
    case pulseOnly // B：静止心率
}

public enum StressTier: String, Codable, Sendable {
    case relaxed // 放松候选
    case steady // 平稳候选
    case elevated // 偏高候选
    case veryHigh // 很高候选
}

public struct StressSample: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public let source: String
    public let metric: StressMetric
    public let value: Double
    public let measured: Date
    public let received: Date
    public let context: StressContext

    public init(id: UUID, source: String, metric: StressMetric, value: Double,
                measured: Date, received: Date, context: StressContext) {
        self.id = id
        self.source = source
        self.metric = metric
        self.value = value
        self.measured = measured
        self.received = received
        self.context = context
    }

    func observed(at time: Date, context: StressContext? = nil) -> Self {
        Self(id: id, source: source, metric: metric, value: value, measured: measured,
             received: time, context: context ?? self.context)
    }
}

public struct StressReference: Codable, Sendable, Equatable {
    public let availableAt: Date
    public let days: Int
    public let median: Double
    public let rank: Double
    public let dates: [Date]
}

public struct StressAssessment: Identifiable, Codable, Sendable, Equatable {
    public let id: Date
    public let samples: [StressSample]
    public let pulseReference: StressReference?
    public let sdnnReference: StressReference?
    public let unavailable: StressGap?
    public var sampleIDs: [UUID] { samples.map(\.id) }
    public var source: String { samples[0].source }
    public var measured: Date { samples[samples.count - 1].measured }
    public var received: Date {
        max(samples.map(\.received).max() ?? measured, pulseReference?.availableAt ?? .distantPast,
            sdnnReference?.availableAt ?? .distantPast)
    }
    public var late: Bool { received > id.addingTimeInterval(StressReplay.seconds) }
    public var model: StressModel? {
        guard unavailable == nil else { return nil }
        return sdnnReference == nil ? .pulseOnly : .combined
    }

    // 仅供离线分布和敏感性实验。两种模型独立分档，不将缺少的 HRV 代为零。
    public var pulseCandidate: StressTier? {
        guard let p = pulseReference?.rank else { return nil }
        if p >= 0.95 { return .veryHigh }
        if p >= 0.9 { return .elevated }
        return p <= 0.25 ? .relaxed : .steady
    }

    public var candidate: StressTier? {
        guard let p = pulseReference?.rank else { return nil }
        guard let v = sdnnReference?.rank else { return pulseCandidate }
        if p >= 0.9 && v <= 0.1 { return .veryHigh }
        if p >= 0.75 && v < 0.5 { return .elevated }
        if p <= 0.25 && v >= 0.75 { return .relaxed }
        return .steady
    }

    public static let researchVersion = "replay-v1"
    // 旧日志缺少版本时保持 nil，不继承本次安装的放行资格。
    public internal(set) var modelVersion: String? = Self.researchVersion

    public var releaseScope: StressReleaseScope? {
        guard let model, modelVersion == Self.researchVersion else { return nil }
        return .init(source: source, model: model, context: .still, version: Self.researchVersion)
    }

    func tier(using gate: StressReleaseGate) -> StressTier? {
        guard let releaseScope, gate.allowsDisplay(releaseScope) else { return nil }
        return candidate
    }

    /// 每次读取重新核对组合，避免撤销后沿用缓存的档位。
    public var publishedTier: StressTier? { tier(using: .production) }
}

private func median(_ values: [Double]) -> Double {
    let sorted = values.sorted()
    let mid = sorted.count / 2
    return sorted.count.isMultiple(of: 2) ? sorted[mid - 1] / 2 + sorted[mid] / 2 : sorted[mid]
}

private struct StressWindow {
    let start: Date
    let samples: [StressSample]

    var gap: StressGap? {
        if samples.contains(where: { $0.context == .exercise }) { return .exercise }
        if samples.contains(where: { $0.context == .recovery }) { return .recovery }
        if samples.contains(where: { $0.context == .asleep }) { return .asleep }
        if samples.contains(where: { $0.context == .practice }) { return .practice }
        if Set(samples.map(\.source)).count > 1 { return .mixedSources }
        if !samples.contains(where: { $0.metric == .pulse && $0.context == .still }) { return .unknown }
        return nil
    }

    var values: [StressSample] {
        samples.filter { $0.metric == .sdnn || $0.context == .still }
    }
}

private struct StressBaseline {
    let calendar: Calendar
    var history: [String: [Date: [StressSample]]] = [:]

    mutating func add(_ window: StressWindow) {
        guard window.gap == nil else { return }
        let day = calendar.startOfDay(for: window.start)
        history[window.samples[0].source, default: [:]][day, default: []].append(contentsOf: window.values)
    }

    func assess(_ window: StressWindow, asOf: Date) -> StressAssessment {
        let start = window.start
        func gap(_ reason: StressGap) -> StressAssessment {
            StressAssessment(id: start, samples: window.samples, pulseReference: nil,
                             sdnnReference: nil, unavailable: reason)
        }
        if let reason = window.gap { return gap(reason) }
        let values = window.values
        let source = values[0].source
        let today = calendar.startOfDay(for: start)
        let hour = calendar.component(.hour, from: start)
        let cutoff = min(asOf, start.addingTimeInterval(StressReplay.seconds))
        var days: [Date: [StressSample]] = [:]
        for offset in 1...28 {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today),
                  let records = history[source]?[day] else { continue }
            days[day] = records.filter {
                $0.received <= cutoff && abs(calendar.component(.hour, from: $0.measured) - hour) <= 1
            }
        }
        func reference(_ metric: StressMetric) -> StressReference? {
            let current = values.filter { $0.metric == metric }.map(\.value)
            guard !current.isEmpty else { return nil }
            let target = median(current)
            let byDay = days.compactMapValues { records -> Double? in
                let points = records.filter { $0.metric == metric }.map(\.value)
                return points.isEmpty ? nil : median(points)
            }
            let past = Array(byDay.values)
            guard past.count >= 7, Set(past).count > 1 else { return nil }
            let rank = past.reduce(0.0) { $0 + ($1 < target ? 1 : $1 == target ? 0.5 : 0) } / Double(past.count)
            guard let available = days.values.joined().filter({ $0.metric == metric }).map(\.received).max() else {
                return nil
            }
            return StressReference(availableAt: available, days: past.count, median: median(past),
                                   rank: rank, dates: byDay.keys.sorted())
        }
        guard let pulse = reference(.pulse) else { return gap(.baseline) }
        return StressAssessment(id: start, samples: values, pulseReference: pulse,
                                sdnnReference: reference(.sdnn), unavailable: nil)
    }
}

/// 按半开区间回放。包含晚到记录的历史结果不能用于即时提醒。
public struct StressReplay: Sendable {
    public static let seconds: TimeInterval = 900
    static func windowStart(_ date: Date) -> Date {
        Date(timeIntervalSince1970: floor(date.timeIntervalSince1970 / seconds) * seconds)
    }
    public let records: [StressAssessment]
    public let slots: Int
    public var onTimeCombined: Int { records.filter { !$0.late && $0.model == .combined }.count }
    public var onTimePulseOnly: Int { records.filter { !$0.late && $0.model == .pulseOnly }.count }
    public var missing: Int { slots - records.count }
    public let duplicates: Int
    public var late: Int { records.filter(\.late).count }
    public var exclusions: [StressGap: Int] {
        Dictionary(grouping: records.compactMap(\.unavailable), by: { $0 }).mapValues(\.count)
    }

    /// 只对同设备、同窗都有两种候选的留出日期做比较，不将一致率当成准确率。
    public func comparisons(from holdout: Date, source: String) -> [(id: Date, a: StressTier, b: StressTier)] {
        records.compactMap { row in
            guard row.id >= holdout, !row.late, row.source == source, row.model == .combined,
                  let a = row.candidate, let b = row.pulseCandidate else { return nil }
            return (row.id, a, b)
        }
    }

    public init(samples: [StressSample], interval: DateInterval, asOf: Date, calendar: Calendar) {
        let width = Self.seconds
        let end = max(interval.start, min(interval.end, asOf))
        let first = Self.windowStart(interval.start)
        slots = end > interval.start ? Int(ceil(end.timeIntervalSince(first) / width)) : 0
        let begin = calendar.date(byAdding: .day, value: -28, to: calendar.startOfDay(for: interval.start)) ?? interval.start
        var seen = Set<UUID>()
        let candidates = samples.filter {
            $0.value.isFinite && $0.value > 0 && !$0.source.trimmingCharacters(in: .whitespaces).isEmpty && $0.measured >= begin &&
            $0.measured < end && $0.received >= $0.measured && $0.received <= asOf
        }.sorted { $0.received < $1.received }
        let valid = candidates.filter { seen.insert($0.id).inserted }
        duplicates = candidates.count - valid.count
        let groups = Dictionary(grouping: valid.filter { $0.measured < first || $0.measured >= interval.start }) {
            Self.windowStart($0.measured)
        }
        var baseline = StressBaseline(calendar: calendar)
        var result: [StressAssessment] = []
        for start in groups.keys.sorted() {
            let bucket = groups[start]!
            let sources = Set(bucket.filter { $0.metric == .pulse }.map(\.source))
            let comparable = sources.count == 1 ? bucket.filter { sources.contains($0.source) } : bucket
            let window = StressWindow(start: start, samples: comparable.sorted {
                ($0.measured, $0.id.uuidString) < ($1.measured, $1.id.uuidString)
            })
            if start >= first { result.append(baseline.assess(window, asOf: asOf)) }
            baseline.add(window)
        }
        records = result
    }
}
