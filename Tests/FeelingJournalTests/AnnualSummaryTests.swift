import Foundation
import Testing
import FeelingJournal

struct AnnualSummaryTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private func reading(_ metric: HealthMetric, _ date: Date, _ value: Double) -> HealthReading {
        HealthReading(id: "\(metric)-\(date)", metric: metric, date: date, value: value, source: "测试")
    }

    @Test func threeMonthsKeepGapsAcrossNewYear() throws {
        let index = PeriodComparisonIndex(health: HealthReview(readings: [
            reading(.steps, day(2023, 11, 1), 0),
            reading(.steps, day(2024, 1, 10), 300),
            reading(.steps, day(2024, 2, 1), 900)
        ]), entries: [], now: day(2024, 3, 1), calendar: calendar)
        let month = MonthlySummary(index: index, containing: day(2024, 1, 31))
        let steps = try #require(month.cards.first { $0.comparison.metric == .steps })
        #expect(steps.months.map { $0.days.lowerBound } == [day(2023, 11, 1), day(2023, 12, 1), day(2024, 1, 1)])
        #expect(steps.months.map(\.average) == [0, nil, 300])
    }

    @Test func improvementsExcludeNeutralWeightAndMissingComparisons() {
        let now = day(2024, 3, 31)
        let index = PeriodComparisonIndex(health: HealthReview(readings: [
            reading(.steps, day(2024, 2, 1), 100), reading(.steps, day(2024, 3, 1), 200),
            reading(.weight, day(2024, 2, 1), 66), reading(.weight, day(2024, 3, 1), 65)
        ]), entries: [], now: now, calendar: calendar)
        let report = MonthlySummary(index: index, containing: now)
        #expect(report.improvedCount == 1)
        #expect(report.comparableCount == 1)
        #expect(report.goodMood.previous.difference == nil)
    }

    @Test func emptyYearKeepsFourMetricsWithoutInventingData() {
        let now = day(2024, 3, 31)
        let index = PeriodComparisonIndex(health: HealthReview(), entries: [], now: now, calendar: calendar)
        let report = AnnualSummary(index: index, containing: now)
        #expect(report.cards.map { $0.comparison.metric } == [.goodMood, .weight, .steps, .sleep])
        for card in report.cards {
            #expect(card.months.count == 12)
            #expect(card.months.allSatisfy { $0.current.average == nil && $0.previous.average == nil })
            #expect(card.comparison.previous.difference == nil)
        }
    }

    @Test func partialLeapYearUsesSameCutoffForEachMonthlyReference() throws {
        let now = day(2024, 3, 3)
        let index = PeriodComparisonIndex(health: HealthReview(readings: [
            reading(.steps, day(2023, 3, 2), 100), reading(.steps, day(2023, 3, 3), 900),
            reading(.steps, day(2023, 4, 1), 700),
            reading(.steps, day(2024, 2, 29), 200), reading(.steps, day(2024, 3, 1), 400),
            reading(.steps, now, 500)
        ]), entries: [], now: now, calendar: calendar)
        let report = AnnualSummary(index: index, containing: now)
        let steps = try #require(report.cards.first { $0.comparison.metric == .steps })
        #expect(steps.months[1].current.totalDays == 29)
        #expect(steps.months[1].current.average == 200)
        #expect(steps.months[2].previous.average == 100)
        #expect(steps.months[2].current.average == 400)
        #expect(steps.months[3].previous.average == nil)
        #expect(steps.comparison.previous.difference == 200)
    }

    @Test func activityTiesAndCorrectionsUseOnlyCompletedDays() {
        let first = day(2024, 1, 31)
        let second = day(2024, 2, 29)
        let now = day(2024, 3, 1)
        func report(_ revised: Double) -> AnnualSummary {
            let index = PeriodComparisonIndex(health: HealthReview(readings: [
                reading(.steps, first, revised), reading(.steps, second, 800),
                reading(.steps, now, 900), reading(.weight, first, 60)
            ]), entries: [], now: now, calendar: calendar)
            return AnnualSummary(index: index, containing: now)
        }
        let tied = report(800)
        #expect(tied.mostActiveDays.map(\.date) == [first, second])
        #expect(tied.mostActiveDays.first?.steps == 800)
        #expect(tied.recordedDayCount == 2)
        let corrected = report(0)
        #expect(corrected.mostActiveDays.map(\.date) == [second])
        let steps = corrected.cards.first { $0.comparison.metric == .steps }
        #expect(steps?.comparison.current.average == 400)
        #expect(steps?.comparison.previous.difference == nil)
    }

    @Test func weekSnapshotFollowsSelectedReportDateNotToday() {
        let now = day(2024, 3, 18)
        let selected = day(2024, 2, 29)
        let analysis = ReviewAnalysis(health: HealthReview(readings: [reading(.steps, selected, 480)]),
                                      naps: [], entries: [], calendar: calendar, now: now,
                                      trendDate: now, reportDate: selected)
        #expect(analysis.weekReview.days.first == day(2024, 2, 26))
        #expect(analysis.weeklyRhythm.map(\.day) == analysis.weekReview.days)
        #expect(analysis.weeklyRhythm.first { $0.day == selected }?.steps == 480)
    }
}
