import Foundation
import Testing
import FeelingJournal

struct PeriodComparisonTests {
    let calendar: Calendar = {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(secondsFromGMT: 0)!
        return value
    }()

    func day(_ month: Int, _ day: Int, _ year: Int = 2024) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    func reading(_ metric: HealthMetric, _ date: Date, _ value: Double) -> HealthReading {
        HealthReading(id: UUID().uuidString, metric: metric, date: date, value: value, source: "测试")
    }

    @Test func flipFromMonthEndAndCompareTwoHistoricalMonths() throws {
        let now = day(3, 31)
        let page = try #require(CalendarPeriodPage(component: .month, date: now, now: now, calendar: calendar))
        #expect(page.next == nil)
        let february = try #require(page.previous)
        #expect(february == day(2, 1))
        let previous = try #require(CalendarPeriodPage(component: .month, date: february, now: now, calendar: calendar))
        #expect(previous.next == now)
        #expect(previous.previous == day(1, 1))
        let index = PeriodComparisonIndex(health: HealthReview(readings: [
            reading(.steps, day(1, 31), 2000), reading(.steps, day(2, 29), 3000),
            reading(.steps, day(3, 1), 9000)
        ]), entries: [], now: now, calendar: calendar)
        let comparison = index.comparison(.steps, period: .month, containing: february)
        #expect(comparison.current.totalDays == 29)
        #expect(comparison.previous.difference == 1000)
    }

    @Test func flipWeekAcrossYearAndCompareWithoutFillingMissingRecords() throws {
        let now = day(1, 3)
        let page = try #require(CalendarPeriodPage(component: .weekOfYear, date: now, now: now, calendar: calendar))
        #expect(page.next == nil)
        let monday = try #require(page.previous)
        #expect(monday == day(12, 25, 2023))
        let past = try #require(CalendarPeriodPage(component: .weekOfYear, date: monday, now: now, calendar: calendar))
        #expect(past.next == now)
        let index = PeriodComparisonIndex(health: HealthReview(readings: [
            reading(.hrv, day(12, 24, 2023), 40), reading(.hrv, day(12, 31, 2023), 45),
            reading(.hrv, day(1, 1), 60)
        ]), entries: [], now: now, calendar: calendar)
        #expect(index.comparison(.hrv, period: .week, containing: monday).previous.difference == 5)
        let earlier = try #require(past.previous)
        #expect(index.comparison(.hrv, period: .week, containing: earlier).previous.difference == nil)
    }

    @Test func testMonthlyStepsExcludeTodayButKeepZeroAndLeapDay() {
        let now = day(3, 4)
        let index = PeriodComparisonIndex(health: HealthReview(readings: [
            reading(.steps, day(2, 29), 100), reading(.steps, day(3, 1), 0),
            reading(.steps, day(3, 2), 200), reading(.steps, day(3, 2), 100), reading(.steps, now, 55)
        ]), entries: [], now: now, calendar: calendar)
        let result = index.comparison(.steps, period: .month, containing: now)
        #expect(index.value(.steps, on: now) == 55)
        #expect(index.value(.steps, on: day(3, 3)) == nil)
        #expect(result.current.validDays == 2)
        #expect(result.current.totalDays == 3)
        #expect(result.previous.reference.days == day(2, 1)..<day(3, 1))
        #expect(result.previous.percent == 50)
        #expect(result.secondary.reference.validDays == 3)
        #expect(result.secondary.reference.days == day(1, 1)..<now)
    }

    @Test func historicalScaleSurvivesSwitchAndComparisonsStayOnOneScale() {
        let index = PeriodComparisonIndex(health: HealthReview(readings: [
            HealthReading(id: "a", metric: .weight, date: day(1, 1), value: 70, source: "A"),
            HealthReading(id: "b", metric: .weight, date: day(2, 1), value: 71, source: "A"),
            HealthReading(id: "c", metric: .weight, date: day(3, 1), value: 66, source: "B")
        ]), entries: [], now: day(3, 2), calendar: calendar)
        let past = index.comparison(.weight, period: .month, containing: day(2, 1))
        #expect(past.previous.difference == 1)
        #expect(TrendPlot(index: index, comparison: past).points.first?.value == 71)
        #expect(index.value(.weight, on: day(2, 1)) == 71)
        #expect(index.comparison(.weight, period: .month, containing: day(3, 1)).previous.difference == nil)
        #expect(index.comparison(.weight, period: .year, containing: day(3, 1)).current.average == 66)
    }

    @Test func improvementMatchesDisplayedPrecision() {
        let sleep = [1, 2].map { month in
            let end = day(month, 2)
            return SleepSample(id: UUID(), start: end.addingTimeInterval(month == 1 ? -25000 : -25010),
                               end: end, phase: .deep, source: "测试")
        }
        let index = PeriodComparisonIndex(health: HealthReview(sleep: sleep), entries: [], now: day(2, 3), calendar: calendar)
        let summary = MonthlySummary(index: index, containing: day(2, 3))
        let result = index.comparison(.sleep, period: .month, containing: day(2, 3))
        #expect(result.changeText(result.previous) == "持平")
        #expect(summary.improvedCount == 0)
    }

    @Test func weightComparisonUsesTheLatestScaleAcrossBothMonths() {
        let now = day(3, 3)
        let health = HealthReview(readings: [
            HealthReading(id: "a", metric: .weight, date: day(2, 1), value: 72, source: "A"),
            HealthReading(id: "b", metric: .weight, date: day(2, 2), value: 66, source: "B"),
            HealthReading(id: "c", metric: .weight, date: day(3, 2), value: 70, source: "A")
        ])
        let index = PeriodComparisonIndex(health: health, entries: [], now: now, calendar: calendar)
        let result = index.comparison(.weight, period: .month, containing: now)
        #expect(result.previous.difference == -2)
        #expect(result.previous.reference.validDays == 1)
    }

