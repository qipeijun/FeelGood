import Foundation
import Testing
import FeelingJournal

struct HealthNarrativeTests {
    @Test func correctionAndDeletionDoNotExposeEarlierNotes() {
        let samples = (7...10).map { d in
            SleepSample(id: UUID(), start: day(d, 8).addingTimeInterval(-Double(d - 2) * 3600), end: day(d, 8), phase: .asleep, source: "表")
        }
        let entries = (7...10).map { d in
            FeelingEntry(feeling: d < 9 ? .pressureHigh : .pressureLow, occurredAt: day(d, 15), recordedAt: day(d, 15), note: "旧")
        }
        func report(_ values: [FeelingEntry], naps: [Nap] = []) -> ReviewAnalysis {
            ReviewAnalysis(health: HealthReview(sleep: samples), naps: naps, entries: values,
                           calendar: calendar, now: day(12), trendDate: day(7), reportDate: day(7))
        }
        let first = report(entries)
        #expect(first.weekReview.comparison?.shorterHigh == 2)
        let corrected = FeelingEntry(id: entries[0].id, feeling: .pressureLow, occurredAt: day(7, 15),
                                     recordedAt: day(11), note: "已更正")
        let newer = report(entries + [corrected], naps: [Nap(start: day(7, 12), end: day(7, 13), source: "手填", status: .confirmed)])
        #expect(newer.weekReview.pairs.count == 4)
        #expect(newer.weekReview.comparison?.shorterHigh == 1)
        #expect(newer.narrative.changedDays(since: first.narrative, period: .week) == [day(7)])
        #expect(newer.narrative.day(day(7)).entries.map(\.note) == ["已更正"])
        let removed = report(Array(entries.dropFirst()))
        #expect(removed.narrative.day(day(7)).entries.isEmpty)
        #expect(removed.weekReview.comparison == nil)
        #expect(removed.narrative.day(day(7)).explanation.count == 5)
    }
    let calendar = Calendar(identifier: .gregorian)
    func day(_ d: Int, _ h: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h))!
    }

    @Test func individualReferenceAndSourceSpecificTrends() throws {
        var readings = (1...8).map { HealthReading(id: "h\($0)", metric: .hrv, date: day($0, 9), value: 45, source: "A") }
        readings.append(HealthReading(id: "other", metric: .hrv, date: day(5, 9), value: 95, source: "B"))
        readings.append(HealthReading(id: "p", metric: .heartRate, date: day(8), value: 70, source: "A", minValue: 55, maxValue: 99))
        for d in 6...8 {
            readings.append(HealthReading(id: "w\(d)", metric: .weight, date: day(d), value: Double(70+d), source: d == 6 ? "旧秤" : "秤"))
        }
        let analysis = ReviewAnalysis(health: HealthReview(readings: readings), naps: [], entries: [],
                                      calendar: calendar, now: day(9), trendDate: day(8), reportDate: day(8))
        let daily = analysis.narrative.day(day(8))
        #expect(daily.pulse == 55...99)
        #expect(daily.hrvReference?.dayCount == 7)
        #expect(daily.heartbeatSummary == "和平时差不多")
        #expect(analysis.narrative.day(day(7)).heartbeatSummary == "还不能比较")
        #expect(analysis.todayHeartbeat == nil)
        #expect(daily.estimates.isEmpty)
        #expect(analysis.narrative.body(.weight, period: .month).map(\.validDays).sorted() == [1, 2])
        #expect(analysis.narrative.body(.bodyFat, period: .month).isEmpty)
    }

    @Test func heartbeatSummaryUsesLatestReadingAndComparableHistory() {
        var readings = (1...7).map { HealthReading(id: "h\($0)", metric: .hrv, date: day($0, 9), value: 45, source: "A") }
        readings.append(HealthReading(id: "low", metric: .hrv, date: day(8, 9), value: 33, source: "A"))
        readings.append(HealthReading(id: "high", metric: .hrv, date: day(9, 9), value: 55, source: "A"))
        let analysis = ReviewAnalysis(health: HealthReview(readings: readings), naps: [], entries: [],
                                      calendar: calendar, now: day(9, 10), trendDate: day(8), reportDate: day(8))
        #expect(analysis.narrative.day(day(8)).heartbeatSummary == "比平时起伏小")
        #expect(analysis.todayHeartbeat == "比平时起伏大")
    }
}
