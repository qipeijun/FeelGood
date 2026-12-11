import Foundation

/// 趋势图表时间粒度：周/月按日，季（90天）按周，年（365天）按月。
public enum TrendGranularity: String, Equatable, Sendable {
    case day   // 逐日展示
    case week  // 按自然周聚合
    case month // 按自然月聚合

    public static func recommended(forWindowDays count: Int) -> TrendGranularity {
        if count <= 31 { return .day }
        if count <= 120 { return .week }
        return .month
    }

    public var label: String {
        switch self {
        case .day: "按日"
        case .week: "按周均值"
        case .month: "按月均值"
        }
    }
}

/// 趋势图表分桶数据点（缺测桶不补零，完整保留均值、范围与覆盖天数）。
public struct TrendBucket: Identifiable, Equatable, Sendable {
    public let id: Date
    public let start: Date
    public let end: Date
    public let value: Double
    public let minValue: Double
    public let maxValue: Double
    /// 用于睡眠堆叠柱：例如主睡眠与已确认午睡。
    public let secondaryValue: Double
    public let validDays: Int
    public let totalDays: Int
}

/// 趋势周期的统计摘要（均值、最高、最低与有效覆盖天数）。
public struct PeriodStats: Equatable, Sendable {
    public let average: Double
    public let minValue: Double
    public let maxValue: Double
    public let validDays: Int
    public let totalDays: Int

    public var coverageRatio: Double {
        guard totalDays > 0 else { return 0 }
        return Double(validDays) / Double(totalDays)
    }
}

/// 多周期大数据聚合引擎：把 90 天/365 天数据稳定压到 12–30 个图表桶，防止渲染掉帧。
public enum TrendAggregation {
    /// 聚合睡眠柱状数据（单位：小时，主睡眠 + 已确认午睡分开保留）。
    public static func sleepSeries(
        days: [Date],
        granularity: TrendGranularity,
        sleepOn: (Date) -> SleepDay,
        calendar: Calendar
    ) -> (buckets: [TrendBucket], stats: PeriodStats?) {
        let grouped = groupDays(days, granularity: granularity, calendar: calendar)
        var allDailyTotals: [Double] = []
        var buckets: [TrendBucket] = []

        for group in grouped {
            var mains: [Double] = []
            var naps: [Double] = []
            var totals: [Double] = []
            for day in group.days {
                let snap = sleepOn(day)
                if let total = snap.totalDuration, total > 0 {
                    let totalHours = total / 3600
                    let mainHours = (snap.mainDuration ?? 0) / 3600
                    let napHours = max(0, totalHours - mainHours)
                    totals.append(totalHours)
                    mains.append(mainHours)
                    naps.append(napHours)
                    allDailyTotals.append(totalHours)
                }
            }
            guard !totals.isEmpty else { continue }
            let avgMain = mains.reduce(0, +) / Double(totals.count)
            let avgNap = naps.reduce(0, +) / Double(totals.count)
            buckets.append(TrendBucket(
                id: group.start,
                start: group.start,
                end: group.end,
                value: avgMain,
                minValue: totals.min() ?? (avgMain + avgNap),
                maxValue: totals.max() ?? (avgMain + avgNap),
                secondaryValue: avgNap,
                validDays: totals.count,
                totalDays: group.days.count
            ))
        }

        let stats = makeStats(values: allDailyTotals, totalDays: days.count)
        return (buckets, stats)
    }

    /// 聚合单维健康指标（步数、HRV、静息心率、体重等）。缺测日排除，不补零。
    public static func metricSeries(
        metric: HealthMetric,
        days: [Date],
        granularity: TrendGranularity,
        readings: [HealthReading],
        calendar: Calendar
    ) -> (buckets: [TrendBucket], stats: PeriodStats?) {
        let validDaySet = Set(days.map { calendar.startOfDay(for: $0) })
        var byDay: [Date: [HealthReading]] = [:]
        for item in readings where item.metric == metric {
            let day = calendar.startOfDay(for: item.date)
            if validDaySet.contains(day) {
                byDay[day, default: []].append(item)
            }
        }

        let grouped = groupDays(days, granularity: granularity, calendar: calendar)
        var allDailyValues: [Double] = []
        var buckets: [TrendBucket] = []

        for group in grouped {
            var dailyValues: [Double] = []
            for day in group.days {
                let key = calendar.startOfDay(for: day)
                guard let dayItems = byDay[key], !dayItems.isEmpty else { continue }
                let representative: Double
                if metric == .steps {
                    representative = dayItems.reduce(0) { $0 + $1.value }
                } else if metric == .weight || metric == .bodyFat {
                    representative = dayItems.min { $0.date == $1.date ? $0.id < $1.id : $0.date < $1.date }?.value ?? dayItems[0].value
                } else {
                    representative = dayItems.reduce(0) { $0 + $1.value } / Double(dayItems.count)
                }
                dailyValues.append(representative)
                allDailyValues.append(representative)
            }
            guard !dailyValues.isEmpty else { continue }
            let avg = dailyValues.reduce(0, +) / Double(dailyValues.count)
            buckets.append(TrendBucket(
                id: group.start,
                start: group.start,
                end: group.end,
                value: avg,
                minValue: dailyValues.min() ?? avg,
                maxValue: dailyValues.max() ?? avg,
                secondaryValue: 0,
                validDays: dailyValues.count,
                totalDays: group.days.count
            ))
        }

        let stats = makeStats(values: allDailyValues, totalDays: days.count)
        return (buckets, stats)
    }

