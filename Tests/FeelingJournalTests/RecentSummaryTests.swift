import Foundation
import Testing
import FeelingJournal

struct RecentSummaryTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    private func date(_ day: Int, _ hour: Int = 0, month: Int = 12) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour)))
    }

    @Test func checkInsFollowLocalDayAndLatestCorrectedEntryByKind() throws {
        func entry(_ feeling: Feeling, hour: Int) throws -> FeelingEntry {
            let time = try date(2, hour)
            return FeelingEntry(feeling: feeling, occurredAt: time, recordedAt: time, note: "")
        }
        let now = try date(2, 14)
        let mood = try entry(.happy, hour: 12)
        let corrected = FeelingEntry(id: mood.id, feeling: .calm, occurredAt: mood.occurredAt, recordedAt: now, note: "")
        let pressure = try entry(.pressureHigh, hour: 8)
        let earlier = try entry(.lowMood, hour: 9)
        let later = try entry(.energetic, hour: 15)
        let today = RecentSummary.checkIns([mood, pressure, earlier, later], now: now, calendar: calendar)
        #expect(today == [.mood: mood, .pressure: pressure])
        let updated = RecentSummary.checkIns([corrected, earlier], now: now, calendar: calendar)
        #expect(updated == [.mood: corrected])
        let tomorrow = RecentSummary.checkIns([corrected, later], now: try date(3), calendar: calendar)
        #expect(tomorrow.isEmpty)
    }

    @Test func correctionMovesCheckInToAnotherDayWithoutLeavingOldMood() throws {
        let now = try date(2, 14)
        let before = FeelingEntry(feeling: .happy, occurredAt: try date(2, 8), recordedAt: try date(2, 9), note: "")
        let after = FeelingEntry(id: before.id, feeling: .calm, occurredAt: try date(1, 8), recordedAt: now, note: "")
        let entries = [after, before]
        let index = PeriodComparisonIndex(health: HealthReview(), entries: entries, now: now, calendar: calendar)
        #expect(index.value(.goodMood, on: now) == nil)
        #expect(RecentSummary.checkIns(entries, now: now, calendar: calendar).isEmpty)
    }

    private func summary(_ health: HealthReview, now: Date) -> RecentSummary {
        let index = PeriodComparisonIndex(health: health, entries: [], now: now, calendar: calendar)
        return RecentSummary(index: index, health: health, entries: [])
    }

    @Test func partialComparisonUsesCompletedDaysAndLatestMeasurementAtCutoff() throws {
        let weight = HealthReading(id: "w", metric: .weight, date: try date(2, 9), value: 70, source: "体脂秤")
        let now = try date(2, 10)
        let health = HealthReview(readings: [
            HealthReading(id: "s1", metric: .steps, date: try date(27, month: 11), value: 5000, source: "表"),
            HealthReading(id: "s2", metric: .steps, date: try date(1), value: 5400, source: "表"),
            HealthReading(id: "s3", metric: .steps, date: now, value: 2, source: "表"),
            HealthReading(id: "w2", metric: .weight, date: try date(2, 11), value: 68, source: "手填"),
            weight,
            HealthReading(id: "w1", metric: .weight, date: try date(2, 7), value: 69, source: "手填")
        ])
        let recent = summary(health, now: now)
        #expect(recent.latestWeight == weight)
        #expect(recent.evidence.map(\.text) == ["暂无对比", "暂无对比", "↑ 8%"])
        #expect(recent.headline == "本月日均步数更多")
        let steps = try #require(recent.evidence.last?.comparison)
        #expect(steps.current.validDays == 1)
        #expect(steps.previous.reference.validDays == 1)
        #expect(steps.previous.reference.days.lowerBound == (try date(1, month: 11)))
    }

    @Test func lastNightExcludesNapsAndNeverInventsMissingStages() throws {
        let now = try date(2, 16)
        let deep = SleepSample(id: UUID(), start: try date(1, 23), end: try date(2, 1), phase: .deep, source: "表")
        let core = SleepSample(id: UUID(), start: try date(2, 1), end: try date(2, 5), phase: .core, source: "表")
        let rem = SleepSample(id: UUID(), start: try date(2, 5), end: try date(2, 7), phase: .rem, source: "表")
        let nap = SleepSample(id: UUID(), start: try date(2, 13), end: try date(2, 14), phase: .deep, source: "表")
        let night = summary(HealthReview(sleep: [deep, core, rem, nap]), now: now).lastNight
        #expect(night?.duration == 28800)
        #expect(night?.deepPercent == 25)
        #expect(night?.remPercent == 25)
        let partial = summary(HealthReview(sleep: [core, rem, nap]), now: now)
        #expect(partial.lastNight?.deepPercent == nil)
        #expect(partial.lastNight?.remPercent == 33)
        let missing = summary(HealthReview(sleep: [nap]), now: now)
        #expect(missing.lastNight == nil)
        #expect(missing.headline == "记录还不够，暂时无法比较")
    }

    @Test func mixedTrendsDescribeEachChangeAndForgetRemovedHistory() throws {
        let now = try date(2, 14)
        let prior = try date(29, month: 11)
        let current = try date(1)
        let sleep = [
            SleepSample(id: UUID(), start: prior, end: prior.addingTimeInterval(21600), phase: .asleep, source: "表"),
            SleepSample(id: UUID(), start: current, end: current.addingTimeInterval(25200), phase: .asleep, source: "表")
        ]
        let readings = [
            HealthReading(id: "h1", metric: .hrv, date: prior, value: 40, source: "表"),
            HealthReading(id: "h2", metric: .hrv, date: current, value: 37, source: "表"),
            HealthReading(id: "s1", metric: .steps, date: prior, value: 5000, source: "表"),
            HealthReading(id: "s2", metric: .steps, date: current, value: 5500, source: "表")
        ]
        let mixed = summary(HealthReview(sleep: sleep, readings: readings), now: now)
        #expect(mixed.evidence.map(\.text) == ["↑ 60分", "↓ 3 ms", "↑ 10%"])
        #expect(mixed.headline == "本月睡得更久，心跳节奏起伏更小，日均步数更多")
        let removed = summary(HealthReview(sleep: [sleep[1]], readings: readings.filter { $0.date >= current }), now: now)
        #expect(removed.headline == "记录还不够，暂时无法比较")
        #expect(removed.evidence.allSatisfy { $0.comparison.previous.difference == nil })
    }
}
