import Foundation
import Testing
@testable import FeelingJournal

private typealias F = StressFixture

struct StressHandoffTests {
    @Test func delayedReplyUsesOnlySignalsAvailableAtAnswer() throws {
        var phone = StressSync()
        let period = StressCalibration(start: F.start, calendar: F.calendar, workHours: 10..<11)
        let invite = try #require(period.invitations.first)
        let t = invite.date
        let minute = Int(t.timeIntervalSince(F.start) / 60)
        let history = (1...10).flatMap { day in
            [F.sample(minute - day * 1440, Double(60 + day)),
             F.sample(minute - day * 1440, Double(30 + day), .sdnn)]
        }
        let later = StressSample(id: UUID(), source: "S5", metric: .sdnn, value: 21,
                                 measured: t.addingTimeInterval(0.1), received: t.addingTimeInterval(0.2),
                                 context: .still)
        phone.journal.replace(history + [F.sample(minute, 78), later],
                              interval: .init(start: F.at(minute), duration: 60),
                              now: F.at(minute + 1), calendar: F.calendar)
        #expect(phone.journal.history.first?.model == .combined)
        phone.journal.calibration = period
        phone.apply(.init(.reply(invite.id, delivered: t, at: t, value: .pressureLow)), now: F.at(minute + 1))
        #expect(phone.journal.calibration?.report.coverage[.pulseOnly] == 1)
    }

    @Test func failedWatchWriteRemainsRetryableUntilPersisted() throws {
        var queue = StressWriteQueue()
        var durable = StressSync()
        let id = UUID()
        let command = StressCommand(.reply(id, delivered: F.start, at: F.at(1), value: .pressureLow))
        queue.append(command)
        do {
            try queue.flush { _ in throw CocoaError(.fileWriteNoPermission) }
            Issue.record("保存失败没有上报")
        } catch {}
        #expect(queue.commands.first?.id == command.id)
        queue.flush { batch in
            for item in batch { durable.enqueue(item) }
        }
        #expect(queue.commands.isEmpty)
        #expect(durable.pending.map(\.id) == [command.id])
    }

    @Test func phoneAcknowledgingDeliveryKeepsOpenWatchAnswerValid() throws {
        var phone = StressSync()
        let plan = StressCalibration(start: F.start, calendar: F.calendar, workHours: 10..<11)
        let invite = try #require(plan.invitations.first)
        let time = invite.date
        let minute = Int(time.timeIntervalSince(F.start) / 60)
        let samples = (1...10).map { F.sample(minute - $0 * 1440, Double(60 + $0)) }
        phone.journal.replace(samples + [F.sample(minute, 78)],
                              interval: .init(start: F.at(minute), duration: 60),
                              now: F.at(minute + 1), calendar: F.calendar)
        phone.journal.calibration = plan
        phone.apply(.init(.delivered(invite.id, time)), now: time)
        let open = phone.journal.snapshot(at: time)
        #expect(open.prompts.contains { $0.id == invite.id })
        let reply = StressCommand(.reply(invite.id, delivered: time, at: time, value: .pressureMid))
        phone.apply(reply, now: time)
        phone.apply(reply, now: time)
        #expect(phone.journal.calibration?.report.answered == 1)
        #expect(phone.journal.calibration?.report.paired == 1)
        let closed = phone.journal.snapshot(at: time)
        #expect(!closed.prompts.contains { $0.id == invite.id })
        #expect(closed.supersedes(open))
    }
}
