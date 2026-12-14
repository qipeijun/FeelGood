import Foundation

public enum ComparisonMetric: CaseIterable, Hashable, Sendable {
    case weight // 体重
    case steps // 每日步数
    case sleep // 睡眠总时长
    case hrv // 心率变异性
    case restingHeartRate // 静息心率
    case goodMood // 好心情日占心情记录日比例
    case highPressure // 高压力日占自觉压力记录日比例

    public var unit: String {
        switch self {
        case .weight: "kg"
        case .steps: "步"
        case .sleep: "秒"
        case .hrv: "ms"
        case .restingHeartRate: "次/分"
        case .goodMood, .highPressure: "%"
        }
    }
}

public enum ComparisonPeriod: CaseIterable, Hashable, Sendable {
    case week // 周一开始的自然周
    case month // 自然月
    case quarter // 连续 90 天
    case year // 自然年
}

/// 以自然周期起点翻页，避免从月末进入短月后日期逐次偏移。
public struct CalendarPeriodPage {
    public let interval: DateInterval
    public let previous: Date?
    public let next: Date?

    public init?(component: Calendar.Component, date: Date, now: Date, calendar: Calendar) {
        var cal = calendar
        cal.firstWeekday = 2
        guard let page = cal.dateInterval(of: component, for: min(date, now)) else { return nil }
        interval = page
        previous = cal.date(byAdding: component, value: -1, to: page.start)
        if page.end > now {
            next = nil
        } else {
            next = cal.isDate(page.end, equalTo: now, toGranularity: component) ? now : page.end
        }
    }
}

public struct ComparisonSample: Equatable, Sendable {
    public let weightSource: String?
    public let days: Range<Date>
    public let totalDays: Int
    public let validDays: Int
    public let average: Double?
}

public struct ComparisonChange: Equatable, Sendable {
    public let label: String
    public let reference: ComparisonSample
    public let difference: Double?
    public let percent: Double?
    public let isImprovement: Bool?
}

public struct PeriodComparison: Equatable, Sendable {
    public let includesToday: Bool
    public let metric: ComparisonMetric
    public let period: ComparisonPeriod
    public let current: ComparisonSample
    public let previous: ComparisonChange
    public let secondary: ComparisonChange
}

public struct PeriodComparisonIndex: Sendable {
    public let now: Date
    public let calendar: Calendar
    public let latestWeight: HealthReading?
    private let weights: [HealthReading]
    private var weightValues: [String: [Date: Double]] = [:]
    private var values: [ComparisonMetric: [Date: Double]] = [:]
    private var completeNights: [Date: TimeInterval] = [:]
    private(set) var nights: [Date: TimeInterval] = [:]
    private var moods: [Date: Feeling] = [:]

    public func mood(on date: Date) -> Feeling? {
        moods[calendar.startOfDay(for: date)]
    }

