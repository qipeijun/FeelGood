import Foundation

public struct SleepSchedule: Codable, Equatable, Sendable {
    public struct Goal: Codable, Equatable, Sendable {
        // 时长、作息目标及允许偏差均以分钟计，时刻从当地午夜开始计算。
        public var duration: Int?
        public var bedtime: Int?
        public var wake: Int?
        public var regularity: Int?
        public init() {}
    }

    public struct Plan: Codable, Equatable, Sendable {
        public var workdays: Set<Int> = [2, 3, 4, 5, 6]
        public var work = Goal()
        public var rest = Goal()
        public init() {}
    }

    public var plans: [Date: Plan] = [:]
    public var exceptions: [Date: Bool] = [:]
    public init() {}

    public func effectiveDate(_ date: Date) -> Date? {
        plans.keys.filter { $0 <= date }.max()
    }

    public func plan(_ date: Date) -> Plan {
        effectiveDate(date).flatMap { plans[$0] } ?? Plan()
    }

    public func isWork(_ date: Date, calendar: Calendar) -> Bool {
        exceptions[calendar.startOfDay(for: date)] ?? plan(date).workdays.contains(calendar.component(.weekday, from: date))
    }

    public func goal(_ date: Date, calendar: Calendar) -> Goal {
        isWork(date, calendar: calendar) ? plan(date).work : plan(date).rest
    }

    public static func minute(_ date: Date, _ calendar: Calendar) -> Int {
        calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
    }

    public static func clockDifference(_ minute: Int, _ target: Int) -> Int {
        (minute - target + 2160) % 1440 - 720
    }
}

public enum SleepPeriod: String, CaseIterable, Sendable {
    case week7 = "7 天" // 截至所选起床日的最近一周
    case fortnight = "14 天" // 最近两周
    case month28 = "28 天" // 最近四周
    case quarter90 = "90 天" // 滚动九十天
    case week = "本周" // 所选自然周至所选日
    case month = "本月" // 所选自然月至所选日
    case quarter = "本季" // 所选自然季度至所选日
    case year = "本年" // 所选自然年至所选日

    func start(ending date: Date, calendar: Calendar) -> Date {
        let length: Int
        switch self {
        case .week7: length = 7
        case .fortnight: length = 14
        case .month28: length = 28
        case .quarter90: length = 90
        case .week:
            var monday = calendar
            monday.firstWeekday = 2
            return monday.dateInterval(of: .weekOfYear, for: date)?.start ?? date
        case .month: return calendar.dateInterval(of: .month, for: date)?.start ?? date
        case .quarter:
            let month = calendar.component(.month, from: date)
            let first = calendar.dateInterval(of: .month, for: date)?.start ?? date
            return calendar.date(byAdding: .month, value: -((month - 1) % 3), to: first) ?? first
        case .year: return calendar.dateInterval(of: .year, for: date)?.start ?? date
        }
        return calendar.date(byAdding: .day, value: 1 - length, to: date) ?? date
    }
}

public struct SleepTrend: Sendable {
    public struct Day: Identifiable, Sendable {
        public let id: Date
        public let sleep: SleepDay
        public let work: Bool
        public let goal: SleepSchedule.Goal
        public let gap: Double?
        public let onsetOffset: Int?
        public let wakeOffset: Int?
        public let shift: Int?
        public let night: SleepNight?
    }
    public let days: [Day]
    public var shortfall: Double? {
        let valid = days.compactMap(\.gap)
        return valid.isEmpty ? nil : valid.reduce(0,+)
    }
    public var streak: Int { days.reversed().prefix { ($0.gap ?? 0) > 0 }.count }

    public init(index: SleepReview, schedule: SleepSchedule, ending: Date, period: SleepPeriod, calendar: Calendar) {
        let end = calendar.startOfDay(for: ending)
        let start = period.start(ending: end, calendar: calendar)
        let count = calendar.dateComponents([.day], from: start, to: end).day ?? 0
        var previous: DateInterval?
        var rows = [Day]()
        for i in -1...count {
            guard let date = calendar.date(byAdding: .day, value: i, to: start) else { continue }
            let day = index.day(date, calendar: calendar)
            let night = day.night
            defer { previous = day.mainInterval }
            if i < 0 { continue }
            let goal = schedule.goal(date, calendar: calendar)
            let gap: Double?
            if let target = goal.duration, let night, night.gaps.isEmpty {
                gap = max(0, Double(target * 60) - night.duration)
            } else { gap = nil }
            func offset(_ actual: Date?, _ target: Int?) -> Int? {
                guard let actual, let target else { return nil }
                return SleepSchedule.clockDifference(SleepSchedule.minute(actual, calendar), target)
            }
            let shift = previous.flatMap { prior -> Int? in
                guard let a = offset(day.mainInterval?.start, SleepSchedule.minute(prior.start, calendar)),
                      let b = offset(day.mainInterval?.end, SleepSchedule.minute(prior.end, calendar)) else { return nil }
                return max(abs(a), abs(b))
            }
            rows.append(Day(id: date, sleep: day, work: schedule.isWork(date, calendar: calendar),
                            goal: goal, gap: gap, onsetOffset: offset(day.mainInterval?.start, goal.bedtime),
                            wakeOffset: offset(day.mainInterval?.end, goal.wake), shift: shift, night: night))
        }
        days = rows
    }
}

extension SleepTrend {
    public struct Bucket: Identifiable, Sendable {
        public let id: Date
        public let trace: Date
        public let values: [Double]
        public var mean: Double? { values.isEmpty ? nil : values.reduce(0,+) / Double(values.count) }
    }

    /// 与 TrendPlot 使用同一周一分界。缺测仍留槽，选桶后回到最后一个有效起床日。
    public static func buckets(_ days: [Day], period: SleepPeriod, calendar: Calendar,
                               value: (Day) -> Double?) -> [Bucket] {
        var week = calendar
        week.firstWeekday = 2
        let grouped = Dictionary(grouping: days) { day in
            switch period {
            case .quarter, .quarter90: week.dateInterval(of: .weekOfYear, for: day.id)?.start ?? day.id
            case .year: week.dateInterval(of: .month, for: day.id)?.start ?? day.id
            default: day.id
            }
        }
        return grouped.keys.sorted().map { key in
            let rows = grouped[key] ?? []
            let trace = rows.last { value($0) != nil } ?? rows.last
            return Bucket(id: key, trace: trace?.id ?? key, values: rows.compactMap(value))
        }
    }
}
