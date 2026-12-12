import Foundation

/// 横轴保留缺测位置；按周、月汇总仍可回到该组最后一个有记录的自然日。
public struct TrendPlot: Sendable {
    public struct Point: Identifiable, Sendable {
        public let id: Int
        public let trace: Date
        public let value: Double
        public let inProgress: Bool
        public let validDays: Int
        public let segment: Int
    }

    public let days: [Date]
    public let slots: [Date]
    public let points: [Point]
    public let minimum: Double?
    public let maximum: Double?
    public let granularity: TrendGranularity

    public init(index: PeriodComparisonIndex, comparison: PeriodComparison) {
        var calendar = index.calendar
        calendar.firstWeekday = 2
        let sample = comparison.current
        let metric = comparison.metric
        let grouping: TrendGranularity = switch comparison.period {
        case .quarter: .week
        case .year: .month
        default: .day
        }
        granularity = grouping
        let complete = (0..<sample.totalDays).compactMap {
            calendar.date(byAdding: .day, value: $0, to: sample.days.lowerBound)
        }
        let values = complete.compactMap { index.value(metric, on: $0) }
        minimum = values.min()
        maximum = values.max()
        let grouped = Dictionary(grouping: complete) { day in
            switch grouping {
            case .day: day
            case .week: calendar.dateInterval(of: .weekOfYear, for: day)!.start
            case .month: calendar.dateInterval(of: .month, for: day)!.start
            }
        }
        var dates = grouped.keys.sorted()
        var result = [Point]()
        var segment = 0
        for (id, date) in dates.enumerated() {
            let valid = (grouped[date] ?? []).compactMap { day in
                index.value(metric, on: day).map { (day, $0) }
            }
            guard let last = valid.last else { segment += 1; continue }
            let average = valid.reduce(0) { $0 + $1.1 } / Double(valid.count)
            result.append(Point(id: id, trace: last.0, value: average, inProgress: false,
                                validDays: valid.count, segment: segment))
        }
        let today = calendar.startOfDay(for: index.now)
        if metric == .steps, sample.days.upperBound == today, let value = index.value(.steps, on: today) {
            result.append(Point(id: dates.count, trace: today, value: value, inProgress: true,
                                validDays: 1, segment: segment))
            dates.append(today)
            days = complete + [today]
        } else {
            days = complete
        }
        slots = dates
        points = result
    }
}
