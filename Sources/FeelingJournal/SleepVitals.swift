import Foundation

public enum SleepVital: String, Sendable, Codable, CaseIterable {
    case respiration = "呼吸频率" // 次/分
    case oxygen = "血氧" // 百分比
    case temperature = "手腕温度" // 摄氏度
    public var unit: String {
        switch self {
        case .respiration: "次/分"
        case .oxygen: "%"
        case .temperature: "℃"
        }
    }

    public func displayValue(_ raw: Double) -> Double { self == .oxygen ? raw * 100 : raw }
}

public struct SleepVitalPoint: Identifiable, Sendable {
    public let id: UUID
    public let date: Date
    public let value: Double
    public let source: String
    public let sourceName: String

    public init(id: UUID, date: Date, value: Double, source: String, sourceName: String? = nil) {
        self.id = id
        self.date = date
        self.value = value
        self.source = source
        self.sourceName = sourceName ?? source
    }
}

public struct SleepVitals: Sendable {
    public let metric: SleepVital
    public let points: [SleepVitalPoint]

    public init(metric: SleepVital, points: [SleepVitalPoint]) {
        self.metric = metric
        var seen = Set<UUID>()
        self.points = points.filter {
            $0.value.isFinite && $0.value > 0 && (metric != .oxygen || $0.value <= 100) && seen.insert($0.id).inserted
        }.sorted { $0.date < $1.date }
    }

    public func samples(in range: DateInterval) -> [SleepVitalPoint] {
        var from = points.startIndex
        var end = points.endIndex
        while from < end {
            let middle = (from + end) / 2
            if points[middle].date < range.start { from = middle + 1 } else { end = middle }
        }
        return Array(points[from...].prefix { $0.date < range.end })
    }

    public func statistics(in range: DateInterval) -> (mean: Double, min: Double, max: Double, count: Int)? {
        let values = samples(in: range).map(\.value)
        guard let low = values.min(), let high = values.max() else { return nil }
        return (values.reduce(0,+) / Double(values.count), low, high, values.count)
    }

    /// 只用调用方提供的过去 28 天同源有效夜，每晚等权。混合来源与不足 7 晚不输出偏移。
    public func deviation(in range: DateInterval, history: [DateInterval]) -> Double? {
        let current = samples(in: range)
        guard let key = current.first?.source, current.allSatisfy({ $0.source == key }),
              let mean = statistics(in: range)?.mean else { return nil }
        let earlier = Set(history).filter { $0.end <= range.start }.sorted().suffix(28)
        let values = earlier.compactMap { span -> Double? in
            let matched = samples(in: span).filter { $0.source == key }
            return matched.isEmpty ? nil : matched.reduce(0) { $0 + $1.value } / Double(matched.count)
        }
        guard values.count >= 7 else { return nil }
        return mean - values.reduce(0,+) / Double(values.count)
    }
}
