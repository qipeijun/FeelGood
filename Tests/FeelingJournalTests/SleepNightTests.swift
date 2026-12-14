import Foundation
import Testing
import FeelingJournal

struct SleepNightTests {
    let midnight = Date(timeIntervalSince1970: 1_767_225_600) // 2026-01-01 UTC
    var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = .gmt
        return value
    }

    func time(_ minutes: Int) -> Date { midnight.addingTimeInterval(Double(minutes * 60)) }

    func sample(_ start: Int, _ end: Int, _ phase: SleepPhase, _ source: String = "表") -> SleepSample {
        SleepSample(id: UUID(), start: time(start), end: time(end), phase: phase, source: source)
    }

    func day(_ samples: [SleepSample]) -> SleepDay {
        SleepReview.day(midnight, samples: samples, naps: [], calendar: calendar)
    }

    @Test func overlappingOriginsAndUnstagedSleep() throws {
        let core = sample(-60, 0, .core)
        let input = [core, core, sample(-30, 0, .core, "应用"), sample(0, 60, .asleep)]
        let summary = try #require(SleepStageSummary.build(from: day(input)))
        #expect(summary.core == 3600)
        #expect(day(input) == day(input.reversed()))
    }

    @Test func disagreementAndPreferredSource() {
        let a = sample(-60, 60, .deep)
        let b = sample(0, 30, .rem, "应用")
        let review = SleepReview(samples: [a, b], naps: [])
        #expect(review.resolutions.map(\.reason) == [.single, .unstaged, .single])
        #expect(Set(review.resolutions.compactMap { $0.selected?.id }).count == 3)
        let chosen = SleepReview(samples: [a, b], naps: [], preferredSource: "应用")
        #expect(chosen.resolutions[1].selected?.phase == .rem)
        #expect(day([a, sample(0, 30, .awake)]).mainDuration == 5400)
        #expect(day([a]).mainDuration == 7200)
    }

    @Test(arguments: [59, 60, 61, 70])
    func interruptionBeforeMorningIsNotANap(minutes: Int) throws {
        let pieces = [sample(-60, 180, .core), sample(180 + minutes, 420, .deep), sample(780, 810, .rem)]
        let night = day(pieces)
        #expect(night.mainDuration == Double((480 - minutes) * 60))
        #expect(night.observedNapDuration == 1800)
        let summary = try #require(SleepStageSummary.build(from: night))
        #expect(summary.end == time(420))
        #expect(summary.rem == 0)
    }

    @Test func distinguishAwakeFromMissingAndBed() throws {
        let rows = [sample(-60, 180, .core), sample(250, 420, .deep), sample(-70, 425, .inBed)]
        let interrupted = try #require(day(rows).night)
        #expect(interrupted.gaps == [DateInterval(start: time(180), end: time(250))])
        #expect(interrupted.longestSleep.duration == 14400)
        #expect(interrupted.efficiency == nil)
        let tracked = try #require(day(rows + [sample(180, 200, .awake), sample(200, 250, .awake)]).night)
        #expect(tracked.runs(for: .awake).count == 1)
        #expect(tracked.gaps.isEmpty)
        #expect(tracked.latency == 600)
        #expect(tracked.efficiency == 410.0 / 495)
        #expect(tracked.midpoint == time(180))
        #expect(tracked.share(of: .deep) == 170.0 / 410)
        #expect(tracked.highlights.contains { $0.interval.start == time(250) })
    }

    func point(_ minute: Int, _ value: Double, _ metric: HealthMetric = .heartRate) -> HealthReading {
        HealthReading(id: "\(metric)-\(minute)", metric: metric, date: time(minute), value: value, source: "表")
    }

    @Test func sparseMeasurementsStayAtActualTimes() throws {
        let interval = DateInterval(start: time(-60), end: time(420))
        let readings = NightReadings(interval: interval, readings: [
            point(-65, 80), point(192, 60), point(196, 66), point(165, 31, .hrv), point(420, 95)
        ])
        let awake = DateInterval(start: time(190), end: time(198))
        #expect(readings.points(.hrv, in: awake).isEmpty)
        #expect(readings.points(.heartRate, in: awake).count == 2)
        #expect(readings.heart?.average == 63)
        #expect(readings.heart?.minimum.date == time(192))
        #expect(readings.before.first?.value == 80)
        #expect(readings.after.first?.value == 95)
    }

    @Test func lateSyncDoesNotConfuseReplaysFailuresAndDeletion() throws {
        let a = sample(-60, 180, .core)
        let b = sample(180, 300, .rem)
        var old = SleepReview(samples: [a], naps: [], calendar: calendar)
        for input in [[a,b], [a,b], [a]] {
            let updated = SleepReview(samples: input, naps: [], calendar: calendar)
            let changes = updated.changes(from: old, calendar: calendar)
            let original = old.day(midnight, calendar: calendar)
            if original == updated.day(midnight, calendar: calendar) {
                #expect(changes.isEmpty)
            } else {
                #expect(changes[midnight]?.previous?.mainDuration == original.mainDuration)
                #expect(changes[midnight]?.current?.mainDuration == day(input).mainDuration)
            }
            old = updated
        }
        let quality = HealthDataQuality().refreshing(HealthReview(sleep: [a]), failed: [],
            start: time(-100), at: time(300), observer: false)
        let failed = quality.refreshing(HealthReview(), failed: [.sleep], start: time(-100), at: time(400), observer: true)
        #expect(failed.cache.review.sleep == [a])
        #expect(failed.lastSuccess[.sleep] == time(300))
    }

    @Test func wakingAnswersPersistIndependently() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let log = WakingJournal(directory: dir, calendar: calendar)
        try log.save(.skipped, on: midnight)
        #expect(try log.entry(on: time(30)) == .skipped)
        #expect(try log.entry(on: time(-1)) == nil)
        let answer = WakingEntry.answered(.tired, [.coffee, .dreams])
        try log.save(answer, on: time(60))
        let reopened = WakingJournal(directory: dir, calendar: calendar)
        #expect(try reopened.entry(on: midnight) == answer)
        try reopened.save(.answered(.rested, []), on: midnight)
        #expect(try log.entry(on: midnight) == .answered(.rested, []))
        try log.save(nil, on: midnight)
        #expect(try reopened.entry(on: midnight) == nil)
    }

    @Test func comparisonUsesOnlyPreviousCalendarNights() throws {
        let rows = [sample(-60, 360, .deep), sample(-1500, -1140, .asleep), sample(-3000, -2610, .core)]
        let index = SleepReview(samples: rows, naps: [], calendar: calendar)
        let history = SleepHistory(index: index, calendar: calendar)
        let prior = history.referenceDates(for: midnight, reference: .mean28)
        #expect(prior.count == 28)
        #expect(prior.last == time(-1440))
        let result = history.compare(midnight, against: .mean28)
        #expect(result.rows[.sleep]?.difference == 2700.0)
        #expect(result.rows[.sleep]?.referenceCount == 2)
        #expect(result.rows[.deep]?.difference == nil)
        #expect(result.referenceNight == nil)
        #expect(history.compare(midnight, against: .date(midnight)).rows[.sleep]?.difference == 0)
        #expect(history.compare(midnight, against: .previous).rows[.sleep]?.difference == 3600)
        #expect(history.month(containing: midnight).count == 31)
    }

    @Test func crossMidnightAlignment() throws {
        let night = try #require(day([sample(-60, 300, .asleep)]).night)
        #expect(night.offset(of: time(30), alignment: .onset, calendar: calendar) == 5400)
        #expect(night.offset(of: time(-30), alignment: .clock, calendar: calendar) == -1800)
        #expect(night.offset(of: time(30), alignment: .clock, calendar: calendar) == 1800)
    }

    @Test func napDoesNotChangeOvernightTrendOrPressureInput() throws {
        let rows = [sample(-60, 0, .core), sample(-30, 0, .core, "应用"), sample(0, 60, .asleep)]
        let nap = Nap(start: time(780), end: time(810), source: "本人", status: .confirmed)
        let view = ReviewAnalysis(health: HealthReview(sleep: rows), naps: [nap], entries: [], calendar: calendar,
                                  now: time(1000), trendDate: midnight, reportDate: midnight)
        #expect(view.trend[.week]?[.sleep]?.current.average == 7200)
        #expect(view.index.value(.sleep, on: midnight) == 9000)
        let result = SleepReview.day(midnight, samples: rows, naps: [nap], calendar: calendar)
        #expect(result.night?.summary.core == 3600)
        #expect(result.night?.share(of: .asleep) == 0.5)
    }

    @Test func unresolvedGapsAndNoRecordsAreNotZero() {
        let history = SleepHistory(index: SleepReview(samples: [], naps: []), calendar: calendar)
        #expect(history.compare(midnight, against: .mean28).rows[.heart]?.referenceCount == 0)
        let bed = day([sample(-60, 420, .inBed)])
        #expect(bed.night == nil)
        let raw = [sample(-60, 180, .deep), sample(180, 240, .awake), sample(240, 420, .core)]
        let interval = DateInterval(start: time(-60), end: time(420))
        let a = NightReadings(interval: interval, readings: [point(0, 56)], failed: [.heartRate])
        #expect(a.heart == nil)
        let review = SleepReview(samples: raw, naps: [], calendar: calendar)
        let result = SleepHistory(index: review, calendar: calendar).compare(midnight, against: .date(midnight),
            readings: [midnight: a], entries: [midnight: .skipped])
        #expect(result.referenceEntry == .skipped)
        #expect(result.rows[.heart]?.difference == nil)
    }

    @Test func confirmedWatchStagesOutrankAnIsolatedThirdPartyRecord() throws {
        let watch = SleepSample(id: UUID(), start: time(-60), end: time(360),
                                phase: .core, source: "表", watchMeasurement: true)
        let foreign = sample(50, 55, .awake, "应用")
        let result = day([watch, foreign])
        #expect(result.mainDuration == 25200)
        let review = SleepReview(samples: [watch, foreign], naps: [], calendar: calendar)
        let empty = SleepReview(samples: [], naps: [], calendar: calendar)
        #expect(empty.changes(from: review, calendar: calendar)[midnight]?.summary.contains("暂无记录") == true)
        let input = SleepHistory(index: review, calendar: calendar)
        #expect(input.referenceDates(for: midnight, reference: .date(time(60))) == [midnight])
    }
}
