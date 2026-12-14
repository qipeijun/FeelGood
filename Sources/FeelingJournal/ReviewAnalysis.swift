import Foundation

/// 同一截止时刻计算三个入口，切换页面时无需在视图中扫描历史。
public struct ReviewAnalysis: Sendable {
    public typealias Comparisons = [ComparisonMetric: PeriodComparison]
    public let index: PeriodComparisonIndex
    public let recent: RecentSummary
    public let homeHealth: HomeHealth
    public let todayHeartbeat: String?
    public let home: Comparisons
    public let trendDate: Date
    public let trend: [ComparisonPeriod: Comparisons]
    public let plots: [ComparisonPeriod: [ComparisonMetric: TrendPlot]]
    public let weightLines: [ComparisonPeriod: [WeightTrendLine]]
    public let reportDate: Date
    public let report: [ComparisonPeriod: Comparisons]
    public let monthly: MonthlySummary
    public let weekReview: WeeklyPressureReview
    public let weeklyRhythm: [WeeklyRhythmDay]
    public let annual: AnnualSummary
    public let narrative: HealthNarrative

    public init(health: HealthReview, naps: [Nap], entries: [FeelingEntry], calendar: Calendar,
         now: Date, trendDate: Date, reportDate: Date, assessments: [StressAssessment] = []) {
        let entries = PeriodComparisonIndex.currentEntries(entries, now: now)
        let naps = naps.filter { $0.end <= now }
        let health = HealthReview(sleep: health.sleep.filter { $0.end <= now },
                                  readings: health.readings.filter { $0.date <= now || ($0.metric == .heartRate &&
                                      $0.sourceKey == "apple-health-hr-daily" && calendar.isDate($0.date, inSameDayAs: now)) },
                                  workouts: health.workouts.filter { $0.end <= now }, sleepEdits: health.sleepEdits)
        let source = PeriodComparisonIndex(health: health, entries: entries, naps: naps, now: now, calendar: calendar)
        func comparisons(_ period: ComparisonPeriod, _ date: Date) -> Comparisons {
            Dictionary(uniqueKeysWithValues: ComparisonMetric.allCases.map {
                ($0, source.comparison($0, period: period, containing: date))
            })
        }
        index = source
        recent = RecentSummary(index: source, health: health, entries: entries)
        homeHealth = HomeHealth(index: source)
        home = comparisons(.month, now)
        self.trendDate = trendDate
        let nightIndex = source.nightIndex
        trend = Dictionary(uniqueKeysWithValues: ComparisonPeriod.allCases.map { period in
            var trends = comparisons(period, trendDate)
            trends[.sleep] = nightIndex.comparison(.sleep, period: period, containing: trendDate)
            return (period, trends)
        })
        plots = trend.mapValues { comparisons in
            comparisons.mapValues { TrendPlot(index: nightIndex, comparison: $0) }
        }
        let weights = HealthReview(readings: health.readings.filter { $0.metric == .weight && $0.date <= now })
        weightLines = plots.mapValues {
            WeightTrendLine.make(health: weights, days: $0[.weight]?.days ?? [], calendar: calendar)
        }
        self.reportDate = reportDate
        report = [.week: comparisons(.week, reportDate), .month: comparisons(.month, reportDate),
                  .year: comparisons(.year, reportDate)]
        monthly = MonthlySummary(index: source, containing: reportDate)
        let sleep = SleepReview(samples: health.sleep, naps: naps, calendar: calendar, edits: health.sleepEdits)
        let daily = HealthDayIndex(health: health, calendar: calendar)
        narrative = HealthNarrative(index: source, daily: daily, sleep: sleep, entries: entries,
                                    reportDate: reportDate, assessments: assessments)
        todayHeartbeat = narrative.day(now).heartbeatSummary
        let review = WeeklyPressureReview(containing: reportDate, calendar: calendar, entries: entries) {
            sleep.day($0, calendar: calendar).mainDuration
        }
        weekReview = review
        weeklyRhythm = WeeklyRhythmDay.buildWeek(
            days: review.days, sleepOn: { sleep.day($0, calendar: calendar) },
            dayIndex: daily, entries: entries, calendar: calendar
        )
        annual = AnnualSummary(index: source, containing: reportDate)
    }
}
