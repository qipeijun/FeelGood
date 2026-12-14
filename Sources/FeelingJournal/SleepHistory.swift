import Foundation

public struct SleepHistory: Sendable {
    public enum Reference: Sendable {
        case previous // 前一个起床日，缺失时不向前借用
        case date(Date) // 指定的单晚
        case mean28 // 不含选中日的前 28 个自然日
    }

    public enum Metric: CaseIterable, Sendable {
        case sleep // 夜间实睡
        case core // 核心睡眠
        case deep // 深度睡眠
        case rem // 快速眼动
        case awake // 有证据的清醒时长
        case heart // 夜间心率均值
        case hrv // 夜间 SDNN 均值

        public var unit: String {
            switch self {
            case .heart: "次/分"
            case .hrv: "ms"
            default: "秒"
            }
        }

        func value(_ night: SleepNight, readings: NightReadings?) -> Double? {
            let summary = night.summary
            let matched = readings?.interval == night.interval ? readings : nil
            switch self {
            case .sleep: return night.duration
            case .core: return summary.core > 0 ? summary.core : nil
            case .deep: return summary.deep > 0 ? summary.deep : nil
            case .rem: return summary.rem > 0 ? summary.rem : nil
            case .awake: return summary.awake > 0 ? summary.awake : nil
            case .heart: return matched?.heart?.average
            case .hrv: return matched?.hrv?.average
            }
        }
    }

    public struct Row: Sendable {
        public let current: Double?
        public let reference: Double?
        public let referenceCount: Int
        public var difference: Double? {
            guard let current, let reference else { return nil }
            return current - reference
        }
    }

    public struct Comparison: Sendable {
        public let date: Date
        public let referenceDates: [Date]
        public let currentNight: SleepNight?
        public let referenceNight: SleepNight?
        public let currentEntry: WakingEntry?
        public let referenceEntry: WakingEntry?
        public let rows: [Metric: Row]
    }

    public struct Day: Sendable {
        public let date: Date
        public let duration: TimeInterval?
        public let hasStages: Bool
        public let hasNap: Bool
    }

    private let index: SleepReview
    private let calendar: Calendar

    public init(index: SleepReview, calendar: Calendar) {
        self.index = index
        self.calendar = calendar
    }

    public func month(containing date: Date) -> [Day] {
        guard let start = calendar.dateInterval(of: .month, for: date)?.start,
              let days = calendar.range(of: .day, in: .month, for: date) else { return [] }
        return days.indices.compactMap { i in
            guard let day = calendar.date(byAdding: .day, value: i - days.lowerBound, to: start) else { return nil }
            let sleep = index.day(day, calendar: calendar)
            return Day(date: day, duration: sleep.mainDuration,
                       hasStages: sleep.night?.summary.hasDetailedStages == true,
                       hasNap: sleep.observedNapDuration != nil)
        }
    }

    public func referenceDates(for date: Date, reference: Reference) -> [Date] {
        if case .date(let chosen) = reference { return [calendar.startOfDay(for: chosen)] }
        let count: Int
        if case .mean28 = reference { count = 28 } else { count = 1 }
        let start = calendar.startOfDay(for: date)
        return (1...count).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: start) }
    }

    /// 日期键均为起床日零点；先按夜统计，再按有证据的夜数等权平均。
    public func compare(_ date: Date, against reference: Reference, readings: [Date: NightReadings] = [:],
                        entries: [Date: WakingEntry] = [:]) -> Comparison {
        let key = calendar.startOfDay(for: date)
        let current = index.day(key, calendar: calendar).night
        let dates = referenceDates(for: key, reference: reference)
        let nights = dates.compactMap { day in
            index.day(day, calendar: calendar).night.map { (day, $0) }
        }
        var rows: [Metric: Row] = [:]
        for metric in Metric.allCases {
            let values = nights.compactMap { day, night -> Double? in
                if case .mean28 = reference, metric == .sleep { return night.durationForAverage }
                return metric.value(night, readings: readings[day])
            }
            rows[metric] = Row(current: current.flatMap { metric.value($0, readings: readings[key]) },
                               reference: values.isEmpty ? nil : values.reduce(0, +) / Double(values.count),
                               referenceCount: values.count)
        }
        return Comparison(date: key, referenceDates: dates, currentNight: current,
                          referenceNight: dates.count == 1 ? nights.first?.1 : nil, currentEntry: entries[key],
                          referenceEntry: dates.count == 1 ? dates.first.flatMap { entries[$0] } : nil, rows: rows)
    }
}
