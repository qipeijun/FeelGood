import Foundation

/// 首页固定七个自然日，缺测与真实零值分别保留。
public struct HomeHealth: Sendable {
    public struct Day: Identifiable, Sendable {
        public let id: Date
        public let steps: Double?
        public let night: TimeInterval?
    }

    public let days: [Day]
    public let sleep: PeriodComparison

    init(index: PeriodComparisonIndex) {
        let today = index.calendar.startOfDay(for: index.now)
        days = (-6...0).compactMap { offset in
            guard let day = index.calendar.date(byAdding: .day, value: offset, to: today) else { return nil }
            return Day(id: day, steps: index.value(.steps, on: day), night: index.nights[day])
        }
        sleep = index.mainSleepComparison()
    }
}
