import Foundation
import Testing
import FeelingJournal

struct TrendPlotTests {
    let calendar = Calendar(identifier: .gregorian)
    func date(_ day: Int) -> Date {
        calendar.date(from: DateComponents(year: 2024, month: 2, day: day))!
    }

    @Test func mondayNewYearDoesNotAppendTodayToPastWindows() throws {
        let now = try #require(calendar.date(from: DateComponents(year: 2024, month: 1, day: 1)))
        let previous = try #require(calendar.date(byAdding: .day, value: -1, to: now))
        let steps = HealthReading(id: "now", metric: .steps, date: now, value: 800, source: "测试")
        let model = ReviewAnalysis(health: HealthReview(readings: [steps]), naps: [], entries: [],
                                   calendar: calendar, now: now, trendDate: previous, reportDate: now)
        for period in ComparisonPeriod.allCases {
            let plot = try #require(model.plots[period]?[.steps])
            #expect(!plot.days.contains(now))
            #expect(plot.points.isEmpty)
        }
        let empty = ReviewAnalysis(health: HealthReview(), naps: [], entries: [],
                                   calendar: calendar, now: now, trendDate: now, reportDate: now)
        #expect(empty.plots[.week]?[.steps]?.days == [now])
        #expect(empty.plots[.week]?[.steps]?.points.isEmpty == true)
    }

    @Test func incompleteDayRemainsSeparateFromMonthlyAverage() {
        let health = HealthReview(readings: [1, 2, 29].map {
            HealthReading(id: String($0), metric: .steps, date: date($0), value: Double($0), source: "测试")
        })
        let index = PeriodComparisonIndex(health: health, entries: [], now: date(29), calendar: calendar)
        let plot = TrendPlot(index: index, comparison: index.comparison(.steps, period: .year, containing: date(29)))
        #expect(plot.points.map(\.value) == [1.5, 29])
        #expect(plot.points.map(\.trace) == [date(2), date(29)])
        #expect(plot.points.last?.inProgress == true)
        #expect(plot.maximum == 2)
    }
    @Test func weightLineDoesNotFillMissingDaysOrJoinSources() {
        func reading(_ day: Int, _ source: String, _ kg: Double) -> HealthReading {
            HealthReading(id: UUID().uuidString, metric: .weight, date: date(day), value: kg, source: source)
        }
        let health = HealthReview(readings: [
            reading(1, "A", 80), reading(2, "A", 82), reading(4, "A", 81), reading(3, "B", 69)
        ])
        let model = ReviewAnalysis(health: health, naps: [], entries: [], calendar: calendar,
                                   now: date(5), trendDate: date(5), reportDate: date(5))
        let lines = model.weightLines[.month] ?? []
        #expect(lines.map { $0.points.map(\.average) } == [[80, 81], [81], [69]])
    }
}
