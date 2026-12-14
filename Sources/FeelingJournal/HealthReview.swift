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
    /// 日聚合统计时的最低值与最高值（可选，向后兼容旧版 JSON）。
    public let minValue: Double?
    public let maxValue: Double?
    public let sampleCount: Int?

    public init(
        id: String, metric: HealthMetric, date: Date, value: Double,
        source: String, sourceKey: String? = nil, isManual: Bool = false,
        minValue: Double? = nil, maxValue: Double? = nil, sampleCount: Int? = nil
    ) {
        self.id = id
        self.metric = metric
        self.date = date
        self.value = value
        self.source = source
        self.sourceKey = sourceKey ?? source
        self.isManual = isManual
        self.minValue = minValue
        self.maxValue = maxValue
        self.sampleCount = sampleCount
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

/// 本机沙盒持久化的最近一次健康聚合快照（仅用于零跳动冷启动，绝不替代 Apple Health 事实源）。
public struct HealthSnapshotCache: Codable, Equatable, Sendable {
    public let sleep: [SleepSample]
    public let readings: [HealthReading]
    public let workouts: [WorkoutReading]
    public let loadedStart: Date?
    public let savedAt: Date

    public init(review: HealthReview, loadedStart: Date?, savedAt: Date = Date()) {
        self.sleep = review.sleep
        self.readings = review.readings
        self.workouts = review.workouts
        self.loadedStart = loadedStart
        self.savedAt = savedAt
    }

    public var review: HealthReview {
        HealthReview(sleep: sleep, readings: readings, workouts: workouts)
    }
}

public struct HealthReview: Sendable {
    /// 去年同期需要从上一自然年年初读取，另为首日的七日体重均线保留六天。
    public static func requiredStart(for date: Date, calendar: Calendar) -> Date {
        let year = calendar.dateInterval(of: .year, for: date)?.start ?? calendar.startOfDay(for: date)
        let previous = calendar.date(byAdding: .year, value: -1, to: year) ?? year
        return calendar.date(byAdding: .day, value: -6, to: previous) ?? previous
    }

    public let sleep: [SleepSample]
    public let readings: [HealthReading]
    public let workouts: [WorkoutReading]

    public let sleepEdits: SleepEdits

    public init(sleep: [SleepSample] = [], readings: [HealthReading] = [], workouts: [WorkoutReading] = [],
                sleepEdits: SleepEdits = SleepEdits()) {
        self.sleepEdits = sleepEdits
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

    /// 每个日期、每个来源各自计算七日均值，没有有效称量的窗口留空（单次 O(N + D) 滑窗）。
    public func weightAverages(on days: [Date], calendar: Calendar) -> [WeightAveragePoint] {
        let bySource = Dictionary(grouping: readings.filter { $0.metric == .weight }, by: \.sourceKey)
        return bySource.keys.sorted().flatMap { key -> [WeightAveragePoint] in
            guard let samples = bySource[key], let source = samples.first?.source else { return [] }
            // 按日提取同来源首次有效称量，避免每个日期重复全量过滤。
            var firstPerDay: [Date: HealthReading] = [:]
            for item in samples.sorted(by: { $0.date == $1.date ? $0.id < $1.id : $0.date < $1.date }) {
                let d = calendar.startOfDay(for: item.date)
                if firstPerDay[d] == nil {
                    firstPerDay[d] = item
                }
            }
            return days.compactMap { day in
                let endDay = calendar.startOfDay(for: day)
                var sum = 0.0
                var count = 0
                for offset in 0..<7 {
                    guard let cursor = calendar.date(byAdding: .day, value: -offset, to: endDay),
                          let match = firstPerDay[cursor] else { continue }
                    sum += match.value
                    count += 1
                }
                guard count > 0 else { return nil }
                return WeightAveragePoint(day: day, source: source, sourceKey: key,
                                          average: sum / Double(count), count: count)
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

/// 预构建的按日 O(1) 哈希索引，消除视图切换时的主线程全量线性扫描。
public struct HealthDayIndex: Sendable {
    private let readingsByDay: [Date: [HealthReading]]
    private let readingsByMetric: [HealthMetric: [HealthReading]]
    private let stepsByDay: [Date: Double]
    private let workoutsByDay: [Date: [WorkoutReading]]

    public init(health: HealthReview, calendar: Calendar) {
        var byDay: [Date: [HealthReading]] = [:]
        var byMetric: [HealthMetric: [HealthReading]] = [:]
        var steps: [Date: Double] = [:]

        for reading in health.readings {
            let day = calendar.startOfDay(for: reading.date)
            byDay[day, default: []].append(reading)
            byMetric[reading.metric, default: []].append(reading)
            if reading.metric == .steps {
                steps[day, default: 0] += reading.value
            }
        }
        for key in byMetric.keys {
            byMetric[key]?.sort { $0.date < $1.date }
        }

        var wByDay: [Date: [WorkoutReading]] = [:]
        for workout in health.workouts {
            let day = calendar.startOfDay(for: workout.start)
            wByDay[day, default: []].append(workout)
        }
        for key in wByDay.keys {
            wByDay[key]?.sort { $0.start < $1.start }
        }

        readingsByDay = byDay
        readingsByMetric = byMetric
        stepsByDay = steps
        workoutsByDay = wByDay
    }

    public func readings(on day: Date, calendar: Calendar) -> [HealthReading] {
        readingsByDay[calendar.startOfDay(for: day)] ?? []
    }

    public func readings(for metric: HealthMetric) -> [HealthReading] {
        readingsByMetric[metric] ?? []
    }

    public func steps(on day: Date, calendar: Calendar) -> Double? {
        stepsByDay[calendar.startOfDay(for: day)]
    }

    public func workouts(on day: Date, calendar: Calendar) -> [WorkoutReading] {
        workoutsByDay[calendar.startOfDay(for: day)] ?? []
    }
}