    public init(health: HealthReview, entries: [FeelingEntry], naps: [Nap] = [], now: Date, calendar: Calendar) {
        self.now = now
        self.calendar = calendar
        weights = health.readings.filter { $0.metric == .weight && $0.date <= now }
            .sorted { ($0.date, $0.id) > ($1.date, $1.id) }
        latestWeight = weights.first
        // 倒序覆盖为同秤当天首次称重，原始日期列表则保留所有来源。
        for reading in weights {
            weightValues[reading.sourceKey, default: [:]][calendar.startOfDay(for: reading.date)] = reading.value
        }
        let daily = Dictionary(grouping: health.readings.filter { $0.date <= now }) {
            calendar.startOfDay(for: $0.date)
        }
        for (day, readings) in daily {
            for (metric, group) in Dictionary(grouping: readings, by: \.metric) {
                switch metric {
                case .steps:
                    values[.steps, default: [:]][day] = group.reduce(0) { $0 + $1.value }
                case .weight:
                    values[.weight, default: [:]][day] = group.min {
                        $0.date == $1.date ? $0.id < $1.id : $0.date < $1.date
                    }?.value
                case .restingHeartRate, .hrv:
                    let key: ComparisonMetric = metric == .hrv ? .hrv : .restingHeartRate
                    values[key, default: [:]][day] = group.reduce(0) { $0 + $1.value } / Double(group.count)
                case .bodyFat, .heartRate: break
                }
            }
        }
        let samples = health.sleep.filter { $0.end <= now }
        let naps = naps.filter { $0.end <= now }
        let sleep = SleepReview(samples: samples, naps: naps, calendar: calendar, edits: health.sleepEdits)
        let dates = sleep.resolutions.compactMap { $0.selected?.end }
        for day in Set((dates + naps.map(\.end)).map(calendar.startOfDay(for:))) {
            let result = sleep.day(day, calendar: calendar)
            values[.sleep, default: [:]][day] = result.totalDuration
            nights[day] = result.mainDuration
            completeNights[day] = result.night?.durationForAverage
        }
        // 全天心情优先；同类即时感受以最后一次为准。
        let reports = Self.currentEntries(entries, now: now)
        for (day, group) in Dictionary(grouping: reports, by: { calendar.startOfDay(for: $0.occurredAt) }) {
            let moods = group.filter { $0.feeling.descriptor.kind == .mood }
            if let mood = moods.last(where: { $0.allDay == true }) ?? moods.last {
                self.moods[day] = mood.feeling
                values[.goodMood, default: [:]][day] = [.happy, .veryHappy].contains(mood.feeling) ? 100 : 0
            }
            if let pressure = group.last(where: { $0.feeling.descriptor.kind == .pressure }) {
                values[.highPressure, default: [:]][day] = pressure.feeling == .pressureHigh ? 100 : 0
            }
        }
    }

    /// 订正可能改变发生日期或维度，先确定有效版本，再归档到自然日。
    static func currentEntries(_ entries: [FeelingEntry], now: Date) -> [FeelingEntry] {
        var latest: [UUID: FeelingEntry] = [:]
        for entry in entries where entry.recordedAt <= now {
            if let previous = latest[entry.id], previous.recordedAt > entry.recordedAt { continue }
            latest[entry.id] = entry
        }
        return latest.values.filter { $0.occurredAt <= now }.sorted {
            if $0.occurredAt == $1.occurredAt && $0.recordedAt == $1.recordedAt {
                return $0.id.uuidString < $1.id.uuidString
            }
            return $0.occurredAt == $1.occurredAt ? $0.recordedAt < $1.recordedAt : $0.occurredAt < $1.occurredAt
        }
    }

    /// 昨夜卡片仅比较主睡眠；不改变其他报告中包含午睡的全天总量。
    func mainSleepComparison() -> PeriodComparison {
        nightIndex.comparison(.sleep, period: .week, containing: now)
    }

    var nightIndex: Self {
        var overnight = self
        overnight.values[.sleep] = completeNights
        return overnight
    }

    /// 图表原始日值保留当天进行中的步数。
    public func value(_ metric: ComparisonMetric, on day: Date, weightSource: String? = nil) -> Double? {
        let start = calendar.startOfDay(for: day)
        if metric == .weight, let weightSource { return weightValues[weightSource]?[start] }
        return values[metric]?[start]
    }

    func sample(_ metric: ComparisonMetric, days: Range<Date>, weightSource: String? = nil) -> ComparisonSample {
        let today = calendar.startOfDay(for: now)
        let stop = metric == .steps ? today : calendar.date(byAdding: .day, value: 1, to: today)!
        let end = max(days.lowerBound, min(days.upperBound, stop))
        let count = calendar.dateComponents([.day], from: days.lowerBound, to: end).day!
        // 当前周期最后一次称重决定对照来源，后续换秤不影响历史周期。
        let source = metric == .weight ? (weightSource ?? weights.first { days.contains($0.date) }?.sourceKey) : nil
        let valid = (0..<count).compactMap { offset in
            value(metric, on: calendar.date(byAdding: .day, value: offset, to: days.lowerBound)!, weightSource: source)
        }
        let average = valid.isEmpty ? nil : valid.reduce(0, +) / Double(valid.count)
        return ComparisonSample(weightSource: source, days: days.lowerBound..<end, totalDays: count,
                                validDays: valid.count, average: average)
    }

