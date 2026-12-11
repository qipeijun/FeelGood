import Foundation
import Testing
import FeelingJournal

struct PresentationTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    private func date(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)))
    }

    @Test func durationFormatsAsHoursAndMinutesWithoutRawMinuteStrings() {
        #expect(DurationFormat.text(380 * 60) == "6小时20分")
        #expect(DurationFormat.text(435 * 60) == "7小时15分")
        #expect(DurationFormat.text(40 * 60) == "40分钟")
        #expect(DurationFormat.text(nil) == "暂无记录")
        let parts = DurationFormat.components(475 * 60)
        #expect(parts?.hours == 7)
        #expect(parts?.minutes == 55)
    }

    @Test func timelineFoldsMultipleSleepStagesIntoSingleSummaryAndSeparatesTracks() throws {
        let wakeDay = try date(9)
        let samples = [
            SleepSample(id: UUID(), start: try date(9, 0, 40), end: try date(9, 2, 0), phase: .deep, source: "Apple Watch"),
            SleepSample(id: UUID(), start: try date(9, 2, 0), end: try date(9, 5, 0), phase: .core, source: "Apple Watch"),
            SleepSample(id: UUID(), start: try date(9, 5, 0), end: try date(9, 6, 30), phase: .rem, source: "Apple Watch"),
            SleepSample(id: UUID(), start: try date(9, 6, 30), end: try date(9, 6, 40), phase: .awake, source: "Apple Watch"),
            SleepSample(id: UUID(), start: try date(9, 6, 40), end: try date(9, 7, 0), phase: .core, source: "Apple Watch")
        ]
        let sleepDay = SleepReview.day(wakeDay, samples: samples, naps: [], calendar: calendar)
        let weight = HealthReading(id: "w1", metric: .weight, date: try date(9, 7, 15), value: 72.4, source: "Keep")
        let feeling = FeelingEntry(
            feeling: .pressureHigh, occurredAt: try date(9, 15, 20), recordedAt: try date(9, 15, 20),
            note: "开会前有点紧张", source: .watchSelfReport
        )
        let workout = WorkoutReading(
            id: UUID(), start: try date(9, 18, 10), end: try date(9, 18, 32),
            duration: 22 * 60, title: "散步", source: "Apple Watch"
        )
        let events = TimelineEvent.buildDay(
            wakeDay, sleep: sleepDay, health: HealthReview(readings: [weight], workouts: [workout]),
            entries: [feeling], calendar: calendar
        )

        // 5 段原始分期折叠为 1 条昨夜睡眠摘要节点，加上称重、自觉压力和散步共 4 条。
        #expect(events.count == 4)
        let sleepNodes = events.filter {
            if case .sleepSummary = $0.payload { return true }
            return false
        }
        #expect(sleepNodes.count == 1)
        if case .sleepSummary(let duration, let summary) = sleepNodes[0].payload {
            #expect(duration == 370 * 60)
            #expect(summary.deep == 80 * 60)
            #expect(summary.core == 200 * 60)
            #expect(summary.rem == 90 * 60)
            #expect(summary.awake == 10 * 60)
            #expect(summary.hasDetailedStages)
        } else {
            Issue.record("Expected folded sleep summary node")
        }

        // 双轨区分：仅本人感受属于 feeling 轨，其余均属 measurement 轨。
        #expect(events.map(\.track) == [.measurement, .measurement, .feeling, .measurement])
    }

    @Test func todaySnapshotHandlesEmptyHealthFeelingAndPendingNap() throws {
        let today = try date(13, 16, 0)
        let empty = TodaySnapshot.build(
            today: today,
            sleep: SleepReview.day(today, samples: [], naps: [], calendar: calendar),
            health: HealthReview(),
            entries: [],
            calendar: calendar
        )
        #expect(empty.observation.tone == .empty)
        #expect(empty.todaySteps == nil)

        let nap = Nap(start: try date(13, 13, 20), end: try date(13, 14, 0), source: "卧床", status: .pending)
        let main = SleepSample(id: UUID(), start: try date(12, 23, 45), end: try date(13, 7, 0), phase: .core, source: "Apple Watch")
        let pressure = FeelingEntry(
            feeling: .pressureHigh, occurredAt: try date(13, 15, 20), recordedAt: try date(13, 15, 20),
            note: "项目评审", source: .iPhoneSelfReport
        )
        let populated = TodaySnapshot.build(
            today: today,
            sleep: SleepReview.day(today, samples: [main], naps: [nap], calendar: calendar),
            health: HealthReview(sleep: [main]),
            entries: [pressure],
            calendar: calendar
        )
        #expect(populated.observation.tone == .feelingAlert)
        #expect(populated.observation.headline.contains("自觉压力偏高"))
        #expect(populated.observation.subtitle.contains("项目评审"))
        #expect(populated.pendingNap?.id == nap.id)
    }

    @Test func moodCalendarKeepsCalmDistinctFromEmpty() throws {
        let calmDay = try date(9, 10, 0)
        let emptyDay = try date(10, 10, 0)
        let entry = FeelingEntry(feeling: .calm, occurredAt: calmDay, recordedAt: calmDay, note: "")
        let month = MoodCalendarDay.buildMonth(containing: calmDay, entries: [entry], calendar: calendar)
        #expect(month.count == 31)
        #expect(month.first { calendar.isDate($0.date, inSameDayAs: calmDay) }?.feeling == .calm)
        #expect(month.first { calendar.isDate($0.date, inSameDayAs: emptyDay) }?.feeling == nil)
    }

    @Test func weeklyInsightUsesZeroBasedSharedScaleAndUpdatesHeadlineOnCorrection() throws {
        let sample: [(Int, Int)] = [(7, 370), (9, 380), (11, 450), (13, 435)]
        let durations = try Dictionary(uniqueKeysWithValues: sample.map { (try date($0.0), Double($0.1 * 60)) })
        let entries = try [(7, Feeling.pressureHigh), (9, .pressureHigh), (11, .pressureMid), (13, .pressureLow)].map {
            FeelingEntry(feeling: $0.1, occurredAt: try date($0.0, 15, 20), recordedAt: try date($0.0, 15, 20), note: "")
        }
        let review = WeeklyPressureReview(containing: try date(9), calendar: calendar, entries: entries) { durations[$0] }
        let presentation = WeeklyInsightPresentation.build(from: review)

        #expect(presentation.headline == "睡得较短的 2 天，你都记了压力偏高。")
        #expect(presentation.shorterGroupText == "2/2 天偏高")
        #expect(presentation.longerGroupText == "0/2 天偏高")
        #expect(presentation.bars.count == 4)
        // 统一零基比例尺：周一 6h10 < 周三 6h20 < 周日 7h15 < 周五 7h30。
        let ratios = presentation.bars.map(\.normalizedRatio)
        #expect(ratios[0] < ratios[1])
        #expect(ratios[1] < ratios[3])
        #expect(ratios[3] < ratios[2])
        #expect(presentation.bars[1].durationText == "6小时20分")
    }

    @Test func cardiacRangeBandRequiresAtLeastSevenDistinctDays() throws {
        let sixDays = try (1...6).map { day in
            HealthReading(id: "h-\(day)", metric: .hrv, date: try date(day, 8), value: Double(40 + day), source: "Apple Watch")
        }
        #expect(CardiacRangeBand.build(metric: .hrv, endingOn: try date(13), readings: sixDays, calendar: calendar) == nil)

        let sevenDays = sixDays + [
            HealthReading(id: "h-7", metric: .hrv, date: try date(7, 8), value: 56, source: "Apple Watch")
        ]
        let band = try #require(CardiacRangeBand.build(metric: .hrv, endingOn: try date(13), readings: sevenDays, calendar: calendar))
        #expect(band.dayCount == 7)
        #expect(band.lower <= band.median && band.median <= band.upper)
    }
}
