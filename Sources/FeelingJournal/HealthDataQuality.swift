import Foundation

public enum HealthItem: Hashable, Codable, Sendable {
    case sleep // 睡眠阶段记录
    case workouts // 训练记录
    case metric(HealthMetric) // 独立读取的健康测量项

    public static let all: [Self] = [.sleep, .workouts] + HealthMetric.allCases.map(Self.metric)
}

/// 与旧快照共用一个原子写入文件；旧版没有逐项成功证据，恢复时保留未知。
public struct HealthDataQuality: Codable, Sendable {
    public struct Receipt: Codable, Sendable {
        public let at: Date
        public let observer: Bool
    }

    public private(set) var receipts: [String: Receipt] = [:]
    public private(set) var latestBySource: [HealthMetric: [HealthReading]] = [:]
    public private(set) var cache: HealthSnapshotCache
    public private(set) var failed = Set<HealthItem>()
    public private(set) var lastSuccess: [HealthItem: Date] = [:]

    public init() {
        cache = HealthSnapshotCache(review: HealthReview(), loadedStart: nil, savedAt: .distantPast)
    }

    private enum Keys: CodingKey {
        case receipts // 首次读取的时间与触发途径
        case latestSamples // 旧快照每项仅保留一条原始样本
        case latestBySource // 步数、心率每个来源的最近原始样本
        case failed // 本次失败的项目
        case lastSuccess // 逐项上次读取成功时间
    }

    public init(from decoder: Decoder) throws {
        cache = try HealthSnapshotCache(from: decoder)
        let fields = try decoder.container(keyedBy: Keys.self)
        receipts = try fields.decodeIfPresent([String: Receipt].self, forKey: .receipts) ?? [:]
        if let rows = try fields.decodeIfPresent([HealthMetric: [HealthReading]].self, forKey: .latestBySource) {
            latestBySource = rows
        } else {
            let legacy = try fields.decodeIfPresent([HealthMetric: HealthReading].self, forKey: .latestSamples)
            latestBySource = legacy?.mapValues { [$0] } ?? [:]
        }
        failed = try fields.decodeIfPresent(Set<HealthItem>.self, forKey: .failed) ?? []
        lastSuccess = try fields.decodeIfPresent([HealthItem: Date].self, forKey: .lastSuccess) ?? [:]
    }

    public func encode(to encoder: Encoder) throws {
        try cache.encode(to: encoder)
        var fields = encoder.container(keyedBy: Keys.self)
        try fields.encode(receipts, forKey: .receipts)
        try fields.encode(latestBySource, forKey: .latestBySource)
        try fields.encode(failed, forKey: .failed)
        try fields.encode(lastSuccess, forKey: .lastSuccess)
    }

    public func refreshing(_ fresh: HealthReview, failed: Set<HealthItem>, start: Date,
                           at date: Date, observer: Bool, samples: [HealthReading] = []) -> Self {
        var next = self
        next.failed = failed
        for item in HealthItem.all where !failed.contains(item) {
            next.lastSuccess[item] = date
        }
        guard failed.count < HealthItem.all.count else { return next }
        let merged = HealthReview(
            sleep: failed.contains(.sleep) ? cache.sleep : fresh.sleep,
            readings: fresh.readings.filter { !failed.contains(.metric($0.metric)) }
                + cache.readings.filter { failed.contains(.metric($0.metric)) },
            workouts: failed.contains(.workouts) ? cache.workouts : fresh.workouts
        )
        for metric in [HealthMetric.heartRate, .steps] where !failed.contains(.metric(metric)) {
            let valid = samples.filter { $0.metric == metric && $0.isValid }
            next.latestBySource[metric] = Dictionary(grouping: valid, by: \.sourceKey).values
                .compactMap { $0.max { $0.date < $1.date } }
                .sorted { $0.date > $1.date }
        }
        let receipt = Receipt(at: date, observer: observer)
        next.receipts = [:]
        func keep(_ id: String, _ item: HealthItem) {
            next.receipts[id] = receipts[id] ?? (failed.contains(item) ? nil : receipt)
        }
        for reading in merged.readings { keep(reading.id, .metric(reading.metric)) }
        for reading in next.latestBySource.values.joined() { keep(reading.id, .metric(reading.metric)) }
        for sample in merged.sleep { keep(sample.id.uuidString, .sleep) }
        for workout in merged.workouts { keep(workout.id.uuidString, .workouts) }
        next.cache = HealthSnapshotCache(review: merged, loadedStart: start, savedAt: date)
        return next
    }
}

public extension HealthReview {
    func coveredDays(_ item: HealthItem, in range: Range<Date>, calendar: Calendar) -> Int {
        let dates: [Date]
        switch item {
        case .sleep: dates = sleep.filter { $0.phase.countsAsSleep && $0.end > $0.start }.map(\.end)
        case .workouts: dates = workouts.map(\.start)
        case .metric(let metric): dates = readings.filter { $0.metric == metric }.map(\.date)
        }
        return Set(dates.filter(range.contains).map { calendar.startOfDay(for: $0) }).count
    }
}
