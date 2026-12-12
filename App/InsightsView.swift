#if os(iOS)
import SwiftUI
import FeelingJournal

enum InsightPeriod: String, CaseIterable, Identifiable {
    case day = "日报"
    case week = "周报"
    case month = "月报"

    var id: Self { self }
}

/// 「洞察」一级页：紧凑周期切换 + 编辑式周报 / 月报五维对比 / 复用统一单日时间线。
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
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var navTick = 0

    private var weekReview: WeeklyPressureReview {
        WeeklyPressureReview(containing: reportDate, calendar: calendar, entries: entries) {
            data.sleep(on: $0, calendar: calendar).mainDuration
        }
    }

    private var weeklyRhythm: [WeeklyRhythmDay] {
        WeeklyRhythmDay.buildWeek(
            days: weekReview.days,
            sleepOn: { data.sleep(on: $0, calendar: calendar) },
            dayIndex: data.dayIndex,
            entries: entries,
            calendar: calendar
        )
    }

    private var currentMonthDays: [Date] {
        monthDates(containing: reportDate)
    }

    private var previousMonthDays: [Date] {
        guard let first = currentMonthDays.first,
              let prev = calendar.date(byAdding: .day, value: -1, to: first) else { return [] }
        return monthDates(containing: prev)
    }

    private var canStepForward: Bool {
        let today = calendar.startOfDay(for: Date())
        switch period {
        case .day:
            return calendar.startOfDay(for: reportDate) < today
        case .week:
            guard let last = weekReview.days.last else { return false }
            return calendar.startOfDay(for: last) < today
        case .month:
            guard let last = currentMonthDays.last else { return false }
            return calendar.startOfDay(for: last) < today
        }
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

                periodNavigator

                switch period {
                case .day:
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

                case .week:
                    PressureWeekSection(
                        review: weekReview,
                        rhythmDays: weeklyRhythm,
                        revision: revision,
                        select: openDay
                    )
                    PeriodOverviewGrid(
                        current: PeriodReview(
                            days: weekReview.days,
                            health: data.allHealth,
                            naps: data.naps,
                            entries: entries,
                            calendar: calendar,
                            sleepIndex: data.sleepIndex
                        ),
                        previous: nil,
                        select: openDay
                    )

                case .month:
                    monthHeroCard
                    PeriodOverviewGrid(
                        current: PeriodReview(
                            days: currentMonthDays,
                            health: data.allHealth,
                            naps: data.naps,
                            entries: entries,
                            calendar: calendar,
                            sleepIndex: data.sleepIndex
                        ),
                        previous: previousMonthDays.isEmpty ? nil : PeriodReview(
                            days: previousMonthDays,
                            health: data.allHealth,
                            naps: data.naps,
                            entries: entries,
                            calendar: calendar,
                            sleepIndex: data.sleepIndex
                        ),
                        select: openDay
                    )
                }

                specialTopicsSection

                ReportRevisionView(metadata: revision)
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 36)
        }
        .background(FGAtmosphereBackdrop(tint: FGTheme.brand))
        .navigationTitle("洞察")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: openQuickLog) {
                    Image(systemName: "plus")
                        .font(.system(size: 17, weight: .semibold))
                }
                .accessibilityLabel("记录此刻感受")
            }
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
                    .frame(width: 32, height: 32)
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
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(FGTheme.surface))
            }
            .disabled(!canStepForward)
            .opacity(canStepForward ? 1 : 0.35)
            .accessibilityLabel("下一周期")
        }
    }

    private var monthHeroCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(reportDate.formatted(.dateTime.year().month())) · 月度对比")
                .font(.caption.weight(.semibold))
                .foregroundStyle(FGTheme.brand)
            Text("逐维比较本期与上期变化")
                .font(.system(size: 21, weight: .semibold))
                .tracking(-0.3)
            Text("各维度仅按实际有效天数统计均值与覆盖率，缺失记录不参与计算。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            FGTheme.surface,
                            FGTheme.surface,
                            FGTheme.brand.opacity(colorScheme == .dark ? 0.12 : 0.055)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .shadow(
                    color: colorScheme == .dark ? .clear : Color.black.opacity(0.038),
                    radius: 14, x: 0, y: 6
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [FGTheme.cardTopHighlight, FGTheme.cardStroke],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.75
                )
        )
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
                                Text("两周校准")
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
            guard let first = weekReview.days.first, let last = weekReview.days.last else { return "本周" }
            return "\(first.formatted(.dateTime.month().day())) – \(last.formatted(.dateTime.month().day()))"
        case .month:
            return reportDate.formatted(.dateTime.year().month())
        }
    }

    private func stepPeriod(by delta: Int) {
        let component: Calendar.Component = switch period {
        case .day: .day
        case .week: .weekOfYear
        case .month: .month
        }
        guard let next = calendar.date(byAdding: component, value: delta, to: reportDate) else { return }
        navTick += 1
        withAnimation(reduceMotion ? nil : FGMotion.standard) {
            reportDate = min(next, Date())
        }
    }

    private func monthDates(containing date: Date) -> [Date] {
        guard let interval = calendar.dateInterval(of: .month, for: date) else { return [] }
        let count = calendar.dateComponents([.day], from: interval.start, to: interval.end).day ?? 0
        return (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: interval.start) }
    }
}
#endif
