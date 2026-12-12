import Foundation
import Testing
@testable import FeelingJournal

private typealias F = StressFixture
struct StressActionTests {
    @Test func measurementRejectsStaleOrUnrelatedSamples() {
        let row = F.replay([F.sample(10, 85)]).records[0]
        var m = StressMeasurement(source: "S5", start: F.at(11), supported: true)
        m.finish(request: m.id, assessment: row, now: F.at(14))
        #expect(m.state == .failed)
        var fresh = StressMeasurement(source: "S5", start: F.at(1), supported: true)
        fresh.finish(request: UUID(), assessment: row, now: F.at(11))
        #expect(fresh.state == .waiting)
        fresh.finish(request: fresh.id, assessment: row, now: F.at(11))
        #expect(fresh.state == .success(row.id))
        var cancelled = StressMeasurement(source: "S5", start: F.at(1), supported: true)
        cancelled.cancel()
        cancelled.finish(request: cancelled.id, assessment: row, now: F.at(14))
        #expect(cancelled.state == .cancelled)
        #expect(StressMeasurement(source: "S5", start: F.start, supported: false).state == .unsupported)
    }

    @Test func repeatedSamplesAndLongEpisodeRemainSilent() {
        let r = F.replay([1, 16, 31, 46].map { F.sample($0, 69.5) }).records
        var tracker = StressAlertTracker()
        let policy = StressAlertPolicy(enabled: true, authorized: true, quiet: false,
                                       freshness: 900, cooldown: 60, consecutive: 2)
        #expect(tracker.observe(r[0], at: F.at(14), policy: policy) == .awaitingEvidence)
        #expect(tracker.observe(r[0], at: F.at(14), policy: policy) == .duplicate)
        #expect(tracker.observe(r[1], at: F.at(29), policy: policy) == .silentCandidate)
        #expect(tracker.observe(r[2], at: F.at(44), policy: policy) == .duplicate)
        #expect(tracker.observe(r[3], at: F.at(65), policy: policy) == .stale)
    }

    @Test func interruptionCannotClaimImprovement() {
        let r = Relaxation(id: UUID(), kind: .breathing, start: F.start, end: F.at(1),
                           completed: false, feedback: .lighter)
        #expect(r.feedback == nil)
    }
}
