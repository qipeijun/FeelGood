import Foundation

/// 同一截止时刻计算三个入口，切换页面时无需在视图中扫描历史。
public struct ReviewAnalysis: Sendable {
    public typealias Comparisons = [ComparisonMetric: PeriodComparison]
    public let index: PeriodComparisonIndex
    public let recent: RecentSummary
    public let home: Comparisons
    public let trendDate: Date
    public let trend: [ComparisonPeriod: Comparisons]
    public let reportDate: Date
    public let report: [ComparisonPeriod: Comparisons]
    public let monthly: MonthlySummary
    public let annual: AnnualSummary

    public init(health: HealthReview, naps: [Nap], entries: [FeelingEntry], calendar: Calendar,
         now: Date, trendDate: Date, reportDate: Date) {
        let source = PeriodComparisonIndex(health: health, entries: entries, naps: naps, now: now, calendar: calendar)
        func comparisons(_ period: ComparisonPeriod, _ date: Date) -> Comparisons {
            Dictionary(uniqueKeysWithValues: ComparisonMetric.allCases.map {
                ($0, source.comparison($0, period: period, containing: date))
            })
        }
        index = source
        recent = RecentSummary(index: source, health: health, entries: entries)
        home = comparisons(.month, now)
        self.trendDate = trendDate
        trend = Dictionary(uniqueKeysWithValues: ComparisonPeriod.allCases.map { ($0, comparisons($0, trendDate)) })
        self.reportDate = reportDate
        report = [.week: comparisons(.week, reportDate), .month: comparisons(.month, reportDate),
                  .year: comparisons(.year, reportDate)]
        monthly = MonthlySummary(index: source, containing: reportDate)
        annual = AnnualSummary(index: source, containing: reportDate)
    }
}
