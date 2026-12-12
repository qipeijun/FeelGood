import Foundation
import Testing
@testable import FeelingJournal

private typealias F = StressFixture

struct StressIntegrationTests {
    @Test func boundedRefreshRetainsFirstReceipt() throws {
        let readings = (0..<5).map { F.sample(1 + $0 * 15, 72) }
        func input(_ minute: Int) -> StressInput {
            StressInput(readings: readings, received: F.at(minute),
                        workouts: [.init(start: F.at(15), end: F.at(25))],
                        sleep: [.init(start: F.at(46), end: F.at(55))],
                        practices: [.init(start: F.at(60), end: F.at(62))], recovery: 600)
        }
        var journal = StressJournal()
        let period = DateInterval(start: F.start, end: F.at(75))
        journal.ingest(input(10), interval: period, calendar: F.calendar)
        journal.ingest(input(75), interval: period, calendar: F.calendar)
        #expect(journal.history.first?.received == F.at(10))
        #expect(journal.history.map(\.unavailable) == [.baseline, .exercise, .recovery, .asleep, .practice])
        let before = journal.revision
        journal.ingest(input(76), interval: period, calendar: F.calendar)
        #expect(journal.revision == before)
    }

    @Test func holdoutUsesOnlyComparablePairs() throws {
        let hr = F.sample(1, 85)
        let run = F.replay([hr, hr, F.sample(3, 90, .sdnn), F.sample(16, 85), F.sample(17, 90, .sdnn),
                            F.sample(35, 87, delay: 19), F.sample(36, 51, .sdnn)])
        #expect(run.duplicates == 1)
        #expect(run.late == 1)
        #expect(run.missing == 1)
        let pairs = run.comparisons(from: F.at(15), source: "S5")
        #expect(pairs.count == 1)
        let pair = try #require(pairs.first)
        #expect(pair.a == .steady)
        #expect(pair.b == .veryHigh)
        #expect(run.comparisons(from: F.start, source: "S10").isEmpty)
    }

    @Test func offlineRoundTripAndDeletion() throws {
        var phone = StressSync()
        var watch = StressSync()
        let period = DateInterval(start: F.start, end: F.at(30))
        phone.journal.replace(F.history + [F.sample(4, 89)], interval: period, now: F.at(30), calendar: F.calendar)
        let old = phone.journal.snapshot(at: F.at(30))
        #expect(old.state(at: F.at(30), freshness: 1800, calendar: F.calendar) == .validating)
        #expect(old.state(at: F.at(1445), freshness: 90000, calendar: F.calendar) == .historical)
        let encoded = try JSONEncoder().encode(old)
        let body = String(decoding: encoded, as: UTF8.self)
        #expect(!body.contains("S5") && !body.contains("veryHigh"))
        watch.receive(try JSONDecoder().decode(WatchStressSnapshot.self, from: encoded))
        let action = Relaxation(id: UUID(), kind: .breathing, start: F.at(30), end: F.at(31),
                                completed: true, feedback: .lighter)
        let event = StressCommand(.relaxation(action))
        watch.enqueue(event)
        watch.enqueue(event)
        let stored = try JSONEncoder().encode(watch)
        watch = try JSONDecoder().decode(StressSync.self, from: stored)
        #expect(watch.pending.count == 1)
        for command in watch.pending {
            phone.apply(command, now: F.at(32))
            phone.apply(command, now: F.at(33))
            watch.acknowledge(command.id)
        }
        #expect(watch.pending.isEmpty)
        #expect(phone.journal.relaxations.count == 1)
        phone.journal.replace([], interval: period, now: F.at(35), calendar: F.calendar)
        watch.receive(phone.journal.snapshot(at: F.at(35)))
        watch.receive(old)
        #expect(watch.snapshot?.state(at: F.at(36), freshness: 900, calendar: F.calendar) == .empty)
    }

    @Test func replyBeforeDeliveryAndRemovalOfEvidence() throws {
        var phone = StressSync()
        let plan = StressCalibration(start: F.start, calendar: F.calendar, workHours: 10..<11, pairingWindow: 900)
        let invite = try #require(plan.invitations.first)
        let t = invite.date
        let begin = try #require(F.calendar.dateInterval(of: .hour, for: t)?.start)
        let interval = DateInterval(start: begin, duration: 3600)
        let min = Int(t.timeIntervalSince(F.start) / 60)
        let history = (1...10).map { F.sample(min - $0 * 1440, Double(60 + $0)) }
        let original = F.sample(min, 90)
        phone.journal.replace(history + [original], interval: interval, now: interval.end, calendar: F.calendar)
        phone.journal.calibration = plan
        let command = StressCommand(.reply(invite.id, delivered: t, at: t, value: .pressureLow))
        phone.apply(command, now: interval.end)
        phone.apply(command, now: interval.end)
        phone.apply(.init(.delivered(invite.id, t)), now: interval.end)
        let report = try #require(phone.journal.calibration?.report(at: plan.end))
        #expect(report.pending == 0)
        #expect(report.answered == 1)
        #expect(report.coverage[.pulseOnly] == 1)
        #expect(report.distribution[.pulseOnly]?[.pressureLow] == 1)
        let added = StressSample(id: UUID(), source: "S5", metric: .pulse, value: 89,
                                 measured: original.measured.addingTimeInterval(59),
                                 received: original.measured.addingTimeInterval(59), context: .still)
        phone.journal.replace(history + [original, added], interval: interval, now: interval.end, calendar: F.calendar)
        #expect(phone.journal.calibration?.report.paired == 1)
        phone.journal.replace([], interval: interval, now: plan.end, calendar: F.calendar)
        #expect(phone.journal.calibration?.report.reasons[.changed] == 1)
        #expect(phone.journal.calibration?.report.paired == 0)
    }

    @Test func disabledQuietCooldownAndLate() throws {
        let rows = F.replay([F.sample(1, 90), F.sample(16, 60), F.sample(31, 90), F.sample(46, 90, delay: 15)],
                            end: 70).records
        func policy(_ authorized: Bool, _ quiet: Bool) -> StressAlertPolicy {
            .init(enabled: true, authorized: authorized, quiet: quiet, freshness: 1800, cooldown: 3600, consecutive: 2)
        }
        var muted = StressAlertTracker()
        var live = StressAlertTracker()
        #expect(muted.observe(rows[0], at: F.at(5), policy: policy(false, false)) == .disabled)
        #expect(muted.observe(rows[2], at: F.at(32), policy: policy(true, true), confirmed: true) == .muted)
        #expect(live.observe(rows[0], at: F.at(5), policy: policy(true, false), confirmed: true) == .silentCandidate)
        #expect(live.observe(rows[1], at: F.at(19), policy: policy(true, false)) == .unsuitable)
        #expect(live.observe(rows[2], at: F.at(33), policy: policy(true, false), confirmed: true) == .muted)
        #expect(live.observe(rows[3], at: F.at(61), policy: policy(true, false), confirmed: true) == .stale)
    }
}
