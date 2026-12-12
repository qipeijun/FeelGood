#if os(iOS)
import SwiftUI
import FeelingJournal

enum InsightPeriod: String, CaseIterable, Identifiable, Sendable {
    case day = "日报" // 单日时间线
    case week = "周报" // 自然周回顾
    case month = "月报" // 自然月回顾
    case year = "年度" // 自然年总结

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
    @State private var sharing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Picker("报告周期", selection: $period) {
                    ForEach(InsightPeriod.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)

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
                            MonthlyReportSection(snapshot: snapshot, select: openDay)
                        case .year:
                            AnnualReportSection(report: snapshot.annual, select: openDay)
                                .id(periodInterval?.start)
                        case .day:
                            EmptyView()
                        }
                    } else {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 160)
                    }
                    if period == .week || period == .month {
                        ReportEvidenceSection(snapshot: data.analysis, date: reportDate,
                                              period: period == .week ? .week : .month,
                                              baselines: $reportBaselines, select: openDay)
                            .id(period)
                    }
                }

                specialTopicsSection

                ReportRevisionView(metadata: revision)
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 36)
        }
        .background(FGSatinBackdrop())
        .navigationTitle("洞察")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            if period != .day {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { sharing = true } label: {
                        Label("生成海报", systemImage: "square.and.arrow.up")
                    }
                    .disabled(data.analysis.map { !calendar.isDate($0.reportDate, inSameDayAs: reportDate) } ?? true)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: openQuickLog) {
                    Image(systemName: "plus")
                        .font(.system(size: 17, weight: .semibold))
                }
                .accessibilityLabel("记录此刻感受")
            }
        }
        .sheet(isPresented: $sharing) {
            StateSharePosterSheet(data: data, date: reportDate, initialPeriod: period)
        }
        .sensoryFeedback(.selection, trigger: navTick)
        .onChange(of: period) { _, _ in navTick += 1 }
        .refreshable { await reloadHealth() }
    }

    private var periodNavigator: some View {
        HStack {
            Button { stepPeriod(by: -1) } label: {
                Image(systemName: "chevron.left")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(FGTheme.surface))
            }
            .accessibilityLabel("上一周期")

            Spacer()

            Text(periodTitle)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)

            Spacer()

            Button { stepPeriod(by: 1) } label: {
                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(FGTheme.surface))
            }
            .disabled(!canStepForward)
            .opacity(canStepForward ? 1 : 0.35)
            .accessibilityLabel("下一周期")
        }
    }

    private var specialTopicsSection: some View {
        let cal = CalibrationPresentation.build(calibration: stressJournal.calibration, now: Date(), calendar: calendar)
        let calSubtitle = cal.shortStatusSubtitle

        return VStack(alignment: .leading, spacing: 8) {
            Text("专题报告与实验")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
                .padding(.top, 4)

            FGCard(padding: 0, cornerRadius: 22) {
                VStack(spacing: 0) {
                    Button(action: openStressReport) {
                        HStack(spacing: 12) {
                            Image(systemName: "waveform.path.ecg")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(FGTheme.cardiacRose)
                                .frame(width: 34, height: 34)
                                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(FGTheme.cardiacRose.opacity(0.12)))

                            VStack(alignment: .leading, spacing: 2) {
                                Text("压力报告")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text("日间记录分布、常见时段、放松反馈与身心对照")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                    }

                    Divider().opacity(0.45).padding(.leading, 62)

                    Button(action: openCalibration) {
                        HStack(spacing: 12) {
                            Image(systemName: "slider.horizontal.3")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(FGTheme.brand)
                                .frame(width: 34, height: 34)
                                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(FGTheme.brandSoft))

                            VStack(alignment: .leading, spacing: 2) {
                                Text("习惯校准计划（14天）")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text(calSubtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                    }
                }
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
