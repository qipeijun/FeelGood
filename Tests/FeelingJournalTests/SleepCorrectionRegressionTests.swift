import Foundation
import Testing
import FeelingJournal

extension SleepP1Tests {
    @Test func repeatedAdjustmentsRestoreStagesBeforeExtending() throws {
        let samples = [row(-60, 360), row(360, 420, .rem)]
        var edits = SleepEdits()
        func day() -> SleepDay {
            SleepReview(samples: samples, naps: [], calendar: calendar, edits: edits).day(t(0), calendar: calendar)
        }
        try edits.add(.adjust, start: t(-60), end: t(360), original: day().mainInterval)
        #expect(day().mainDuration == 25200)
        try edits.add(.adjust, start: t(-60), end: t(420), original: day().mainInterval)
        edits = try JSONDecoder().decode(SleepEdits.self, from: JSONEncoder().encode(edits))
        #expect(day().night?.summary.rem == 3600)
        #expect(day().mainDuration == 28800)
        try edits.add(.adjust, start: t(-60), end: t(450), original: day().mainInterval)
        #expect(day().mainDuration == 30600)
        #expect(day().night?.gaps.isEmpty == true)
        edits.items.removeLast(2)
        #expect(day().mainDuration == 25200)
    }

    @Test func duplicateCorrectionNeedsOneUndo() throws {
        var edits = SleepEdits()
        for _ in 0..<2 { try edits.add(.awake, start: t(20), end: t(30)) }
        #expect(edits.items.count == 1)
        edits.items.removeLast()
        let review = SleepReview(samples: [row(0, 60)], naps: [], calendar: calendar, edits: edits)
        #expect(review.day(t(0), calendar: calendar).mainDuration == 3600)
    }

    @Test func correctedAwakeWinsOverConfirmedNapAndOverlappingWatch() throws {
        let nap = Nap(start: t(780), end: t(810), source: "本人", status: .confirmed)
        var edits = SleepEdits()
        func day() -> SleepDay {
            SleepReview(samples: [row(-60, 360), row(780, 795)], naps: [nap],
                        calendar: calendar, edits: edits).day(t(0), calendar: calendar)
        }
        try edits.add(.awake, start: t(790), end: t(800))
        let corrected = SleepReview(samples: [], naps: [nap], calendar: calendar, edits: edits)
        #expect(corrected.confirmedDuration(of: nap) == 1200)
        #expect(corrected.day(t(0), calendar: calendar).totalDuration == 1200)
        #expect(day().observedNapDuration == 1200)
        #expect(day().totalDuration == 26400)
        try edits.add(.awake, start: t(780), end: t(810))
        #expect(day().observedNapDuration == nil)
        #expect(day().totalDuration == 25200)
        edits.items.removeAll()
        #expect(day().observedNapDuration == 1800)
        #expect(day().totalDuration == 27000)
    }

    @Test func completeNightsOnlyForMeanButPartialNightStillReadable() throws {
        let samples = [row(-1500, -1020), row(-60, 60), row(120, 240)]
        let review = SleepReview(samples: samples, naps: [], calendar: calendar)
        let history = SleepHistory(index: review, calendar: calendar)
        let mean = history.compare(t(1440), against: .mean28).rows[.sleep]
        #expect(mean?.referenceCount == 1)
        #expect(mean?.reference == 28800)
        #expect(history.compare(t(1440), against: .previous).rows[.sleep]?.reference == 14400)
        let report = SleepTrend(index: review, schedule: .init(), ending: t(0), period: .week, calendar: calendar)
        #expect(SleepShare.lines(report, kind: .week, privacy: .init()).contains("平均睡眠 8小时0分"))
        let analysis = ReviewAnalysis(health: HealthReview(sleep: samples), naps: [], entries: [], calendar: calendar,
                                      now: t(800), trendDate: t(0), reportDate: t(0))
        #expect(analysis.trend[.week]?[.sleep]?.current.average == 28800)
        #expect(analysis.recent.lastNight?.duration == 14400)
    }

