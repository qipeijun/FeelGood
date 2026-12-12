import Foundation
import Testing
import FeelingJournal

struct PhoneCalibrationTests {
    let calendar = Calendar(identifier: .gregorian)
    let start = Date(timeIntervalSince1970: 1_799_000_000)

    @Test func skipPreservesActualDeliveryAndResponseTimes() throws {
        var period = try #require(StressCalibration(consented: true, start: start, calendar: calendar,
                                                   weekdays: [1], minutes: 600..<630))
        let item = try #require(period.invitations.first)
        let sent = item.date.addingTimeInterval(item.expires.timeIntervalSince(item.date) / 3)
        let response = sent.addingTimeInterval(item.expires.timeIntervalSince(sent) / 2)
        period.deliver(item.id, at: sent, permitted: true)
        period.answer(item.id, value: nil, at: response, records: [], window: period.pairingWindow)
        #expect(period.invitations.first?.deliveredAt == sent)
        #expect(period.invitations.first?.respondedAt == response)
        #expect(period.report.skipped == 1 && period.report.answered == 0)
    }

    @Test func scheduledIsNotDeliveryAndAnswersSurviveRestart() throws {
        var period = try #require(StressCalibration(consented: true, start: start, calendar: calendar,
                                                   weekdays: Set(1...7), minutes: 555..<650))
        #expect(period.phoneRequests(at: start, enabled: false, isQuiet: { _ in false }).isEmpty)
        let requests = period.phoneRequests(at: start, enabled: true, isQuiet: { _ in true })
        #expect(requests.isEmpty)
        let scheduled = period.phoneRequests(at: start, enabled: true, isQuiet: { _ in false })
        let first = try #require(scheduled.first)
        period.updatePhoneSchedule([first.id], at: start)
        let expired = period.report(at: period.end)
        #expect(expired.unknown == 1)
        #expect(expired.undelivered == expired.planned - 1)
        #expect(expired.ignored == 0 && expired.pending == 0)
        period.deliver(first.id, at: first.date, permitted: true)
        #expect(period.report(at: period.end).ignored == 1)
        let accepted = period.answer(first.id, value: .pressureMid, at: first.date, records: [], window: 900)
        #expect(accepted)
        var restored = try JSONDecoder().decode(StressCalibration.self, from: JSONEncoder().encode(period))
        let duplicate = restored.answer(first.id, value: nil, at: first.date, records: [], window: 900)
        #expect(!duplicate)
        #expect(restored.report.answered == 1 && restored.report.skipped == 0)
        restored.exit(at: first.date)
        #expect(restored.phoneRequests(at: first.date, enabled: true, isQuiet: { _ in false }).isEmpty)
    }

    @Test func expiredQuickReplyDoesNotCountAsAnAnswer() throws {
        var period = try #require(StressCalibration(consented: true, start: start, calendar: calendar,
                                                   weekdays: [1], minutes: 600..<630))
        let invite = try #require(period.invitations.first)
        period.deliver(invite.id, at: invite.date, permitted: true)
        let accepted = period.answer(invite.id, value: .pressureHigh, at: invite.expires,
                                     records: [], window: period.pairingWindow)
        #expect(!accepted)
        #expect(period.report(at: invite.expires).ignored == 1)
        #expect(period.report.answered == 0)
    }

    @Test func selectedDaysAndMinutesRequireConsent() throws {
        let days: Set<Int> = [1, 3, 7]
        let minutes = 555..<650
        func plan(_ consent: Bool) -> StressCalibration? {
            StressCalibration(consented: consent, start: calendar.startOfDay(for: start),
                              calendar: calendar, weekdays: days, minutes: minutes)
        }
        #expect(plan(false) == nil)
        let period = try #require(plan(true))
        let groups = Dictionary(grouping: period.invitations) { calendar.startOfDay(for: $0.date) }
        #expect(groups.count == 6)
        for (day, questions) in groups {
            #expect(days.contains(calendar.component(.weekday, from: day)))
            #expect((1...2).contains(questions.count))
            for question in questions {
                let date = calendar.dateComponents([.hour, .minute], from: question.date)
                #expect(minutes.contains(date.hour! * 60 + date.minute!))
                #expect(question.date < question.expires && question.expires <= period.end)
            }
        }
    }
}
