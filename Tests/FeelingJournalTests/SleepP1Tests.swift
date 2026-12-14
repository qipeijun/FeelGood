import Foundation
import Testing
import FeelingJournal

struct SleepP1Tests {
    var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = .gmt
        return value
    }
    func t(_ min: Int) -> Date { Date(timeIntervalSince1970: 1767225600 + Double(min * 60)) }
    func row(_ start: Int, _ end: Int, _ phase: SleepPhase = .core) -> SleepSample {
        SleepSample(id: UUID(), start: t(start), end: t(end), phase: phase, source: "表")
    }

    @Test func correctionSurvivesRefreshAndUndoUsesCurrentSource() throws {
        var edits = SleepEdits()
        let raw = [row(-30, 30)]
        func minutes(_ source: [SleepSample]) -> Double? {
            SleepReview(samples: source, naps: [], calendar: calendar, edits: edits)
                .day(t(0), calendar: calendar).mainDuration.map { $0 / 60 }
        }
        try edits.add(.awake, start: t(-5), end: t(5))
        #expect(minutes(raw) == 50)
        edits = try JSONDecoder().decode(SleepEdits.self, from: JSONEncoder().encode(edits))
        #expect(minutes(raw) == 50)
        edits.items.removeAll()
        #expect(minutes(raw) == 60)
        #expect(minutes([]) == nil)
        #expect(throws: SleepEdits.Invalid.self) { try edits.add(.sleep, start: t(0), end: t(-1)) }
    }

    @Test func manualNightFlowsThroughReportsAndSplitPreservesStages() throws {
        var edits = SleepEdits()
        try edits.add(.sleep, start: t(-60), end: t(360))
        let index = PeriodComparisonIndex(health: HealthReview(sleepEdits: edits), entries: [], now: t(900), calendar: calendar)
        #expect(index.value(.sleep, on: t(0)) == 25200)
        edits.items.removeAll()
        try edits.add(.split, start: t(30), end: t(50))
        let rows = [row(-60, 360)]
        let split = SleepReview(samples: rows, naps: [], calendar: calendar, edits: edits)
        #expect(split.day(t(0), calendar: calendar).mainDuration == 18600.0)
        try edits.add(.merge, start: t(30), end: t(50))
        let merged = SleepReview(samples: rows, naps: [], calendar: calendar, edits: edits)
        #expect(merged.day(t(0), calendar: calendar).night?.summary.core == 24000)
    }

    @Test func goalsByEffectiveDateExcludeNapAndMissingTargets() throws {
        var schedule = SleepSchedule()
        var plan = SleepSchedule.Plan()
        plan.work.duration = 480
        plan.rest.duration = nil
        schedule.plans[t(-1440)] = plan
        schedule.exceptions[t(-1440)] = false
        let index = SleepReview(samples: [row(-60, 360), row(780, 840)], naps: [], calendar: calendar)
        let report = SleepTrend(index: index, schedule: schedule, ending: t(0), period: .week7, calendar: calendar)
        #expect(report.shortfall == 3600)
        #expect(report.streak == 1)
        #expect(report.days.last?.sleep.observedNapDuration == 3600)
        #expect(report.days.first?.gap == nil)
        #expect(schedule.goal(t(-1440), calendar: calendar).duration == nil)
        #expect(SleepSchedule.clockDifference(10, 1430) == 20)
    }

    @Test func temperatureUsesOnlyEarlierSameSourceNights() throws {
        let points = (0...7).map { i in
            SleepVitalPoint(id: UUID(), date: t(-1440 * i + 30), value: i == 0 ? 36.6 : 36.1, source: "表")
        }
        let series = SleepVitals(metric: .temperature, points: points + points)
        let nights = (0...7).map { DateInterval(start: t(-1440 * $0), duration: 3600) }
        #expect(series.statistics(in: nights[0])?.count == 1)
        #expect(series.deviation(in: nights[0], history: nights) == 0.5)
        #expect(series.deviation(in: nights[0], history: [nights[1]]) == nil)
        #expect(SleepVital.oxygen.displayValue(0.97) == 97)
    }

    @Test func napAndPrivateReportDoNotLeakUnselectedData() {
        let review = SleepReview(samples: [row(-60, 300), row(780, 810)], naps: [], calendar: calendar)
        let night = review.day(t(0), calendar: calendar)
        #expect(night.automaticNaps.first?.duration == 1800)
        let report = SleepTrend(index: review, schedule: SleepSchedule(), ending: t(0), period: .week7, calendar: calendar)
        let lines = SleepShare.lines(report, kind: .night, privacy: .init(), body: "秘密指标", feeling: "秘密感受")
        #expect(!lines.joined().contains("秘密"))
        #expect(!lines.joined().contains(":"))
        #expect(SleepShare.lines(report, kind: .change, privacy: .init()).isEmpty)
    }

    @Test func restoredAdjustmentAndSourcePriority() throws {
        var edits = SleepEdits()
        edits.preferredSource = "表"
        let raw = [row(-60, 360), SleepSample(id: UUID(), start: t(-20), end: t(0), phase: .awake, source: "其他")]
        try edits.add(.adjust, start: t(-90), end: t(300), original: DateInterval(start: t(-60), end: t(360)))
        try edits.add(.awake, start: t(20), end: t(30))
        let restored = try JSONDecoder().decode(SleepEdits.self, from: JSONEncoder().encode(edits))
        let index = SleepReview(samples: raw, naps: [], calendar: calendar, edits: restored)
        let day = index.day(t(0), calendar: calendar)
        #expect(day.mainDuration == 22800)
        #expect(day.night?.summary.core == 21000)
        #expect(index.resolutions.contains { $0.reason == .preferred && $0.records.count == 2 })
        #expect(throws: SleepEdits.Invalid.self) { try edits.add(.ignore, start: t(10), end: t(0)) }
    }

    @Test func leapDayAndNewYearUseCalendarDays() throws {
        let end = try #require(calendar.date(from: DateComponents(year: 2024, month: 3, day: 1)))
        let index = SleepReview(samples: [], naps: [], calendar: calendar)
        for (period, count) in [(SleepPeriod.year, 61), (.quarter, 61), (.month, 1), (.quarter90, 90), (.month28, 28)] {
            let report = SleepTrend(index: index, schedule: .init(), ending: end, period: period, calendar: calendar)
            #expect(report.days.count == count)
            #expect(report.shortfall == nil)
        }
    }

    @Test func candidateDismissAndNapEdits() {
        let bed = row(750, 780, .inBed)
        let raw = [bed, row(790, 820)]
        var edits = SleepEdits()
        func day(_ naps: [Nap]) -> SleepDay {
            SleepReview(samples: raw, naps: naps, calendar: calendar, edits: edits).day(t(0), calendar: calendar)
        }
        #expect(day([]).naps.first?.status == .pending)
        #expect(day([]).totalDuration == 1800)
        let edited = Nap(id: bed.id, start: t(780), end: t(810), source: bed.source, status: .confirmed)
        #expect(day([edited]).totalDuration == 2400)
        edits.dismissed.insert(bed.id)
        #expect(day([]).naps.isEmpty)
    }

    @Test func shareOnlyComparesMatchingGoalsAndReappliesPrivacy() {
        let index = SleepReview(samples: (0..<14).map { row(-1440 * $0 - 60, -1440 * $0 + ($0 >= 7 ? 300 : 360)) },
                                naps: [], calendar: calendar)
        var schedule = SleepSchedule()
        var plan = SleepSchedule.Plan()
        plan.work.duration = 480
        plan.rest.duration = 480
        schedule.plans[t(-1440 * 14)] = plan
        func lines(_ kind: SleepShare.Kind, _ period: SleepPeriod, _ privacy: SleepShare.Privacy = .init()) -> String {
            let report = SleepTrend(index: index, schedule: schedule, ending: t(0), period: period, calendar: calendar)
            return SleepShare.lines(report, kind: kind, privacy: privacy, body: "身体", feeling: "感受").joined()
        }
        #expect(lines(.change, .fortnight).contains("1小时"))
        var selection = SleepShare.Privacy()
        selection.morning = true
        #expect(lines(.night, .week7, selection).contains("感受"))
        #expect(!lines(.night, .week7, selection).contains("身体"))
        #expect(!lines(.night, .week7).contains("感受"))
        #expect(!lines(.week, .week).isEmpty)
        #expect(!lines(.month, .month).isEmpty)
        schedule.plans[t(-1440 * 6)] = .init()
        #expect(lines(.change, .fortnight).isEmpty)
    }

    @Test func disjointAdjustmentRejectedAndCalendarUsesWakeDay() throws {
        var edits = SleepEdits()
        let original = DateInterval(start: t(-60), end: t(300))
        #expect(throws: SleepEdits.Invalid.self) {
            try edits.add(.adjust, start: t(600), end: t(700), original: original)
        }
        try edits.add(.awake, start: t(-45), end: t(-30))
        let review = SleepReview(samples: [row(-60, 300)], naps: [], calendar: calendar, edits: edits)
        #expect(review.editedDays == [t(0)])
    }

    @Test func groupedTrendRetainsMissingAndDrilldown() throws {
        let rows = SleepTrend(index: SleepReview(samples: [row(-60, 300), row(1380, 1860)], naps: [], calendar: calendar),
                              schedule: .init(), ending: t(1440), period: .year, calendar: calendar).days
        let groups = SleepTrend.buckets(rows, period: .year, calendar: calendar) { $0.night?.duration }
        #expect(groups.count == 1)
        #expect(groups.first?.mean == 25200)
        #expect(groups.first?.trace == t(1440))
        #expect(groups.first?.values.count == 2)
    }

    @Test func diskRestoreReconcilesHomeAndReport() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = LocalFile<SleepEdits>(folder.appending(path: "edits.json"), protected: true)
        var edits = SleepEdits()
        try edits.add(.awake, start: t(-5), end: t(5))
        try file.save(edits)
        let raw = [row(-30, 30)]
        for expected in [3000.0, 3600.0] {
            var loaded = try #require(try file.load())
            let health = HealthReview(sleep: raw, sleepEdits: loaded)
            let analysis = ReviewAnalysis(health: health, naps: [], entries: [], calendar: calendar,
                                          now: t(720), trendDate: t(0), reportDate: t(0))
            #expect(analysis.recent.lastNight?.duration == expected)
            #expect(analysis.homeHealth.days.first { $0.id == t(0) }?.night == expected)
            #expect(analysis.index.value(.sleep, on: t(0)) == expected)
            loaded.items.removeAll()
            try file.save(loaded)
        }
    }
}
