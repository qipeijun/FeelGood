import Foundation
import Testing
@testable import FeelingJournal

private typealias F = StressFixture

struct StressObservationTests {
    @Test func pairsOnlyPriorJudgmentsWithTheSameSource() throws {
        var plan = try #require(StressCalibration(consented: true, start: F.start, calendar: F.calendar,
                                                  weekdays: Set(1...7), minutes: 600..<601))
        let invite = try #require(plan.invitations.first)
        let policy = try #require(StressStudyPolicy(version: "pair", freshness: 900, cooldown: 900,
                                                    consecutive: 2, recovery: 300))
        let row = try #require(F.replay([F.sample(0, 90)]).records.first)
        plan.deliver(invite.id, at: invite.date, permitted: true)
        let answered = plan.answer(invite.id, value: .pressureHigh, at: invite.date, records: [row], window: 900)
        #expect(answered)
        var study = StressObservation(start: F.start, policy: policy)
        study.refresh([row], at: F.start)
        let report = study.summary(source: "S5", model: .pulseOnly, calibration: plan)
        #expect(report.paired == 1 && report.highWithoutCandidate == 1)
        var later = StressObservation(start: F.start, policy: policy)
        later.refresh([row], at: F.at(1))
        #expect(later.summary(source: "S5", model: .pulseOnly, calibration: plan).paired == 0)
    }

    @Test func validationSeparatesModelsAndLateObservations() throws {
        var journal = StressJournal()
        let policy = try #require(StressStudyPolicy(version: "fixture", freshness: 900, cooldown: 900,
                                                    consecutive: 2, recovery: 300))
        journal.startObservation(consented: false, at: F.start, policy: policy)
        #expect(journal.observation == nil)
        journal.startObservation(consented: true, at: F.start, policy: policy)
        var samples = F.history
        func read(_ minute: Int, _ new: [StressSample]) {
            samples += new
            journal.ingest(.init(readings: samples, received: F.at(minute), workouts: [], sleep: [],
                                 practices: [], recovery: 300),
                           interval: .init(start: F.start, end: F.at(minute)), calendar: F.calendar,
                           clock: { F.at(minute + (minute == 1441 ? 4 : 1)) })
        }
        read(3, [F.sample(1, 90), F.sample(2, 15, .sdnn)])
        read(18, [F.sample(16, 90)])
        read(1441, [F.sample(32, 92), F.sample(48, 66, context: .exercise)])
        let study = try #require(journal.observation)
        let a = study.summary(source: "S5", model: .combined)
        let b = study.summary(source: "S5", model: .pulseOnly)
        #expect(a.comparable == 1 && a.usable == 1)
        #expect(b.comparable == 1 && b.usable == 2)
        #expect(b.candidates == 1 && b.stale == 1)
        #expect(a.excluded[.exercise] == 1)
        #expect(b.meanReceiptDelay == (2 + 2 + 1409) * 60.0 / 3)
        #expect(b.meanDecisionDelay == 120)
        #expect(!a.displayAllowed && !b.reminderAllowed)
        #expect(study.summary(source: "S10", model: .pulseOnly).meanReceiptDelay == nil)
    }

    @Test func refreshRecordsOnlyFirstObservationAndSurvivesRestart() throws {
        var journal = StressJournal()
        let policy = try #require(StressStudyPolicy(version: "test", freshness: 900, cooldown: 900,
                                                    consecutive: 2, recovery: 300))
        journal.startObservation(consented: true, at: F.start, policy: policy)
        var readings = F.history
        func refresh(_ minute: Int) {
            var computed = journal
            computed.ingest(.init(readings: readings, received: F.at(minute), workouts: [], sleep: [],
                                  practices: [], recovery: policy.recovery),
                            interval: .init(start: F.start, end: F.at(minute)), calendar: F.calendar,
                            clock: { F.at(minute + 1) })
            journal.mergeReadings(from: computed)
        }
        #expect(journal.observation?.lastRun == nil)
        refresh(1)
        #expect(journal.observation?.lastRun == F.at(2))
        readings.append(F.sample(2, 90))
        refresh(3)
        readings.append(F.sample(16, 91))
        refresh(17)
        journal = try JSONDecoder().decode(StressJournal.self, from: JSONEncoder().encode(journal))
        readings.append(F.sample(18, 15, .sdnn))
        refresh(19)
        readings.append(F.sample(31, 92))
        refresh(33)
        let study = try #require(journal.observation)
        let pulse = study.results.filter { $0.model == .pulseOnly }
        let combined = study.results.filter { $0.model == .combined }
        #expect(pulse.map(\.decision) == [.awaitingEvidence, .silentCandidate, .duplicate])
        #expect(combined.map(\.received) == [F.at(19)])
        #expect(combined.map(\.judged) == [F.at(20)])
        #expect(study.summary(source: "S5", model: .combined).comparable == 1)
        #expect(study.results[1].received == F.at(17))
        #expect(study.results[1].judged == F.at(18))
        #expect(study.results[1].model == .pulseOnly)
        #expect(journal.history.allSatisfy { $0.publishedTier == nil })
    }

    @Test func releaseIsScopedAndRevocable() throws {
        let row = try #require(StressReplay(samples: F.history + [F.sample(1, 90)],
            interval: .init(start: F.start, end: F.at(10)), asOf: F.at(10), calendar: F.calendar).records.last)
        let scope = try #require(row.releaseScope)
        let displayOnly = StressReleaseGate(display: [scope: "fixture"])
        #expect(displayOnly.allowsDisplay(scope))
        #expect(!displayOnly.allowsReminder(scope))
        #expect(!displayOnly.allowsDisplay(.init(source: "another", model: scope.model,
                                                context: .still, version: scope.version)))
        #expect(row.tier(using: displayOnly) == .veryHigh)
        let data = try JSONEncoder().encode(row)
        var old = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        old["modelVersion"] = nil
        let legacy = try JSONDecoder().decode(StressAssessment.self, from: JSONSerialization.data(withJSONObject: old))
        #expect(legacy.tier(using: displayOnly) == nil)
        #expect(row.tier(using: .init()) == nil)
        #expect(row.publishedTier == nil)
    }
}
