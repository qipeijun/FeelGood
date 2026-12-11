import Foundation

public enum HealthMetric: String, Codable, CaseIterable, Identifiable, Sendable {
    case weight           // 体重，单位 kg
    case bodyFat          // 体脂率，单位 %
    case steps            // 当日步数，单位步
    case restingHeartRate // 静息心率，单位次/分
    case hrv              // HRV SDNN，单位毫秒
    case heartRate        // 实测心率，单位次/分

    public var id: Self { self }
    public var title: String {
        switch self {
        case .weight: "体重"
        case .bodyFat: "体脂率"
        case .steps: "步数"
        case .restingHeartRate: "静息心率"
        case .hrv: "HRV · SDNN"
        case .heartRate: "心率"
        }
    }

    public var unit: String {
        switch self {
        case .weight: "kg"
        case .bodyFat: "%"
        case .steps: "步"
        case .restingHeartRate, .heartRate: "次/分"
        case .hrv: "ms"
        }
    }
}

public struct HealthReading: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let metric: HealthMetric
    public let date: Date
    public let value: Double
    public let source: String
    public let sourceKey: String
    public let isManual: Bool

    public init(
        id: String, metric: HealthMetric, date: Date, value: Double,
        source: String, sourceKey: String? = nil, isManual: Bool = false
    ) {
        self.id = id
        self.metric = metric
        self.date = date
        self.value = value
        self.source = source
        self.sourceKey = sourceKey ?? source
        self.isManual = isManual
    }

    public var isValid: Bool {
        guard value.isFinite else { return false }
        switch metric {
        case .bodyFat: return (0...100).contains(value)
        case .steps: return value >= 0
        default: return value > 0
        }
    }
}

public struct WorkoutReading: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let start: Date
    public let end: Date
    public let duration: TimeInterval
    public let title: String
    public let source: String

    public init(id: UUID, start: Date, end: Date, duration: TimeInterval, title: String, source: String) {
        self.id = id
        self.start = start
        self.end = end
        self.duration = duration
        self.title = title
        self.source = source
    }
}

public struct WeightAveragePoint: Equatable, Sendable {
    public let day: Date
    public let source: String
    public let sourceKey: String
    public let average: Double
    public let count: Int
}

public struct HealthReview: Sendable {
    public let sleep: [SleepSample]
    public let readings: [HealthReading]
    public let workouts: [WorkoutReading]

    public init(sleep: [SleepSample] = [], readings: [HealthReading] = [], workouts: [WorkoutReading] = []) {
        self.sleep = sleep
        var readingIDs = Set<String>()
        self.readings = readings.filter { $0.isValid && readingIDs.insert($0.id).inserted }
        var events = Set<WorkoutEvent>()
        self.workouts = workouts.filter {
            $0.end > $0.start && $0.duration.isFinite && $0.duration > 0 &&
                events.insert(WorkoutEvent(start: $0.start, end: $0.end, title: $0.title)).inserted
        }
    }

    /// 以选定来源每天首次有效称量为代表值，缺测日期从分母排除。
    public func weightAverage(
        endingOn day: Date, sourceKey: String, calendar: Calendar
    ) -> (average: Double, count: Int)? {
        let samples = readings.filter { $0.metric == .weight && $0.sourceKey == sourceKey }
        return Self.weightAverage(endingOn: day, samples: samples, calendar: calendar)
    }

    private static func weightAverage(
        endingOn day: Date, samples: [HealthReading], calendar: Calendar
    ) -> (average: Double, count: Int)? {
        guard let start = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: day)),
              let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: day)) else { return nil }
        var days = Set<Date>()
        let values = samples.filter {
            $0.date >= start && $0.date < end
        }.sorted { lhs, rhs in
            lhs.date == rhs.date ? lhs.id < rhs.id : lhs.date < rhs.date
        }.compactMap { reading in
            days.insert(calendar.startOfDay(for: reading.date)).inserted ? reading.value : nil
        }
        guard !values.isEmpty else { return nil }
        return (values.reduce(0, +) / Double(values.count), values.count)
    }

    /// 每个日期、每个来源各自计算七日均值，没有有效称量的窗口留空。
    public func weightAverages(on days: [Date], calendar: Calendar) -> [WeightAveragePoint] {
        let bySource = Dictionary(grouping: readings.filter { $0.metric == .weight }, by: \.sourceKey)
        return bySource.keys.sorted().flatMap { key -> [WeightAveragePoint] in
            guard let samples = bySource[key], let source = samples.first?.source else { return [] }
            return days.compactMap { day in
                guard let result = Self.weightAverage(endingOn: day, samples: samples, calendar: calendar) else { return nil }
                return WeightAveragePoint(day: day, source: source, sourceKey: key,
                                          average: result.average, count: result.count)
            }
        }
    }

    /// 给心脏指标提供同来源、相近时段的历史描述，原始记录始终可独立回看。
    public func cardiacReference(for reading: HealthReading, calendar: Calendar) -> (median: Double, count: Int)? {
        guard reading.metric == .hrv || reading.metric == .restingHeartRate else { return nil }
        let day = calendar.startOfDay(for: reading.date)
        guard let start = calendar.date(byAdding: .day, value: -28, to: day) else { return nil }
        let hour = calendar.component(.hour, from: reading.date)
        let history = readings.filter {
            $0.metric == reading.metric && $0.sourceKey == reading.sourceKey && $0.date >= start && $0.date < day &&
                abs(calendar.component(.hour, from: $0.date) - hour) <= 1
        }
        let days = Dictionary(grouping: history) { calendar.startOfDay(for: $0.date) }
        guard days.count >= 7 else { return nil }
        let medians = days.values.map { median($0.map(\.value)) }
        return (median(medians), medians.count)
    }

    private func median(_ values: [Double]) -> Double {
        let ordered = values.sorted()
        let middle = ordered.count / 2
        return ordered.count.isMultiple(of: 2) ? (ordered[middle - 1] + ordered[middle]) / 2 : ordered[middle]
    }

    private struct WorkoutEvent: Hashable {
        let start: Date
        let end: Date
        let title: String
    }
}