    @Test func reclassificationAloneTriggersBothChanges() throws {
        let samples = [row(-60, 180), row(210, 420)]
        let original = SleepReview(samples: samples, naps: [], calendar: calendar)
        var edits = SleepEdits()
        try edits.add(.split, start: t(180), end: t(210))
        let split = SleepReview(samples: samples, naps: [], calendar: calendar, edits: edits)
        let change = try #require(split.changes(from: original, calendar: calendar)[t(0)])
        #expect(change.previous?.mainDuration == 27000)
        #expect(change.current?.mainDuration == 14400)
        #expect(change.current?.observedNapDuration == 12600)
        #expect(change.summary.contains("午睡"))
        #expect(original.changes(from: split, calendar: calendar)[t(0)]?.summary.contains("午睡") == true)
        #expect(split.changes(from: split, calendar: calendar).isEmpty)
        try edits.add(.merge, start: t(180), end: t(210))
        let merged = SleepReview(samples: samples, naps: [], calendar: calendar, edits: edits)
        let restored = try #require(merged.changes(from: split, calendar: calendar)[t(0)])
        #expect(restored.current?.mainDuration == 27000)
        #expect(restored.current?.observedNapDuration == nil)
        #expect(restored.summary.contains("午睡"))
    }

    @Test func conflictingSourcesFollowWakeDayEvenWithoutAMainInterval() {
        let samples = [row(-60, 420), row(-60, -15, .awake), row(-15, 420, .awake),
                       row(1380, 1860), row(1380, 1860, .awake)]
        let index = SleepReview(samples: samples, naps: [], calendar: calendar)
        let evidence = index.sourceRows(on: t(0), calendar: calendar)
        #expect(index.day(t(0), calendar: calendar).mainDuration == nil)
        #expect(evidence.count == 2)
        #expect(evidence.allSatisfy { $0.reason == .uncertain && $0.records.count == 2 && $0.selected == nil })
        #expect(index.sourceRows(on: t(-1440), calendar: calendar).isEmpty)
        #expect(index.sourceRows(on: t(1440), calendar: calendar).count == 1)
        let alternative = SleepSample(id: UUID(), start: t(-60), end: t(420), phase: .awake, source: "应用")
        let chosen = SleepReview(samples: [samples[0], alternative], naps: [], calendar: calendar, preferredSource: "表")
        #expect(chosen.sourceRows(on: t(0), calendar: calendar).first?.reason == .preferred)
        #expect(chosen.day(t(0), calendar: calendar).mainDuration == 28800)
    }

    @Test func missingNightExcludedButRecordedWakeCounts() {
        let partial = [row(-60, 60), row(120, 240)]
        for complete in [true, false] {
            let samples = partial + (complete ? [row(60, 120, .awake)] : [])
            let review = SleepReview(samples: samples, naps: [], calendar: calendar)
            let trend = SleepTrend(index: review, schedule: .init(), ending: t(0), period: .month, calendar: calendar)
            let values = trend.days.compactMap { $0.night?.durationForAverage }
            #expect(values.count == (complete ? 1 : 0))
            #expect(SleepShare.lines(trend, kind: .month, privacy: .init()).isEmpty == !complete)
            #expect(!SleepShare.lines(trend, kind: .night, privacy: .init()).isEmpty)
        }
    }

    @Test func restoredOnsetRespectsEarlierAwakeCorrection() throws {
        let samples = [row(-60, 360)]
        var edits = SleepEdits()
        try edits.add(.awake, start: t(-40), end: t(-30))
        let original = DateInterval(start: t(-60), end: t(360))
        for _ in 0..<2 {
            try edits.add(.adjust, start: t(0), end: t(360), original: original)
        }
        #expect(edits.items.count == 2)
        try edits.add(.adjust, start: t(-60), end: t(360), original: DateInterval(start: t(0), end: t(360)))
        let review = SleepReview(samples: samples, naps: [], calendar: calendar, edits: edits)
        let night = try #require(review.day(t(0), calendar: calendar).night)
        #expect(night.summary.core == 24600)
        #expect(night.summary.awake == 600)
        #expect(night.gaps.isEmpty)
    }
}
