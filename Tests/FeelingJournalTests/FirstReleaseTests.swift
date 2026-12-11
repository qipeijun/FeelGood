import Foundation
import Testing
import FeelingJournal

struct FirstReleaseTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    private func date(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)))
    }

    @Test func sleepUsesWakeDateAndDoesNotCountPendingOrOverlappingTimeTwice() throws {
        let start = try date(12, 23)
        let end = try date(13, 6, 15)
        let napStart = try date(13, 13)
        let napEnd = try date(13, 13, 40)
        let main = SleepSample(id: UUID(), start: start, end: end, phase: .asleep, source: "表")
        let duplicate = SleepSample(id: UUID(), start: start.addingTimeInterval(300), end: end, phase: .core, source: "第二块表")
        let bed = SleepSample(id: UUID(), start: napStart, end: napEnd, phase: .inBed, source: "苹果健康")
        let snapshot = SleepReview.day(end, samples: [main, duplicate, bed], naps: [], calendar: calendar)
        #expect(snapshot.mainDuration == Double(435 * 60))
        #expect(snapshot.totalDuration == Double(435 * 60))
        #expect(try SleepReview.day(date(12), samples: [main, duplicate], naps: [], calendar: calendar).totalDuration == nil)
        var nap = try #require(snapshot.naps.first)
        #expect(nap.status == .pending)
        nap.status = .confirmed
        let confirmed = SleepReview.day(end, samples: [main, duplicate, bed], naps: [nap], calendar: calendar)
        #expect(confirmed.totalDuration == Double(475 * 60))
        #expect(confirmed.mainDuration == Double(435 * 60))
        let overlap = SleepSample(id: UUID(), start: napStart, end: napEnd, phase: .asleep, source: "另一个来源")
        #expect(SleepReview.day(end, samples: [main, overlap], naps: [nap], calendar: calendar).totalDuration == Double(475 * 60))
    }

    @Test func overnightSampleAppearsOnlyOnWakeDateAndUpdatesReportAfterDeletion() throws {
        let beforeMidnight = SleepSample(id: UUID(), start: try date(8, 23), end: try date(8, 23, 45),
                                        phase: .core, source: "表")
        let afterMidnight = SleepSample(id: UUID(), start: try date(9), end: try date(9, 7),
                                       phase: .core, source: "表")
        let previousDay = try date(8)
        let wakeDay = try date(9)
        let review = SleepReview(samples: [beforeMidnight, afterMidnight], naps: [])
        #expect(review.day(previousDay, calendar: calendar).samples.isEmpty)
        let original = review.day(wakeDay, calendar: calendar)
        #expect(original.samples == [beforeMidnight, afterMidnight])
        #expect(original.mainDuration == Double(465 * 60))

        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            .appending(path: "reports.json")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let history = ReportHistory(fileURL: file)
        let first = try history.reconcile(key: "day", version: 1, count: original.samples.count, input: [original])
        let edited = SleepReview.day(wakeDay, samples: [afterMidnight], naps: [], calendar: calendar)
        #expect(edited.mainDuration == Double(420 * 60))
        let revision = try history.reconcile(key: "day", version: 1, count: edited.samples.count,
                                             input: [edited], now: first.generatedAt.addingTimeInterval(60))
        #expect(revision.wasRecomputed)
    }

    @Test func confirmedNapCountsOnlyTimeOutsideMainSleep() throws {
        let day = try date(9)
        let sleep = SleepSample(id: UUID(), start: try date(8, 23), end: try date(9, 7),
                                phase: .asleep, source: "表")
        let covered = Nap(start: try date(9, 6, 30), end: try date(9, 7), source: "本人", status: .confirmed)
        let partial = Nap(start: try date(9, 6, 30), end: try date(9, 7, 20), source: "本人", status: .confirmed)
        let entireOverlap = SleepReview.day(day, samples: [sleep], naps: [covered], calendar: calendar)
        #expect(entireOverlap.totalDuration == Double(480 * 60))
        #expect(entireOverlap.observedNapDuration == nil)
        #expect(entireOverlap.naps == [covered])
        let partialOverlap = SleepReview.day(day, samples: [sleep], naps: [partial], calendar: calendar)
        #expect(partialOverlap.mainDuration == Double(480 * 60))
        #expect(partialOverlap.observedNapDuration == Double(20 * 60))
        #expect(partialOverlap.totalDuration == Double(500 * 60))
        let previousNight = Nap(start: try date(8, 22, 50), end: try date(8, 23, 30),
                                source: "本人", status: .confirmed)
        let previousDay = SleepReview.day(try date(8), samples: [sleep], naps: [previousNight], calendar: calendar)
        #expect(previousDay.observedNapDuration == Double(10 * 60))
        #expect(previousDay.totalDuration == Double(10 * 60))
    }

    @Test func reportUsesFourPairsAndRetainsTheLatestAfternoonEntry() throws {
        let sample: [(Int, Int)] = [(7, 370), (8, 425), (9, 380), (11, 450), (13, 435)]
        let durations = try Dictionary(uniqueKeysWithValues: sample.map { (try date($0.0), Double($0.1 * 60)) })
        let feedback: [(Int, Feeling)] = [(7, .pressureHigh), (9, .pressureHigh), (10, .pressureMid),
                                          (11, .pressureMid), (13, .pressureLow)]
        let entries = try feedback.map { day, feeling in
            let time = try date(day, 15, 20)
            return FeelingEntry(feeling: feeling, occurredAt: time, recordedAt: time, note: "")
        }
        let wednesday = try date(9)
        let original = WeeklyPressureReview(containing: wednesday, calendar: calendar, entries: entries) { durations[$0] }
        #expect(original.days.count == 7)
        #expect(original.pairs.count == 4)
        #expect(original.comparison?.shorterHigh == 2)
        let updateTime = try date(9, 17)
        let replacement = FeelingEntry(feeling: .pressureMid, occurredAt: updateTime, recordedAt: updateTime, note: "")
        let boundary = try date(9, 18)
        let excluded = FeelingEntry(feeling: .pressureHigh, occurredAt: boundary, recordedAt: boundary, note: "")
        let updated = WeeklyPressureReview(containing: wednesday, calendar: calendar,
                                           entries: entries + [replacement, excluded]) { durations[$0] }
        #expect(updated.pairs.first { $0.day == wednesday }?.entry.id == replacement.id)
        #expect(updated.comparison?.shorterHigh == 1)
        let tied = WeeklyPressureReview(containing: wednesday, calendar: calendar, entries: entries) { _ in 380 * 60 }
        #expect(tied.comparison == nil)
    }

    @Test func weightUsesTheFirstValidReadingPerSourceAndDay() throws {
        let entries = try [(7, 7, 70.0, "Keep"), (7, 8, 73.0, "Keep"), (9, 6, 72.0, "Keep"),
                           (8, 8, 100.0, "手工"), (10, 7, -1.0, "Keep")].map { day, hour, value, source in
            HealthReading(id: UUID().uuidString, metric: .weight, date: try date(day, hour), value: value, source: source)
        }
        let review = HealthReview(readings: entries + entries)
        let result = try #require(review.weightAverage(endingOn: date(13), sourceKey: "Keep", calendar: calendar))
        #expect(result.average == 71)
        #expect(result.count == 2)
        #expect(review.readings.count == 4)
        let chart = try review.weightAverages(on: [date(13), date(16)], calendar: calendar)
        #expect(chart.map(\.sourceKey) == ["Keep", "手工"])
        #expect(chart.map(\.average) == [71, 100])
        #expect(chart.map(\.count) == [2, 1])
    }

    @Test func watchOutboxPersistsUntilAcknowledgedAndDeletionSurvivesReplay() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let when = try date(9, 15, 20)
        let entry = FeelingEntry(feeling: .pressureHigh, occurredAt: when, recordedAt: when,
                                 note: "仅测试", source: .watchSelfReport)
        let outboxFile = LocalFile<WatchOutbox>(folder.appending(path: "outbox.json"))
        var outbox = WatchOutbox()
        outbox.enqueue(entry)
        outbox.enqueue(entry)
        try outboxFile.save(outbox)
        #expect(try outboxFile.load()?.pending == [entry])
        outbox.acknowledge(entry.id)
        try outboxFile.save(outbox)
        #expect(try outboxFile.load()?.pending.isEmpty == true)

        let file = folder.appending(path: "journal.json")
        try LocalFile<[FeelingEntry]>(file).save([entry])
        let journal = FeelingJournal(fileURL: file)
        #expect(try journal.allEntries() == [entry])
        try journal.delete(entry.id)
        try FeelingJournal(fileURL: file).save(entry)
        #expect(try journal.allEntries().isEmpty)
    }

    @Test func reportUpdatesOnCorrectionAndIsStableForRepeatedInput() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "reports.json")
        let history = ReportHistory(fileURL: file)
        let first = try history.reconcile(key: "week", version: 1, count: 2, input: [1, 2], now: date(9))
        let repeated = try history.reconcile(key: "week", version: 1, count: 2, input: [1, 2], now: date(10))
        #expect(repeated == first)
        let reduced = try history.reconcile(key: "week", version: 1, count: 1, input: [2], now: date(11))
        #expect(reduced.wasRecomputed)
        #expect(reduced.firstGeneratedAt == first.generatedAt)
        #expect(reduced.count == 1)
    }
    @Test func periodCountsDatesAndKeepsMissingDistinctFromZero() throws {
        let day = try date(9)
        let next = try date(10)
        let moment = FeelingEntry(feeling: .calm, occurredAt: day, recordedAt: day, note: "")
        let second = FeelingEntry(feeling: .calm, occurredAt: day.addingTimeInterval(3600), recordedAt: day, note: "")
        let allDay = FeelingEntry(feeling: .happy, occurredAt: day, recordedAt: day, note: "", allDay: true)
        let zero = HealthReading(id: "steps", metric: .steps, date: day, value: 0, source: "苹果健康")
        let workout = WorkoutReading(id: UUID(), start: day, end: day.addingTimeInterval(1320),
                                      duration: 1320, title: "步行", source: "表")
        let duplicate = WorkoutReading(id: UUID(), start: workout.start, end: workout.end,
                                         duration: workout.duration, title: workout.title, source: "手机")
        let current = PeriodReview(days: [day, next], health: HealthReview(readings: [zero], workouts: [workout, duplicate]),
                                   naps: [], entries: [moment, second, allDay], calendar: calendar)
        #expect(current.reportedDates(.calm) == [day])
        #expect(current.feedbackDates(.mood, allDay: true) == [day])
        #expect(current.feedback(on: day, kind: .mood, allDay: false) == [moment, second])
        #expect(current.feedback(on: day, kind: .mood, allDay: true) == [allDay])
        #expect(current.feedback(on: day, kind: .pressure, allDay: false).isEmpty)
        #expect(current.readingDates(.steps) == [day])
        #expect(current.dailyMean(.steps)?.mean == 0.0)
        #expect(current.workoutMinutes() == 22)
        #expect(current.health.workouts.count == 1)
    }

    @Test func watchKeepsTheLatestSleepSummaryWhenOlderStateArrives() throws {
        let day = try date(13)
        let old = WatchSleepSummary(day: day, sentAt: day, total: Double(435 * 60))
        let updated = WatchSleepSummary(day: day, sentAt: day.addingTimeInterval(60), total: Double(475 * 60))
        #expect(updated.supersedes(old))
        #expect(!old.supersedes(updated))
        #expect(try JSONDecoder().decode(WatchSleepSummary.self, from: JSONEncoder().encode(updated)) == updated)
    }

    @Test func cardiacComparisonUsesUniqueComparableDays() throws {
        let current = HealthReading(id: "now", metric: .hrv, date: try date(13, 9), value: 42, source: "表")
        let history = try (6...12).map { day in
            HealthReading(id: String(day), metric: .hrv, date: try date(day, 9), value: Double(day * 4), source: "表")
        }
        let distinctSource = HealthReading(id: "manual", metric: .hrv, date: try date(5, 9), value: 100, source: "手工")
        let review = HealthReview(readings: history + [current, distinctSource])
        #expect(review.cardiacReference(for: current, calendar: calendar)?.count == 7)
        #expect(review.cardiacReference(for: current, calendar: calendar)?.median == 36.0)
        #expect(HealthReview(readings: [current]).cardiacReference(for: current, calendar: calendar) == nil)
    }

}
