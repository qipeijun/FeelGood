#if os(iOS)
import SwiftUI
import FeelingJournal

enum InsightPeriod: String, CaseIterable, Identifiable, Sendable {
    case day = "日报"   // 单日时间线
    case week = "周报"  // 自然周回顾
    case month = "月报" // 自然月回顾
    case year = "年度"  // 自然年总结

    var id: Self { self }
}

/// 日报沿用单日时间线，周月年消费同一份后台快照。
struct InsightsView: View {
    @Binding var period: InsightPeriod
    @Binding var reportDate: Date
    let data: ReviewData
    let entries: [FeelingEntry]
    let stressJournal: StressJournal
    let revision: ReportRevision?
    let reloadHealth: () async -> Void
    let openDay: (Date) -> Void
    let openStressReport: () -> Void
    let openCalibration: () -> Void
    let openEvidence: (StressAssessment) -> Void
    let confirmNap: (Nap) -> Void
    let addFeeling: (Date) -> Void
    let editFeeling: (FeelingEntry) -> Void
    let deleteFeeling: (FeelingEntry) -> Void
    let addNap: (Date) -> Void
    let deleteNap: (Nap) -> Void
    let addMeasurement: (Date) -> Void
    let deleteMeasurement: (HealthReading) -> Void
    let openQuickLog: () -> Void

    @Environment(\.calendar) private var calendar
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sharing = false
    @State private var navTick = 0
    // 切换日报时子视图会销毁，周报与月报各保留一个自然周期的订正基线。
    @State private var reportBaselines: [ComparisonPeriod: ReportEvidenceSection.Baseline] = [:]

    private var periodInterval: DateInterval? {
        var cal = calendar
        cal.firstWeekday = 2
        return cal.dateInterval(of: period.component, for: reportDate)
    }

    private var canStepForward: Bool {
        guard let interval = periodInterval else { return false }
        return interval.end <= Date()
    }

    private var canSharePoster: Bool {
        data.analysis.map { calendar.isDate($0.reportDate, inSameDayAs: reportDate) } ?? false
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                FGSegmentedControl(
                    items: InsightPeriod.allCases,
                    selection: $period,
                    title: \.rawValue
                )

                if period == .day {
                    DayTimelineView(
                        selectedDate: $reportDate,
                        data: data,
                        entries: entries,
                        embedded: true,
                        stressJournal: stressJournal,
                        openEvidence: openEvidence,
                        confirmNap: confirmNap,
                        addFeeling: addFeeling,
                        editFeeling: editFeeling,
                        deleteFeeling: deleteFeeling,
                        addNap: addNap,
                        deleteNap: deleteNap,
                        addMeasurement: addMeasurement,
                        deleteMeasurement: deleteMeasurement
                    )
                } else {
                    periodNavigator

                    if let snapshot = data.analysis,
                       calendar.isDate(snapshot.reportDate, inSameDayAs: reportDate) {
                        switch period {
                        case .week:
                            PressureWeekSection(snapshot: snapshot, select: openDay)
                        case .month:
                            MonthlyReportSection(snapshot: snapshot, select: openDay, openShare: { sharing = true })
                        case .year:
                            AnnualReportSection(report: snapshot.annual, select: openDay, openShare: { sharing = true })
                                .id(periodInterval?.start)
                        case .day:
                            EmptyView()
                        }
                    } else {
                        FGSkeletonBlock(cornerRadius: 24).frame(height: 220)
                    }

                    if period == .week || period == .month {
                        ReportEvidenceSection(
                            snapshot: data.analysis,
                            date: reportDate,
                            period: period == .week ? .week : .month,
                            baselines: $reportBaselines,
                            select: openDay
                        )
                        .id(period)
                    }
                }

                specialTopicsSection

                ReportRevisionView(metadata: revision)
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .fgSoftScrollEdges()
        .background(FGSatinBackdrop())
        .navigationTitle("洞察")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { sharing = true } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .disabled(!canSharePoster)
                .accessibilityLabel("生成状态分享卡片")

                Button(action: openQuickLog) {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("记此刻")
            }
        }
        .sheet(isPresented: $sharing) {
            StateSharePosterSheet(
                data: data,
                date: reportDate,
                initialPeriod: period == .day ? .month : period
            )
        }
        .sensoryFeedback(.selection, trigger: navTick)
        .onChange(of: period) { _, _ in navTick += 1 }
        .refreshable { await reloadHealth() }
    }

    private var periodNavigator: some View {
        HStack {
            Button { stepPeriod(by: -1) } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(FGTheme.inkSecondary)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(FGTheme.pillFill))
                    .overlay(Circle().strokeBorder(FGTheme.cardMidHighlight, lineWidth: 0.6))
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(FGPressButtonStyle(scale: 0.92))
            .accessibilityLabel("上一周期")

            Spacer()

            Text(periodTitle)
                .font(.system(size: 14.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(FGTheme.brand)

            Spacer()

            Button { stepPeriod(by: 1) } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(FGTheme.inkSecondary)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(FGTheme.pillFill))
                    .overlay(Circle().strokeBorder(FGTheme.cardMidHighlight, lineWidth: 0.6))
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(FGPressButtonStyle(scale: 0.92))
            .disabled(!canStepForward)
            .opacity(canStepForward ? 1 : 0.32)
            .accessibilityLabel("下一周期")
        }
    }

    private var specialTopicsSection: some View {
        let cal = CalibrationPresentation.build(calibration: stressJournal.calibration, now: Date(), calendar: calendar)
        let calTitle: String = {
            if case .active(let day, let total) = cal.phase {
                return "习惯校准计划 · 第 \(day)/\(total) 天"
            }
            return "习惯校准计划（14天）"
        }()

        return FGCard(padding: 18, cornerRadius: 24) {
            VStack(spacing: 0) {
                Button(action: openStressReport) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("压力专题回顾")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(FGTheme.brand)
                            Text("日间记录分布、常见时段与放松反馈")
                                .font(.system(size: 11.5))
                                .foregroundStyle(FGTheme.inkTertiary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(FGTheme.inkTertiary)
                    }
                    .padding(.bottom, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Rectangle().fill(FGTheme.hairline).frame(height: 0.5)

                Button(action: openCalibration) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(calTitle)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(FGTheme.brand)
                            Text(cal.shortStatusSubtitle)
                                .font(.system(size: 11.5))
                                .foregroundStyle(FGTheme.inkTertiary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(FGTheme.inkTertiary)
                    }
                    .padding(.top, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var periodTitle: String {
        switch period {
        case .day:
            return reportDate.formatted(.dateTime.year().month().day().weekday())
        case .week:
            guard let first = periodInterval?.start,
                  let last = calendar.date(byAdding: .day, value: 6, to: first) else { return "本周" }
            return "\(first.formatted(.dateTime.month().day())) – \(last.formatted(.dateTime.month().day()))"
        case .month:
            return reportDate.formatted(.dateTime.year().month())
        case .year:
            return reportDate.formatted(.dateTime.year())
        }
    }

    private func stepPeriod(by delta: Int) {
        guard let next = calendar.date(byAdding: period.component, value: delta, to: reportDate) else { return }
        navTick += 1
        withAnimation(reduceMotion ? nil : FGMotion.standard) {
            reportDate = min(next, Date())
        }
    }
}

private extension InsightPeriod {
    var component: Calendar.Component {
        switch self {
        case .day: .day
        case .week: .weekOfYear
        case .month: .month
        case .year: .year
        }
    }
}
#endif