    private static func makeStats(values: [Double], totalDays: Int) -> PeriodStats? {
        guard !values.isEmpty else { return nil }
        return PeriodStats(
            average: values.reduce(0, +) / Double(values.count),
            minValue: values.min() ?? values[0],
            maxValue: values.max() ?? values[0],
            validDays: values.count,
            totalDays: totalDays
        )
    }

    private struct DayGroup {
        let start: Date
        let end: Date
        let days: [Date]
    }

    private static func groupDays(_ days: [Date], granularity: TrendGranularity, calendar: Calendar) -> [DayGroup] {
        guard !days.isEmpty else { return [] }
        switch granularity {
        case .day:
            return days.map { day in
                let start = calendar.startOfDay(for: day)
                return DayGroup(start: start, end: start, days: [start])
            }
        case .week:
            var weekCal = calendar
            weekCal.firstWeekday = 2
            var orderedKeys: [Date] = []
            var map: [Date: [Date]] = [:]
            for day in days {
                let start = weekCal.dateInterval(of: .weekOfYear, for: day)?.start ?? calendar.startOfDay(for: day)
                if map[start] == nil { orderedKeys.append(start) }
                map[start, default: []].append(calendar.startOfDay(for: day))
            }
            return orderedKeys.compactMap { key in
                guard let groupDays = map[key], let first = groupDays.first, let last = groupDays.last else { return nil }
                return DayGroup(start: first, end: last, days: groupDays)
            }
        case .month:
            var orderedKeys: [Date] = []
            var map: [Date: [Date]] = [:]
            for day in days {
                let start = calendar.dateInterval(of: .month, for: day)?.start ?? calendar.startOfDay(for: day)
                if map[start] == nil { orderedKeys.append(start) }
                map[start, default: []].append(calendar.startOfDay(for: day))
            }
            return orderedKeys.compactMap { key in
                guard let groupDays = map[key], let first = groupDays.first, let last = groupDays.last else { return nil }
                return DayGroup(start: first, end: last, days: groupDays)
            }
        }
    }
}

/// 28 天个人参考区间落位指示器：把当前读数映射到 0...1 进度条与清晰状态描述。
public struct BaselineGauge: Equatable, Sendable {
    public enum Status: String, Equatable, Sendable {
        case below = "低于个人参考"
        case within = "处于个人参考区间"
        case above = "高于个人参考"
    }

    public let value: Double
    public let band: CardiacRangeBand
    /// 指示点在整条轨道（比参考带左右各扩展 50%）上的归一化位置 0.0...1.0。
    public let normalizedPosition: Double
    /// 个人参考带起止位置（0.0...1.0）。
    public let bandStart: Double
    public let bandEnd: Double
    public let status: Status

    public static func build(value: Double, band: CardiacRangeBand) -> BaselineGauge {
        let span = max(1, band.upper - band.lower)
        let pad = span * 0.65
        let domainMin = band.lower - pad
        let domainMax = band.upper + pad
        let total = max(1, domainMax - domainMin)

        let pos = min(1.0, max(0.0, (value - domainMin) / total))
        let start = min(1.0, max(0.0, (band.lower - domainMin) / total))
        let end = min(1.0, max(0.0, (band.upper - domainMin) / total))

        let status: Status
        if value < band.lower {
            status = .below
        } else if value > band.upper {
            status = .above
        } else {
            status = .within
        }
        return BaselineGauge(
            value: value,
            band: band,
            normalizedPosition: pos,
            bandStart: start,
            bandEnd: end,
            status: status
        )
    }
}

/// 周报 7 天四维节律矩阵：一屏总览睡眠、自觉压力、心情与活动整周节奏。
public struct WeeklyRhythmDay: Identifiable, Equatable, Sendable {
    public let day: Date
    public let sleepDuration: TimeInterval?
    public let pressure: Feeling?
    public let mood: Feeling?
    public let steps: Double?
    public let hasWorkout: Bool

    public var id: Date { day }

    public static func buildWeek(
        days: [Date],
        sleepOn: (Date) -> SleepDay,
        dayIndex: HealthDayIndex,
        entries: [FeelingEntry],
        calendar: Calendar
    ) -> [WeeklyRhythmDay] {
        days.map { day in
            let dayEntries = entries.filter { calendar.isDate($0.occurredAt, inSameDayAs: day) }
            let pressure = dayEntries
                .filter { $0.feeling.descriptor.kind == .pressure }
                .max { $0.occurredAt < $1.occurredAt }?.feeling
            let moodEntries = dayEntries.filter { $0.feeling.descriptor.kind == .mood }
            let mood = moodEntries.last(where: { $0.allDay == true })?.feeling
                ?? moodEntries.max { $0.occurredAt < $1.occurredAt }?.feeling
            let steps = dayIndex.steps(on: day, calendar: calendar)
            let hasWorkout = !dayIndex.workouts(on: day, calendar: calendar).isEmpty
            return WeeklyRhythmDay(
                day: day,
                sleepDuration: sleepOn(day).totalDuration,
                pressure: pressure,
                mood: mood,
                steps: steps,
                hasWorkout: hasWorkout
            )
        }
    }
}
