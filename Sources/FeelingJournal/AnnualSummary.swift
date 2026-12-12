import Foundation

public struct MonthlySummary: Sendable {
    public struct Card: Sendable {
        public let comparison: PeriodComparison
        public let months: [ComparisonSample]
    }

    public let cards: [Card]
    public let goodMood: PeriodComparison
    public let comparableCount: Int
    public let improvedCount: Int

    public init(index: PeriodComparisonIndex, containing date: Date) {
        let metrics: [ComparisonMetric] = [.sleep, .hrv, .steps, .weight]
        cards = metrics.map { metric in
            let comparison = index.comparison(metric, period: .month, containing: date)
            let previous = comparison.previous.reference
            let start = index.calendar.date(byAdding: .month, value: -1, to: previous.days.lowerBound)!
            let first = index.sample(metric, days: start..<previous.days.lowerBound,
                                     weightSource: comparison.current.weightSource ?? previous.weightSource)
            return Card(comparison: comparison, months: [first, previous, comparison.current])
        }
        goodMood = index.comparison(.goodMood, period: .month, containing: date)
        // 好心情占比另列；四卡中仅有明确方向与参照的项目参与统计。
        let changes = cards.compactMap { $0.comparison.previous.isImprovement }
        comparableCount = changes.count
        improvedCount = changes.count { $0 }
    }
}

public struct AnnualSummary: Sendable {
    public struct ActiveDay: Sendable {
        public let date: Date
        public let steps: Double
    }

    /// 年度四个指标有任一有效记录的自然日数。
    public let recordedDayCount: Int
    /// 仅按完整日步数排名，并列时均保留。睡眠稳定性和个人规律没有已确认的年度排名口径。
    public let mostActiveDays: [ActiveDay]

    public struct Month: Sendable {
        public let current: ComparisonSample
        public let previous: ComparisonSample
    }

    public struct Card: Sendable {
        public let comparison: PeriodComparison
        public let months: [Month]
    }

    public let cards: [Card]

    public init(index: PeriodComparisonIndex, containing date: Date) {
        let metrics: [ComparisonMetric] = [.goodMood, .weight, .steps, .sleep]
        let calendar = index.calendar
        cards = metrics.map { metric in
            let comparison = index.comparison(metric, period: .year, containing: date)
            func months(in year: Range<Date>) -> [ComparisonSample] {
                (0..<12).map { offset in
                    let start = calendar.date(byAdding: .month, value: offset, to: year.lowerBound)!
                    let end = calendar.date(byAdding: .month, value: 1, to: start)!
                    // 两条曲线均止于年度对照的截止日，后续月份保留空槽。
                    return index.sample(metric, days: start..<max(start, min(end, year.upperBound)),
                                        weightSource: comparison.current.weightSource ?? comparison.previous.reference.weightSource)
                }
            }
            let current = months(in: comparison.current.days)
            let previous = months(in: comparison.previous.reference.days)
            return Card(comparison: comparison, months: zip(current, previous).map(Month.init))
        }

        var recorded = Set<Date>()
        var leaders: [ActiveDay] = []
        for card in cards {
            let sample = card.comparison.current
            guard sample.validDays > 0 else { continue }
            for offset in 0..<sample.totalDays {
                let day = calendar.date(byAdding: .day, value: offset, to: sample.days.lowerBound)!
                guard let value = index.value(card.comparison.metric, on: day, weightSource: sample.weightSource) else { continue }
                recorded.insert(day)
                guard card.comparison.metric == .steps, value > 0 else { continue }
                let maximum = leaders.first?.steps ?? 0
                if value > maximum { leaders.removeAll() }
                if value >= maximum { leaders.append(ActiveDay(date: day, steps: value)) }
            }
        }
        recordedDayCount = recorded.count
        mostActiveDays = leaders
    }
}
