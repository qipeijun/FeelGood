import Foundation
import Testing
@testable import FeelingJournal

private typealias F = StressFixture

struct StressPresentationTests {
    // MARK: - T01: 无睡眠无基线 -> 积累中，绝不报低压或虚假分数

    @Test func t01AccumulatingWithoutBaselineShowsAccumulatingAndNoScore() {
        var journal = StressJournal()
        let interval = DateInterval(start: F.start, end: F.at(30))
        journal.replace([F.sample(5, 71)], interval: interval, now: F.at(10), calendar: F.calendar)

        let summary = StressSummaryPresentation.build(
            journal: journal,
            now: F.at(10),
            freshness: 3600,
            calendar: F.calendar
        )
        #expect(summary.badge == .accumulating)
        #expect(summary.isHistorical == false)
        #expect(summary.pulseBPM == 71)
        #expect(summary.hrvMS == nil)
        #expect(!summary.badge.title.contains("放松"))
        #expect(!summary.badge.title.contains("模型"))
    }

    // MARK: - T02: 有静止心率无 HRV，未放行时隔离在底部原始区且不补零

    @Test func t02UnpublishedPulseOnlyIsolatesFromTierAxisAndShowsMissingHRV() throws {
        var journal = StressJournal()
        let interval = DateInterval(start: F.start, end: F.at(30))
        journal.replace(F.history + [F.sample(5, 74)], interval: interval, now: F.at(10), calendar: F.calendar)

        let summary = StressSummaryPresentation.build(
            journal: journal,
            now: F.at(10),
            freshness: 3600,
            calendar: F.calendar
        )
        #expect(summary.badge == .validating)
        #expect(summary.pulseBPM == 74)
        #expect(summary.hrvMS == nil)

        let assessment = try #require(journal.history.last)
        let evidence = StressEvidencePresentation.build(
            assessment: assessment,
            correction: nil,
            now: F.at(10),
            freshness: 3600,
            calendar: F.calendar
        )
        #expect(evidence.pulseValueText == "74 次/分")
        #expect(evidence.hrvValueText == "未采集")
        #expect(evidence.pulseReferenceText != nil)
        #expect(evidence.sdnnReferenceText == nil)
        #expect(!evidence.methodDescription.contains("模型"))

        let dayTimeline = StressDayTimelinePresentation.build(
            day: F.start,
            journal: journal,
            entries: [],
            calendar: F.calendar
        )
        #expect(dayTimeline.publishedPoints.isEmpty)
        #expect(dayTimeline.rawOnlyPoints.count == 1)
        #expect(dayTimeline.validAssessmentCount == 1)
    }

    // MARK: - T03: 超出有效时限或跨日 -> 历史结果保留原采样时间不标当前

    @Test func t03ExpiredAndCrossDayMarkedHistoricalPreservingMeasuredTime() {
        var journal = StressJournal()
        let interval = DateInterval(start: F.start, end: F.at(30))
        journal.replace(F.history + [F.sample(15, 76)], interval: interval, now: F.at(20), calendar: F.calendar)

        let expired = StressSummaryPresentation.build(
            journal: journal,
            now: F.at(90), // 距离 15 分钟采样已过 75 分钟，超过 60 分钟时限
            freshness: 3600,
            calendar: F.calendar
        )
        #expect(expired.badge == .historical)
        #expect(expired.isHistorical == true)
        #expect(expired.measuredAt == F.at(15))

        let complication = StressComplicationPresentation.build(
            snapshot: journal.snapshot(at: F.at(90)),
            latestPressure: .pressureLow,
            now: F.at(90),
            freshness: 3600,
            calendar: F.calendar
        )
        #expect(complication.isStale == true)
        #expect(complication.rectangularEyebrow.contains("历史"))
    }

    // MARK: - T04: 60 秒呼吸严格区分中途退出与正常完成

    @Test func t04BreathingSessionDistinguishesAbortFromCompletion() {
        let phaseInhale = BreathingSessionState.progress(elapsedSeconds: 2)
        #expect(phaseInhale.phase == .inhale)
        #expect(phaseInhale.cycle == 1)
        #expect(phaseInhale.remainingTotalSeconds == 58)
        #expect(phaseInhale.isCompleted == false)

        let phaseHold = BreathingSessionState.progress(elapsedSeconds: 4)
        #expect(phaseHold.phase == .hold)

        let phaseExhale = BreathingSessionState.progress(elapsedSeconds: 7)
        #expect(phaseExhale.phase == .exhale)

        let done = BreathingSessionState.progress(elapsedSeconds: 60)
        #expect(done.isCompleted == true)
        #expect(done.remainingTotalSeconds == 0)

        let sessionID = UUID()
        let aborted = BreathingSessionState.makeRelaxation(
            id: sessionID,
            start: F.at(0),
            end: F.at(0).addingTimeInterval(25),
            elapsedSeconds: 25,
            feedback: .lighter
        )
        #expect(aborted.completed == false)
        #expect(aborted.feedback == nil)

        let completed = BreathingSessionState.makeRelaxation(
            id: sessionID,
            start: F.at(0),
            end: F.at(1),
            elapsedSeconds: 60,
            feedback: .lighter
        )
        #expect(completed.completed == true)
        #expect(completed.feedback == .lighter)
    }

    // MARK: - T07: 两周校准 4 态、独立计数与样本不足说明