    /// 年报与修订记录对齐最后纳入日，避免闰年 2 月 28 日的下一天回推后改变覆盖。
    public static func previousYear(for days: Range<Date>, calendar: Calendar) -> Range<Date> {
        let start = calendar.date(byAdding: .year, value: -1, to: days.lowerBound)!
        guard !days.isEmpty else { return start..<start }
        let last = calendar.date(byAdding: .day, value: -1, to: days.upperBound)!
        let priorLast = calendar.date(byAdding: .year, value: -1, to: last)!
        return start..<calendar.date(byAdding: .day, value: 1, to: priorLast)!
    }

    public func comparison(_ metric: ComparisonMetric, period: ComparisonPeriod,
                           containing date: Date, minimumDays: Int = 1) -> PeriodComparison {
        let year = calendar.dateInterval(of: .year, for: date)!
        func offset(_ date: Date, _ component: Calendar.Component, _ count: Int) -> Date {
            calendar.date(byAdding: component, value: count, to: date)!
        }
        let current: ComparisonSample
        let prior: Range<Date>
        let label: String
        switch period {
        case .week:
            var weekCalendar = calendar
            weekCalendar.firstWeekday = 2
            let week = weekCalendar.dateInterval(of: .weekOfYear, for: date)!
            current = sample(metric, days: week.start..<week.end)
            prior = offset(week.start, .day, -7)..<week.start
            label = "较上周"
        case .month:
            let month = calendar.dateInterval(of: .month, for: date)!
            current = sample(metric, days: month.start..<month.end)
            prior = offset(month.start, .month, -1)..<month.start
            label = "较上月"
        case .quarter:
            let last = calendar.startOfDay(for: date)
            let end = metric == .steps && calendar.isDate(date, inSameDayAs: now) ? last : offset(last, .day, 1)
            let start = offset(end, .day, -90)
            current = sample(metric, days: start..<end)
            prior = offset(start, .day, -90)..<start
            label = "较前90天"
        case .year:
            current = sample(metric, days: year.start..<year.end)
            prior = Self.previousYear(for: current.days, calendar: calendar)
            label = "较去年同期"
        }

        func change(_ label: String, _ range: Range<Date>) -> ComparisonChange {
            let reference = sample(metric, days: range, weightSource: current.weightSource)
            guard current.validDays >= minimumDays, reference.validDays >= minimumDays,
                  let value = current.average, let base = reference.average else {
                return ComparisonChange(label: label, reference: reference, difference: nil,
                                        percent: nil, isImprovement: nil)
            }
            // 周报的上周对照采用实际天数，全年参照仍然使用占比。
            let useDays = metric == .highPressure && period == .week && range == prior
            let numerator = useDays ? (value * Double(current.validDays) / 100).rounded() : value
            let denominator = useDays ? (base * Double(reference.validDays) / 100).rounded() : base
            let difference = numerator - denominator
            let percent = denominator == 0 ? nil : difference / denominator * 100
            let improvement: Bool? = switch metric {
            case .weight: nil
            case .highPressure, .restingHeartRate: difference < 0
            default: difference > 0
            }
            return ComparisonChange(label: label, reference: reference, difference: difference,
                                    percent: percent?.isFinite == true ? percent : nil,
                                    isImprovement: metric.displayChange(difference) == 0 ? nil : improvement)
        }
        let secondary: ComparisonChange
        if period == .week || period == .month {
            let cutoff = max(year.start, min(year.end, current.days.upperBound))
            secondary = change("较今年均", year.start..<cutoff)
        } else {
            secondary = change("较年初首月", year.start..<offset(year.start, .month, 1))
        }
        let includesToday: Bool
        switch period {
        case .week:
            var monday = calendar
            monday.firstWeekday = 2
            includesToday = monday.isDate(date, equalTo: now, toGranularity: .weekOfYear)
        case .month: includesToday = calendar.isDate(date, equalTo: now, toGranularity: .month)
        case .quarter: includesToday = calendar.isDate(date, inSameDayAs: now)
        case .year: includesToday = calendar.isDate(date, equalTo: now, toGranularity: .year)
        }
        return PeriodComparison(includesToday: includesToday, metric: metric, period: period, current: current,
                                previous: change(label, prior), secondary: secondary)
    }
}
