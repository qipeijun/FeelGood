import Foundation
import Testing
import FeelingJournal

struct PosterTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    func date(_ day: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day))!
    }

    @Test func privacyHidesWeightInEveryPeriodEvenAfterToggling() throws {
        let dates = [date(1), date(8)]
        let readings = dates.enumerated().map { i, date in
            HealthReading(id: String(i), metric: .weight, date: date, value: i == 0 ? 79 : 76, source: "测试")
        }
        let snapshot = ReviewAnalysis(health: HealthReview(readings: readings), naps: [], entries: [],
                                      calendar: calendar, now: date(12), trendDate: date(12), reportDate: date(12))
        for period in [ComparisonPeriod.month, .year] {
            let poster = try #require(snapshot.poster(period))
            let original = poster.tiles
            #expect(original.count == 4)
            let revealed = try #require(snapshot.poster(period, hideWeight: false))
            #expect(revealed.tiles != original)
            #expect(original.first { $0.metric == .weight }?.detail == "已隐藏体重")
            #expect(snapshot.poster(period)?.tiles == original)
        }
    }

    @Test func weeklyPosterIncludesCompletedStepsAndMatchesReport() throws {
        let steps = HealthReading(id: "a", metric: .steps, date: date(8), value: 4000, source: "测试")
        let today = HealthReading(id: "b", metric: .steps, date: date(12), value: 120, source: "测试")
        let snapshot = ReviewAnalysis(health: HealthReview(readings: [steps, today]), naps: [], entries: [],
                                      calendar: calendar, now: date(12), trendDate: date(12), reportDate: date(12))
        let week = try #require(snapshot.poster(.week))
        #expect(week.tiles.map { $0.metric } == [.sleep, .hrv, .highPressure, .steps])
        #expect(week.tiles.last?.detail == "4000 步")
        #expect(week.points == [nil, 4000, nil, nil, nil])
    }

    @Test func monthPosterUsesReportCardsEvenWithOnlyHRV() throws {
        let hrv = HealthReading(id: "a", metric: .hrv, date: date(8), value: 42, source: "测试")
        let snapshot = ReviewAnalysis(health: HealthReview(readings: [hrv]), naps: [], entries: [],
                                      calendar: calendar, now: date(12), trendDate: date(12), reportDate: date(12))
        let month = try #require(snapshot.poster(.month))
        #expect(month.tiles.map { $0.metric } == snapshot.monthly.cards.map { $0.comparison.metric })
        #expect(month.tiles.first { $0.metric == .hrv }?.detail == "42 ms")
    }

    @Test func pressureDaysAreNotPercentages() {
        let entries = [1, 2, 8].map { day in
            FeelingEntry(feeling: .pressureHigh, occurredAt: date(day), recordedAt: date(day), note: "")
        }
        let index = PeriodComparisonIndex(health: HealthReview(), entries: entries, now: date(12), calendar: calendar)
        let week = index.comparison(.highPressure, period: .week, containing: date(12))
        #expect(week.valueText == "1 天")
        #expect(week.changeText(week.previous) == "↓ 1 天")
        #expect(week.previous.isImprovement == true)
        #expect(week.changeText(week.secondary) == "持平")
        #expect(index.comparison(.highPressure, period: .week, containing: date(25)).valueText == "暂无记录")
    }

    @Test func unavailablePosterAndMonthWithoutInventedMood() throws {
        func snapshot(_ entries: [FeelingEntry]) -> ReviewAnalysis {
            ReviewAnalysis(health: HealthReview(), naps: [], entries: entries, calendar: calendar,
                           now: date(12), trendDate: date(12), reportDate: date(12))
        }
        #expect(snapshot([]).poster(.month) == nil)
        let entry = FeelingEntry(feeling: .happy, occurredAt: date(10), recordedAt: date(10), note: "不分享笔记")
        let month = try #require(snapshot([entry]).poster(.month))
        #expect(month.moods.count == 7)
        #expect(month.moods.compactMap { $0.feeling } == [.happy])
        #expect(month.moods.last?.feeling == nil)
    }
}