    @Test func t07CalibrationPresentationSeparatesAnsweredFromPairedAndExitsCleanly() throws {
        let notStarted = CalibrationPresentation.build(calibration: nil, now: F.start, calendar: F.calendar)
        #expect(notStarted.phase == .notStarted)

        var plan = StressCalibration(start: F.start, calendar: F.calendar, workHours: 9..<18, pairingWindow: 900)
        let active = CalibrationPresentation.build(calibration: plan, now: F.at(10), calendar: F.calendar)
        if case .active(let dayIndex, let totalDays) = active.phase {
            #expect(dayIndex == 1)
            #expect(totalDays == 14)
        } else {
            Issue.record("预期校准处于进行中状态")
        }

        let first = try #require(plan.invitations.first)
        plan.deliver(first.id, at: first.date, permitted: true)
        plan.answer(first.id, value: .pressureHigh, at: first.date, records: [], window: 900)

        let during = CalibrationPresentation.build(calibration: plan, now: first.date, calendar: F.calendar)
        #expect(during.answered == 1)
        #expect(during.paired == 0)
        #expect(during.unpaired == 1)
        #expect(during.reasons[.noRecord] == 1)

        plan.exit(at: first.date.addingTimeInterval(60))
        let exited = CalibrationPresentation.build(calibration: plan, now: first.date.addingTimeInterval(120), calendar: F.calendar)
        if case .exited = exited.phase {
            #expect(exited.pending == 0)
        } else {
            Issue.record("预期校准处于已退出状态")
        }
    }

    // MARK: - T08 & T09: 运动排除、压力报告与统一单日时间线

    @Test func t08AndT09ReportAndTimelineIntegrateAssessmentsCorrectionsAndRelaxations() throws {
        var journal = StressJournal()
        let interval = DateInterval(start: F.start, end: F.at(60))
        let exercise = StressSample(
            id: UUID(), source: "S5", metric: .pulse, value: 118,
            measured: F.at(35), received: F.at(35), context: .exercise
        )
        journal.replace(F.history + [F.sample(5, 74), exercise], interval: interval, now: F.at(40), calendar: F.calendar)

        let latestSummary = StressSummaryPresentation.build(
            journal: journal,
            now: F.at(40),
            freshness: 3600,
            calendar: F.calendar
        )
        #expect(latestSummary.badge == .unsuitable(.exercise))

        let firstID = try #require(journal.history.first?.id)
        journal.correct(firstID, context: "上午刚开完评审会")
        let relax = Relaxation(id: UUID(), kind: .breathing, start: F.at(45), end: F.at(46), completed: true, feedback: .lighter)
        journal.record(relax)

        let report = journal.report(interval: DateInterval(start: F.start, end: F.at(60)), calendar: F.calendar)
        let reportUI = StressReportPresentation.build(report: report, calendar: F.calendar)
        #expect(reportUI.totalValidAssessments == 1)
        #expect(reportUI.validDays == 1)
        #expect(reportUI.completedRelaxations == 1)
        #expect(reportUI.canCompareWorkRest == false)
        #expect(reportUI.revisionNotice != nil)

        let events = TimelineEvent.buildDay(
            F.start,
            sleep: SleepReview(samples: [], naps: []).day(F.start, calendar: F.calendar),
            health: HealthReview(),
            entries: [],
            calendar: F.calendar,
            stressAssessments: journal.history,
            stressCorrections: journal.corrections,
            relaxations: Array(journal.relaxations.values)
        )
        #expect(events.contains {
            if case .stressAssessment(let row, let note) = $0.payload {
                return row.id == firstID && note == "上午刚开完评审会"
            }
            return false
        })
        #expect(events.contains {
            if case .relaxation(let item) = $0.payload {
                return item.id == relax.id
            }
            return false
        })
    }

    // MARK: - T05 & T06: 双轨互不覆盖、删除自评回退上一条与主动测压状态映射

    @Test func t05SubjectiveAndObjectiveStaySeparateAndDeletionFallsBack() {
        let earlier = FeelingEntry(
            feeling: .pressureMid,
            occurredAt: F.at(10),
            recordedAt: F.at(10),
            note: "上午一般",
            source: .iPhoneSelfReport
        )
        let latest = FeelingEntry(
            feeling: .pressureLow,
            occurredAt: F.at(50),
            recordedAt: F.at(50),
            note: "下午觉得还好",
            source: .watchSelfReport
        )
        var journal = StressJournal()
        journal.replace(F.history + [F.sample(45, 86)], interval: DateInterval(start: F.start, end: F.at(60)), now: F.at(55), calendar: F.calendar)

        let beforeDelete = StressDayTimelinePresentation.build(
            day: F.start,
            journal: journal,
            entries: [earlier, latest],
            calendar: F.calendar
        )
        #expect(beforeDelete.subjectivePressures.last?.feeling == .pressureLow)
        #expect(beforeDelete.validAssessmentCount == 1)

        // 删除最新一条自评后，自动回退显示上午的「一般」，不影响生理记录
        let afterDelete = StressDayTimelinePresentation.build(
            day: F.start,
            journal: journal,
            entries: [earlier],
            calendar: F.calendar
        )
        #expect(afterDelete.subjectivePressures.last?.feeling == .pressureMid)
        #expect(afterDelete.validAssessmentCount == 1)
    }

    @Test func t06MeasurementUnsupportedAndCancellationStates() {
        let unsupported = StressMeasurement(source: "S5", start: F.at(10), supported: false)
        #expect(unsupported.state == .unsupported)

        var waiting = StressMeasurement(source: "S5", start: F.at(10), supported: true)
        #expect(waiting.state == .waiting)
        waiting.cancel()
        #expect(waiting.state == .cancelled)
    }
}
