import Foundation
import Testing
@testable import FeelingJournal

private typealias F = StressFixture
struct StressHistoryTests {
    @Test func backgroundMergeKeepsNewerUserEdits() {
        var journal = StressJournal()
        let inputs = F.history + [F.sample(1, 90)]
        let range = DateInterval(start: F.start, end: F.at(60))
        journal.replace(inputs, interval: range, now: F.at(2), calendar: F.calendar)
        var computed = journal
        computed.replace(inputs + [F.sample(16, 68)], interval: range, now: F.at(18), calendar: F.calendar)
        journal.correct(F.start, context: "开会")
        journal.mergeReadings(from: computed)
        #expect(journal.history.count == 2)
        #expect(journal.corrections[F.start] == "开会")
        journal.replace([], interval: range, now: F.at(31), calendar: F.calendar)
        journal.mergeReadings(from: computed)
        #expect(journal.history.isEmpty)
    }

    @Test func overlapAndCrossDayDeletion() throws {
        var journal = StressJournal()
        let samples = F.history + [F.sample(8, 87), F.sample(1446, 86)]
        let range = DateInterval(start: F.start, end: F.at(1500))
        journal.replace(samples, interval: range, now: range.end, calendar: F.calendar)
        journal.correct(F.start, context: "会议")
        let shifted = DateInterval(start: F.at(5), end: F.at(1500))
        journal.replace(samples, interval: shifted, now: range.end, calendar: F.calendar)
        #expect(journal.history.map(\.id) == [F.start, F.at(1440)])
        #expect(journal.corrections[F.start] == "会议")
        let entry = FeelingEntry(feeling: .pressureLow, occurredAt: F.at(8), recordedAt: F.at(10), note: "")
        let report = journal.report(interval: range, calendar: F.calendar, entries: [entry])
        #expect(report.validDays == 2 && report.observedDays == 2)
        #expect(report.days.first?.pressure == [entry])
        #expect(report.tiers.isEmpty)
        journal.replace(F.history + [samples.last!], interval: range, now: range.end, calendar: F.calendar)
        #expect(journal.corrections.isEmpty)
        #expect(journal.report(interval: range, calendar: F.calendar, entries: [entry]).validDays == 1)
    }

    @Test func requeryOutsideCurrentPeriodPreservesFirstSeen() throws {
        var journal = StressJournal()
        let sample = F.sample(1, 80)
        func ingest(_ time: Int, _ interval: DateInterval, _ readings: [StressSample]) {
            journal.ingest(StressInput(readings: readings, received: F.at(time), workouts: [], sleep: [],
                                       practices: [], recovery: 0), interval: interval, calendar: F.calendar)
        }
        let today = DateInterval(start: F.start, end: F.at(60))
        ingest(4, today, [sample])
        ingest(6, DateInterval(start: F.at(-1440), end: F.at(-1300)), [])
        ingest(60, today, [sample])
        #expect(journal.history.first?.received == F.at(4))
    }

    @Test func calibrationCountsOnlyExplicitContextFeedback() {
        var journal = StressJournal()
        journal.calibration = .init(start: F.start, calendar: F.calendar, workHours: 10..<11)
        journal.replace(F.history + [F.sample(1, 90)], interval: .init(start: F.start, end: F.at(10)),
                        now: F.at(10), calendar: F.calendar)
        let policy = StressAlertPolicy(enabled: true, authorized: true, quiet: false, freshness: 900,
                                       cooldown: 900, consecutive: 2)
        let decision = journal.observeLatest(at: F.at(10), policy: policy, confirmed: true)
        #expect(decision == .silentCandidate)
        #expect(journal.calibration?.report.silentCandidates == 1)
        #expect(journal.calibration?.report.reportedUnsuitable == 0)
        journal.calibration?.markUnsuitable(F.start, value: true)
        #expect(journal.calibration?.report.reportedUnsuitable == 1)
    }

    @Test func replaceDeleteAndRestore() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: path) }
        let file = LocalFile<StressJournal>(path.appendingPathComponent("journal.json"), protected: true)
        var journal = StressJournal()
        let inputs = F.history + [F.sample(2, 86), F.sample(5, 17, .sdnn)]
        let period = DateInterval(start: F.start, end: F.at(60))
        journal.replace(inputs, interval: period, now: period.end, calendar: F.calendar)
        let id = try #require(journal.history.first?.id)
        journal.correct(id, context: "会议")
        journal.replace(inputs, interval: period, now: period.end, calendar: F.calendar)
        try file.save(journal)
        var restored = try #require(try file.load())
        #expect(restored.history.count == 1)
        #expect(restored.corrections[id] == "会议")
        let old = restored.snapshot(at: F.at(60))
        restored.replace([], interval: period, now: F.at(61), calendar: F.calendar)
        #expect(restored.history.isEmpty)
        #expect(restored.corrections.isEmpty)
        let deleted = restored.snapshot(at: F.at(61))
        #expect(deleted.supersedes(old))
        #expect(!old.supersedes(deleted))
        #expect(!old.supersedes(old))
        #expect(deleted.points.isEmpty)
    }

    @Test func reportSeparatesValidDatesAndFeedback() {
        var journal = StressJournal()
        let period = DateInterval(start: F.start, end: F.at(60))
        journal.replace(F.history + [F.sample(1, 85), F.sample(17, 65), F.sample(31, 90, context: .exercise)],
                        interval: period, now: period.end, calendar: F.calendar)
        let r = Relaxation(id: UUID(), kind: .interaction, start: F.start, end: F.at(2), completed: true, feedback: nil)
        journal.record(r)
        journal.record(r)
        let report = journal.report(interval: period, calendar: F.calendar)
        #expect(report.total == 2)
        #expect(report.days.count == 1)
        #expect(report.completed == 1)
        #expect(report.feedback.isEmpty)
        #expect(report.days[0].sleep == nil)
        #expect(report.days[0].pressure.isEmpty)
    }
}
