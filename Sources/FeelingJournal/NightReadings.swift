import Foundation

/// 选中夜晚的逐条测量。保留窗口外各 30 分钟，单独供入睡前和醒来后对照。
public struct NightReadings: Sendable {
    public static let margin: TimeInterval = 30 * 60
    public let interval: DateInterval
    public let failed: Set<HealthMetric>
    public let before: [HealthReading]
    public let after: [HealthReading]
    public let overnight: [HealthReading]

    public struct Statistics: Sendable {
        public let average: Double
        public let minimum: HealthReading
        public let maximum: HealthReading
        public let count: Int

        init?(_ points: [HealthReading]) {
            guard let low = points.min(by: { $0.value < $1.value }),
                  let high = points.max(by: { $0.value < $1.value }) else { return nil }
            average = points.reduce(0) { $0 + $1.value } / Double(points.count)
            minimum = low
            maximum = high
            count = points.count
        }
    }

    public var heart: Statistics? { Statistics(points(.heartRate)) }
    public var hrv: Statistics? { Statistics(points(.hrv)) }

    public init(interval: DateInterval, readings: [HealthReading], failed: Set<HealthMetric> = []) {
        self.interval = interval
        self.failed = failed
        var ids = Set<String>()
        let valid = readings.filter {
            ($0.metric == .heartRate || $0.metric == .hrv) && !failed.contains($0.metric)
                && !$0.isManual && $0.sampleCount == nil && $0.isValid && ids.insert($0.id).inserted
        }.sorted { $0.date == $1.date ? $0.id < $1.id : $0.date < $1.date }
        before = valid.filter { $0.date >= interval.start.addingTimeInterval(-Self.margin) && $0.date < interval.start }
        after = valid.filter { $0.date >= interval.end && $0.date < interval.end.addingTimeInterval(Self.margin) }
        overnight = valid.filter { $0.date >= interval.start && $0.date < interval.end }
    }

    /// 空窗返回空数组，不吸附到相邻时刻。结合 failed 区分读取失败与暂无测量。
    public func points(_ metric: HealthMetric, in window: DateInterval? = nil) -> [HealthReading] {
        let range = window ?? interval
        return overnight.filter { $0.metric == metric && $0.date >= range.start && $0.date < range.end }
    }
}