    @Test func nextYearWeekHasNoYearToDateReferenceBeforeJanuary() {
        let index = PeriodComparisonIndex(health: HealthReview(), entries: [],
                                          now: day(12, 30, 2026), calendar: calendar)
        let result = index.comparison(.steps, period: .week, containing: day(1, 1, 2027))
        #expect(result.secondary.reference.days.isEmpty)
        #expect(result.secondary.difference == nil)
    }

    @Test func dailyRepresentativesAreIndependent() {
        let date = day(3, 1)
        let later = date.addingTimeInterval(3600)
        let health = HealthReview(sleep: [
            SleepSample(id: UUID(), start: date.addingTimeInterval(-3600), end: later, phase: .deep, source: "测试")
        ], readings: [
            reading(.weight, later, 75), reading(.weight, date, 70), reading(.weight, day(2, 1), 72),
            reading(.hrv, date, 10), reading(.hrv, later, 30), reading(.hrv, day(3, 2), 40)
        ])
        let entries = [Feeling.happy, .lowMood, .pressureHigh].map {
            FeelingEntry(feeling: $0, occurredAt: $0 == .happy ? date : later, recordedAt: later,
                         note: "", allDay: $0 == .happy)
        }
        let index = PeriodComparisonIndex(health: health, entries: entries, now: day(3, 2), calendar: calendar)
        let weight = index.comparison(.weight, period: .month, containing: date)
        #expect(weight.previous.difference == -2)
        #expect(weight.previous.isImprovement == nil)
        #expect(index.comparison(.hrv, period: .month, containing: date).current.average == 30)
        #expect(index.value(.sleep, on: date) == 7200)
        #expect(index.value(.goodMood, on: date) == 100)
        #expect(index.value(.highPressure, on: date) == 100)
    }

    @Test func periodsUseTheirOwnReferenceWindows() {
        let now = day(2, 29)
        let index = PeriodComparisonIndex(health: HealthReview(readings: [
            reading(.steps, day(12, 28, 2023), 0), reading(.steps, day(1, 2), 100),
            reading(.steps, now, 60), reading(.hrv, day(3, 1, 2023), 10)
        ]), entries: [], now: now, calendar: calendar)
        let week = index.comparison(.steps, period: .week, containing: day(1, 3))
        #expect(week.previous.reference.days == day(12, 25, 2023)..<day(1, 1))
        #expect(week.previous.percent == nil)
        #expect(index.comparison(.steps, period: .week, containing: day(1, 3), minimumDays: 2).previous.difference == nil)
        let quarter = index.comparison(.steps, period: .quarter, containing: now)
        #expect(quarter.current.totalDays == 90)
        #expect(quarter.previous.reference.totalDays == 90)
        #expect(quarter.previous.reference.days.upperBound == quarter.current.days.lowerBound)
        #expect(quarter.secondary.reference.days == day(1, 1)..<day(2, 1))
        let year = index.comparison(.hrv, period: .year, containing: now)
        #expect(year.previous.reference.days == day(1, 1, 2023)..<day(3, 1, 2023))
        #expect(year.previous.reference.validDays == 0)
        #expect(year.current.totalDays == 60)
        #expect(index.comparison(.steps, period: .year, containing: now).current.totalDays == 59)
    }

    @Test func leapDayStepsCompareThroughFebruary28AndOnlyTodayIsNotHistory() {
        let now = day(2, 29)
        let index = PeriodComparisonIndex(health: HealthReview(readings: [
            reading(.steps, day(2, 28, 2023), 150), reading(.steps, now, 900)
        ]), entries: [], now: now, calendar: calendar)
        let result = index.comparison(.steps, period: .year, containing: now)
        #expect(result.previous.reference.average == 150)
        #expect(result.current.validDays == 0)
        #expect(result.previous.difference == nil)
        for period in ComparisonPeriod.allCases {
            let result = index.comparison(.steps, period: period, containing: now)
            #expect(result.current.average == nil)
            #expect(result.secondary.percent == nil)
        }
    }
    @Test func yearToDateMapsLastIncludedDay() {
        for year in [2024, 2025] {
            let now = day(2, 28, year)
            let index = PeriodComparisonIndex(health: HealthReview(), entries: [], now: now, calendar: calendar)
            let result = index.comparison(.hrv, period: .year, containing: now)
            #expect(result.previous.reference.totalDays == 59)
            let past = index.comparison(.hrv, period: .year, containing: day(1, 1, year - 1))
            #expect(past.previous.reference.days.upperBound == day(1, 1, year - 1))
        }
        let first = day(1, 1)
        let index = PeriodComparisonIndex(health: HealthReview(), entries: [], now: first, calendar: calendar)
        #expect(index.comparison(.steps, period: .year, containing: first).previous.reference.days.isEmpty)
    }

    @Test func reportsReflectOnlyLatestCorrectionAvailableAtCutoff() {
        let id = UUID()
        let now = day(1, 3)
        let entries = [1, 2, 4].map { n in
            FeelingEntry(id: id, feeling: n == 2 ? .happy : .lowMood, occurredAt: day(1, n),
                         recordedAt: day(1, n), note: "")
        } + [FeelingEntry(feeling: .pressureHigh, occurredAt: day(1, 1), recordedAt: day(1, 4), note: "")]
        let index = PeriodComparisonIndex(health: HealthReview(), entries: entries, now: now, calendar: calendar)
        #expect(index.value(.goodMood, on: day(1, 1)) == nil)
        #expect(index.value(.goodMood, on: day(1, 2)) == 100)
        #expect(index.value(.highPressure, on: day(1, 1)) == nil)
    }
}
