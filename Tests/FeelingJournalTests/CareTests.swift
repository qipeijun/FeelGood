import Foundation
import Testing
@testable import FeelingJournal

private typealias F = StressFixture
struct CareTests {
    private var settings: CareSettings {
        var s = CareSettings(enabled: Set(CareCategory.allCases))
        s.quietStartMinute = 1320
        s.quietEndMinute = 420
        s.cooldown = 600
        s.dailyLimit = 2
        s.freshness = 900
        s.consecutive = 2
        return s
    }

    @Test func quietAcrossMidnight() {
        #expect(settings.isQuiet(at: F.at(720), calendar: F.calendar))
        #expect(settings.isQuiet(at: F.at(1200), calendar: F.calendar))
        #expect(!settings.isQuiet(at: F.at(1260), calendar: F.calendar))
        #expect(CareSettings().isQuiet(at: F.start, calendar: F.calendar))
    }

    private func policy(_ minute: Int = 1) -> CarePolicy {
        var p = CarePolicy(settings: settings, at: F.at(minute), calendar: F.calendar,
                           authorized: true, context: .still)
        p.verified = Set(CareCategory.allCases)
        return p
    }

    private func event(_ source: CareEvidence, minute: Int = 1) -> CareEvent {
        CareEvent(occurred: F.at(minute), received: F.at(minute), evidence: source)
    }

    @Test func suppressAndMerge() throws {
        let pairs: [(CareEvidence, CareEvidence)] = [
            (.sleep(main: 100, confirmedNap: 10), .sleep(main: nil, confirmedNap: 100)),
            (.fatigue(.tired), .fatigue(.energyMid)),
            (.mood(.lowMood), .mood(.calm)),
            (.activity(steps: 10), .activity(steps: nil)),
            (.routine(shift: 60, comparable: true), .routine(shift: 60, comparable: false))
        ]
        var p = policy()
        p.minimumSleep = 120
        p.minimumSteps = 20
        p.minimumShift = 30
        var ledger = CareLedger()
        #expect(ledger.prepare(pairs.map { event($0.1) }, policy: p) == nil)
        #expect(ledger.prepare([event(.sleep(main: 100, confirmedNap: 30))], policy: p) == nil)
        ledger = CareLedger()
        let events = pairs.map { event($0.0) }
        let candidate = ledger.prepare(events, policy: p)
        let id = try #require(candidate)
        p.settings.enabled.remove(.activity)
        let reservation = ledger.reserve(id, policy: p)
        let batch = try #require(reservation)
        #expect(batch.count == 4)
        #expect(!batch.contains { $0.category == .activity })
        #expect(ledger.reserve(id, policy: p) == nil)
        ledger.submitted(id, at: p.now)
        #expect(ledger.batches[id]?.delivered == nil)
        ledger = try JSONDecoder().decode(CareLedger.self, from: JSONEncoder().encode(ledger))
        #expect(ledger.prepare(events, policy: p) == nil)
        #expect(ledger.isMuted(at: F.at(2), settings: settings, calendar: F.calendar))
        #expect(!ledger.isMuted(at: F.at(11), settings: settings, calendar: F.calendar))
    }

    @Test func revocationAndMissingApprovals() throws {
        var ledger = CareLedger()
        let e = event(.fatigue(.tired))
        var p = policy()
        p.verified = []
        #expect(ledger.prepare([e], policy: p) == nil)
        ledger = CareLedger()
        p = policy()
        let candidate = ledger.prepare([e], policy: p)
        let id = try #require(candidate)
        p.authorized = false
        #expect(ledger.cancelInvalid(policy: p) == [id])
        #expect(ledger.reserve(id, policy: policy()) == nil)
        #expect(ledger.prepare([e], policy: policy()) == nil)
    }

    @Test func independentPressureWindowsAndReleaseEvidence() throws {
        let rows = F.replay([1, 16, 31].map { F.sample($0, 69.5) }).records
        let scope = try #require(rows.first?.releaseScope)
        let gate = StressReleaseGate(display: [scope: "test"], reminders: [scope: "test"])
        let first = try #require(CareEvent.pressure([rows[0]]))
        let second = try #require(CareEvent.pressure(Array(rows.prefix(2))))
        let third = try #require(CareEvent.pressure(rows))
        var ledger = CareLedger()
        var p = policy(16)
        #expect(ledger.prepare([second], policy: p) == nil)
        ledger = CareLedger()
        var initial = policy()
        initial.gate = gate
        p.gate = gate
        #expect(ledger.prepare([first], policy: initial) == nil)
        #expect(ledger.prepare([second], policy: p) != nil)
        var next = policy(31)
        next.gate = gate
        #expect(ledger.prepare([third], policy: next) == nil)
        #expect(ledger.suppressed.last?.reason == .duplicate)
    }

    @Test func exerciseAndFrequency() throws {
        for context in [StressContext.exercise, .practice, .asleep, .unknown] {
            var ledger = CareLedger()
            var p = policy()
            p.context = context
            #expect(ledger.prepare([event(.mood(.lowMood))], policy: p) == nil)
        }
        var ledger = CareLedger()
        for minute in [1, 12] {
            let p = policy(minute)
            let candidate = ledger.prepare([event(.mood(.lowMood), minute: minute)], policy: p)
            let id = try #require(candidate)
            #expect(ledger.reserve(id, policy: p) != nil)
            ledger.submitted(id, at: p.now)
            ledger.respond(id, with: .fine, at: p.now)
            #expect(ledger.batches[id]?.response == .fine)
        }
        #expect(ledger.isMuted(at: F.at(23), settings: settings, calendar: F.calendar))
        #expect(!ledger.isMuted(at: F.at(1441), settings: settings, calendar: F.calendar))
    }

    @Test func retryAndSupplementFeedback() throws {
        var journal = StressJournal()
        let session = CarePractice(kind: .interaction, start: F.start)
        enum TestError: Error { case disk }
        do {
            try journal.save(session.finish(at: F.at(2), completed: true)) { _ in throw TestError.disk }
            Issue.record("未报告保存失败")
        } catch TestError.disk {}
        #expect(journal.relaxations.isEmpty)
        journal.save(session.finish(at: F.at(2), completed: true)) { _ in }
        journal.save(session.finish(at: F.at(2), completed: true, feedback: .tenser)) { _ in }
        #expect(journal.relaxations.count == 1)
        #expect(journal.relaxations[session.id]?.feedback == .tenser)
    }

    @Test func blindCalibrationLateDataAndConfirmedVeryHigh() throws {
        let rows = F.replay([F.sample(1, 85)]).records
        let scope = try #require(rows.first?.releaseScope)
        let high = try #require(CareEvent.pressure(rows, confirmed: true))
        var ledger = CareLedger()
        var p = policy()
        p.gate = StressReleaseGate(display: [scope: "test"], reminders: [scope: "test"])
        let candidate = ledger.prepare([high], policy: p)
        let id = try #require(candidate)
        p.calibrationDue = true
        #expect(ledger.reserve(id, policy: p) == nil)
        #expect(ledger.suppressed.last?.reason == .calibration)
        p.calibrationDue = false
        let e = CareEvent(occurred: F.start, received: F.at(1), evidence: .fatigue(.tired), backfilled: true)
        #expect(ledger.prepare([e], policy: p) == nil)
        #expect(ledger.suppressed.last?.reason == .stale)
    }
}
