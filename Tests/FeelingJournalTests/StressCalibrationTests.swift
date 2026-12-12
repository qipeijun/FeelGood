import Foundation
import Testing
@testable import FeelingJournal

private typealias F = StressFixture
struct StressCalibrationTests {
    @Test func answerCannotUseLaterBaseline() throws {
        var period = StressCalibration(start: F.start, calendar: F.calendar, workHours: 10..<11)
        let invite = try #require(period.invitations.first)
        let t = invite.date
        let minute = Int(t.timeIntervalSince(F.start) / 60)
        let history = (1...7).map { day in
            F.sample(minute - day * 1440, Double(60 + day), delay: day == 7 ? day * 1440 + 1 : 0)
        }
        let run = StressReplay(samples: history + [F.sample(minute, 88)],
                               interval: .init(start: F.at(minute), end: F.at(minute + 2)),
                               asOf: F.at(minute + 2), calendar: F.calendar)
        let row = try #require(run.records.first)
        #expect(row.model == .pulseOnly)
        #expect(row.received > t)
        period.deliver(invite.id, at: t, permitted: true)
        period.answer(invite.id, value: .pressureHigh, at: t, records: run.records, window: 900)
        #expect(period.report.unpaired == 1)
        #expect(period.report.reasons[.noRecord] == 1)
    }

    func plan() -> StressCalibration {
        StressCalibration(start: F.start, calendar: F.calendar, workHours: 9..<18)
    }

    @Test func resetAndRefuseExpiredInvites() throws {
        var period = plan()
        let invitations = period.invitations
        let counts = Dictionary(grouping: invitations, by: { F.calendar.startOfDay(for: $0.date) })
        #expect(counts.count == 10)
        #expect(counts.values.allSatisfy { (1...2).contains($0.count) })
        let invitation = try #require(invitations.first)
        let time = invitation.date
        period.deliver(invitation.id, at: time, permitted: false)
        period.deliver(invitation.id, at: time, permitted: true)
        let second = invitations[1]
        period.deliver(second.id, at: second.date, permitted: true)
        period.exit(at: second.date)
        let expired = period.answer(second.id, value: .pressureLow, at: second.date, records: [], window: 900)
        #expect(!expired)
        #expect(period.report.undelivered == 1)
        #expect(period.report.delivered == 1)
        #expect(period.report.answered == 0)
        #expect(plan().report.delivered == 0)
        #expect(!period.isActive(at: period.end))
    }

    @Test func pairedOnlyWithAlreadyAvailableRecords() throws {
        var period = plan()
        let i = try #require(period.invitations.first)
        let t = i.date
        period.deliver(i.id, at: t, permitted: true)
        let minutes = Int(t.timeIntervalSince(F.start) / 60)
        let rec = F.replay([F.sample(minutes + 2, 74)], end: minutes + 5)
        let accepted = period.answer(i.id, value: .pressureMid, at: t, records: rec.records, window: 1800)
        let duplicate = period.answer(i.id, value: .pressureLow, at: t, records: rec.records, window: 1800)
        #expect(accepted)
        #expect(!duplicate)
        #expect(period.report.answered == 1)
        #expect(period.report.paired == 0)
        #expect(period.report.unpaired == 1)
    }
}
