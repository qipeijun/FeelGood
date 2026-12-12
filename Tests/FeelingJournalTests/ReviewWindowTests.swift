import Foundation
import Testing
import FeelingJournal

struct ReviewWindowTests {
    @Test func sameCutoffAcrossPagesAfterDeletion() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let now = try #require(calendar.date(from: DateComponents(year: 2025, month: 3, day: 3)))
        let rows = try [100, 300, 999].enumerated().map { offset, value in
            let date = try #require(calendar.date(byAdding: .day, value: offset - 2, to: now))
            return HealthReading(id: String(offset), metric: .steps, date: date, value: Double(value), source: "测试")
        }
        for (records, expected) in [(rows, 200.0), (Array(rows.dropFirst()), 300.0)] {
            let snapshot = ReviewAnalysis(health: HealthReview(readings: records), naps: [], entries: [],
                                          calendar: calendar, now: now, trendDate: now, reportDate: now)
            let comparison = try #require(snapshot.home[.steps])
            #expect(comparison.current.average == expected)
            #expect(snapshot.recent.evidence.first { $0.comparison.metric == .steps }?.comparison == comparison)
            #expect(snapshot.trend[.month]?[.steps] == comparison)
            #expect(snapshot.report[.month]?[.steps] == comparison)
            #expect(snapshot.monthly.cards.first { $0.comparison.metric == .steps }?.comparison == comparison)
            #expect(snapshot.annual.cards.first { $0.comparison.metric == .steps }?.comparison.current.average == expected)
        }
    }

    @Test func yearComparisonLoadsPreviousJanuaryAndWeightWarmup() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let selected = try #require(calendar.date(from: DateComponents(year: 2025, month: 12, day: 31)))
        let earliest = try #require(calendar.date(from: DateComponents(year: 2023, month: 12, day: 26)))
        #expect(HealthReview.requiredStart(for: selected, calendar: calendar) == earliest)
    }
}
