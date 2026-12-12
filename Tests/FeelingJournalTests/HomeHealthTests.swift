import Foundation
import Testing
import FeelingJournal

struct HomeHealthTests {
    @Test func missingNightKeepsSevenSlotsAndExcludesNapsFromAllNightComparisons() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 17)))
        let start = calendar.startOfDay(for: now)
        func sleep(_ offset: Int, _ hour: Int, _ length: Int) -> SleepSample {
            let date = start.addingTimeInterval(Double(24 * offset + hour) * 3600)
            return SleepSample(id: UUID(), start: date, end: date.addingTimeInterval(Double(length) * 3600),
                               phase: .asleep, source: "手表")
        }
        let steps = HealthReading(id: "0", metric: .steps, date: now, value: 0, source: "手机")
        let health = HealthReview(sleep: [sleep(-7, 0, 6), sleep(-1, 0, 8), sleep(-1, 13, 1), sleep(0, 13, 1)],
                                  readings: [steps])
        let analysis = ReviewAnalysis(health: health, naps: [], entries: [], calendar: calendar,
                                      now: now, trendDate: now, reportDate: now)
        let home = analysis.homeHealth
        #expect(home.days.count == 7)
        #expect(home.days[6].night == nil)
        #expect(home.days[6].steps == 0)
        #expect(home.days[5].steps == nil)
        #expect(home.days[5].night == 28800)
        #expect(home.sleep.current.average == 28800)
        #expect(home.sleep.previous.difference == 7200)
        #expect(home.sleep.secondary.difference == 3600)
        #expect(analysis.index.value(.sleep, on: now) == 3600)
    }
}
