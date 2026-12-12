import Foundation
import Testing
@testable import FeelingJournal

private typealias F = StressFixture

struct PulseTimelineTests {
    @Test func descriptionsUseObservedContextWithoutCandidateTiers() throws {
        let rows = F.replay([F.sample(1, 90), F.sample(16, 80, context: .recovery, delay: 20),
                             F.sample(31, 79, context: .unknown), F.sample(46, 76, device: "New")]).records
        try #require(rows.count == 4)
        #expect(rows[0].pulseExplanation == "静坐记录 · 压力判断还在验证中，暂不显示档位")
        #expect(rows[1].pulseExplanation == "刚活动完，不计入压力 · 稍后读取到这条记录")
        #expect(rows[2].pulseExplanation == "暂时无法判断当时的压力")
        #expect(rows[3].pulseExplanation == "平时的记录还不够，暂时无法比较")
    }

    @Test func delayedSyncStaysOnOriginalDayAndDeletionRemovesSummary() {
        let late = event(F.sample(839, 76, delay: 45))
        let first = event(F.sample(820, 73))
        let next = event(F.sample(841, 66))
        let rows = PulseTimelineRow.build([next, first, late], calendar: F.calendar)
        #expect(rows.map(\.events) == [[first, late], [next]])
        let remaining = PulseTimelineRow.build([late], calendar: F.calendar)
        #expect(remaining.map(\.events) == [[late]])
        #expect(remaining.first?.summary == nil)
        #expect(PulseTimelineRow.build([], calendar: F.calendar).isEmpty)
    }

    @Test func otherTracksAndNonPulseMeasurementsBreakRuns() {
        let entry = FeelingEntry(feeling: .pressureMid, occurredAt: F.at(8), recordedAt: F.at(60), note: "还行")
        let note = TimelineEvent(id: "note", occurredAt: entry.occurredAt, track: .feeling, payload: .feeling(entry))
        let workout = WorkoutReading(id: UUID(), start: F.at(25), end: F.at(30), duration: 300, title: "走路", source: "Watch")
        let walk = TimelineEvent(id: "walk", occurredAt: workout.start, track: .measurement, payload: .workout(workout))
        let events = [event(F.sample(1, 70)), note, event(F.sample(16, 72)), walk,
                      event(F.sample(31, 75)), event(F.sample(46, 42, .sdnn))]
        let rows = PulseTimelineRow.build(events, calendar: F.calendar)
        #expect(rows.map(\.events) == events.map { [$0] })
        #expect(rows.allSatisfy { $0.summary == nil })
    }

    private func event(_ sample: StressSample, gap: StressGap? = nil) -> TimelineEvent {
        let assessment = StressAssessment(id: sample.measured, samples: [sample], pulseReference: nil,
                                          sdnnReference: nil, unavailable: gap)
        return TimelineEvent(id: "stress-\(assessment.id)", occurredAt: assessment.measured,
                             track: .measurement, payload: .stressAssessment(assessment, correction: nil))
    }

    @Test func summaryKeepsEveryRecordInMeasurementOrder() throws {
        let events = (0..<56).map { event(F.sample($0 * 15, 72, device: "Watch \($0)")) }
        let rows = PulseTimelineRow.build(events.reversed() + [events[0]], calendar: F.calendar)
        #expect(rows.count == 1)
        let row = try #require(rows.first)
        #expect(row.summary == "后台心率 · 56 次")
        #expect(row.events == events)
    }
}
