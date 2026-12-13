import Foundation

/// 趋势选点、日历和报告都用自然日回查同一份原始依据。
public struct HealthNarrative: Sendable {
    public struct Day: Sendable, Equatable {
        public let date: Date
        public let readings: [HealthReading]
        public let pulse: ClosedRange<Double>?
        public let hrvReference: CardiacRangeBand?
        public let estimates: [Date: StressTier]
        public let entries: [FeelingEntry]
        public let sleep: SleepDay
        public let steps: Double?
        public let workouts: [WorkoutReading]

        /// 只对照当天最后一次测量与同来源、相近时段的历史记录。
        public var heartbeatSummary: String? {
            guard let latest = readings.last(where: { $0.metric == .hrv }) else { return nil }
            return hrvReference?.heartbeatSummary(for: latest.value) ?? "还不能比较"
        }

        public var explanation: [String] {
            func feeling(_ kind: FeelingKind) -> String {
                guard let entry = entries.last(where: { $0.feeling.descriptor.kind == kind }) else {
                    return "没有\(kind.title)记录"
                }
                return "\(kind.title)\(entry.feeling.descriptor.title)" + (entry.note.isEmpty ? "" : "：「\(entry.note)」")
            }
            let cardiac = pulse.map { "心率 \($0.lowerBound.formatted()) 至 \($0.upperBound.formatted()) 次/分" } ?? "缺少心率记录"
            let hrv = readings.last { $0.metric == .hrv }.map { "心跳节奏（HRV）\($0.value.formatted()) ms" } ?? "没有心跳节奏记录"
            let reference = hrvReference.map {
                "此前 28 天有 \($0.dayCount) 个同来源相近时段的有效日，个人参考区间 \($0.lower.formatted()) 至 \($0.upper.formatted()) ms"
            } ?? "还没有足够的记录来和平时比较"
            let stress = estimates.isEmpty ? "没有可展示的压力估算，单项读数不能代替情境判断" : "另有 \(estimates.count) 次生理估算"
            let body = [HealthMetric.weight, .bodyFat].map { metric in
                readings.last { $0.metric == metric }.map { "\(metric.title) \($0.value.formatted()) \(metric.unit)（\($0.source)）" }
                    ?? "没有\(metric.title)记录"
            }
            let main = sleep.mainDuration.map { "主睡眠 \(Int($0 / 60)) 分钟" } ?? "没有主睡眠记录"
            let total = sleep.totalDuration.map { "全天睡眠 \(Int($0 / 60)) 分钟" } ?? "全天睡眠未知"
            let confirmed = sleep.naps.count { $0.status == .confirmed }
            let activity = steps.map { "日常活动 \($0.formatted()) 步" } ?? "没有步数记录"
            let training = workouts.isEmpty ? "没有训练记录" : "训练 \(workouts.count) 次"
            return [
                feeling(.mood),
                "\(feeling(.pressure))。\(cardiac)，\(hrv)。\(reference)。\(stress)。",
                body.joined(separator: "，"),
                "\(main)，\(total)。午睡已确认 \(confirmed) 次，待确认 \(sleep.naps.count - confirmed) 次。",
                "\(activity)，\(training)。"
            ]
        }
    }

    public struct Weighings: Sendable {
        public let sourceKey: String
        public let points: [HealthReading]
        public var validDays: Int { points.count }
        public var difference: Double? {
            guard points.count > 1, let first = points.first, let last = points.last else { return nil }
            return last.value - first.value
        }
    }

    let index: PeriodComparisonIndex
    let daily: HealthDayIndex
    let sleep: SleepReview
    let entries: [FeelingEntry]
    let reportDate: Date
    let assessments: [StressAssessment]

    /// 只返回变化日期；重新打开时一律查询当前记录，不保留被删原话。
    public func changedDays(since previous: Self, period: ComparisonPeriod) -> [Date] {
        let current = index.comparison(.sleep, period: period, containing: reportDate).current
        return (0..<current.totalDays).compactMap {
            index.calendar.date(byAdding: .day, value: $0, to: current.days.lowerBound)
        }.filter { day($0) != previous.day($0) }
    }

    public func day(_ date: Date) -> Day {
        let calendar = index.calendar
        let start = calendar.startOfDay(for: date)
        func matches(_ time: Date) -> Bool { calendar.isDate(time, inSameDayAs: start) }
        let readings = daily.readings(on: start, calendar: calendar).sorted { ($0.date, $0.id) < ($1.date, $1.id) }
        let pulse = readings.filter { $0.metric == .heartRate }
        let low = pulse.map { $0.minValue ?? $0.value }.min()
        let high = pulse.map { $0.maxValue ?? $0.value }.max()
        var range: ClosedRange<Double>?
        if let low, let high, low <= high { range = low...high }
        var band: CardiacRangeBand?
        if let last = readings.last(where: { $0.metric == .hrv }),
           let yesterday = calendar.date(byAdding: .day, value: -1, to: start) {
            let hour = calendar.component(.hour, from: last.date)
            let history = (1...28).compactMap { calendar.date(byAdding: .day, value: -$0, to: start) }
                .flatMap { daily.readings(on: $0, calendar: calendar) }
                .filter { $0.metric == .hrv && $0.sourceKey == last.sourceKey && abs(calendar.component(.hour, from: $0.date) - hour) <= 1 }
            band = CardiacRangeBand.build(metric: .hrv, endingOn: yesterday, readings: history, calendar: calendar)
        }
        var published: [Date: StressTier] = [:]
        for row in assessments where matches(row.measured) && row.received <= index.now && row.measured <= index.now {
            published[row.measured] = row.publishedTier
        }
        return Day(date: start, readings: readings, pulse: range, hrvReference: band, estimates: published,
                   entries: entries.filter { matches($0.occurredAt) }, sleep: sleep.day(start, calendar: calendar),
                   steps: daily.steps(on: start, calendar: calendar), workouts: daily.workouts(on: start, calendar: calendar))
    }

    /// 按来源分线，每个有效日只用首次称量，单日不推断变化。
    public func body(_ metric: HealthMetric, period: ComparisonPeriod) -> [Weighings] {
        guard metric == .weight || metric == .bodyFat else { return [] }
        let range = index.comparison(.weight, period: period, containing: reportDate).current.days
        let records = daily.readings(for: metric).filter { range.contains($0.date) }
        return Dictionary(grouping: records, by: \.sourceKey).map { key, values in
            let days = Dictionary(grouping: values) { index.calendar.startOfDay(for: $0.date) }
            let first = days.values.compactMap { group in group.min { ($0.date, $0.id) < ($1.date, $1.id) } }
            return Weighings(sourceKey: key, points: first.sorted { $0.date < $1.date })
        }.sorted { $0.sourceKey < $1.sourceKey }
    }
}
