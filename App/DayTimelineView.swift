#if os(iOS)
import SwiftUI
import Charts
import FeelingJournal

/// 全应用唯一共用的单日状态回顾页：双轨时间刻度轴 + 卡内折叠高频心率 + 睡眠分期展开 + `•••` 上下文菜单。
struct DayTimelineView: View {
    @Binding var selectedDate: Date
    let data: ReviewData
    let entries: [FeelingEntry]
    var embedded: Bool = false
    var originDate: Date? = nil
    var stressJournal: StressJournal = StressJournal()
    var openEvidence: ((StressAssessment) -> Void)? = nil
    let confirmNap: (Nap) -> Void
    let addFeeling: (Date) -> Void
    let editFeeling: (FeelingEntry) -> Void
    let deleteFeeling: (FeelingEntry) -> Void
    let addNap: (Date) -> Void
    let deleteNap: (Nap) -> Void
    let addMeasurement: (Date) -> Void
    let deleteMeasurement: (HealthReading) -> Void

    @Environment(\.calendar) private var calendar
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sleepExpanded = false
    @State private var explanationExpanded = false
    @State private var expandedCardiacIDs: Set<String> = []
    @State private var showDatePicker = false
    @State private var draftDate = Date()
    @State private var selectionTick = 0

    private var canStepNextWeek: Bool {
        guard let last = weekDays.last else { return false }
        return calendar.startOfDay(for: last) < calendar.startOfDay(for: Date())
    }

    private var sleepDay: SleepDay {
        data.sleep(on: selectedDate, calendar: calendar)
    }

    private struct TimelineInput: Equatable, Sendable {
        let day: Date
        let calendar: Calendar
        let revision: Int
        let analysisTime: Date?
        let entries: [FeelingEntry]
        let history: [StressAssessment]
        let corrections: [Date: String]
        let relaxations: [UUID: Relaxation]
    }

    @State private var loadedInput: TimelineInput?
    @State private var explanation: [String] = []
    @State private var hrv: HealthReading?
    @State private var rows: [PulseTimelineRow] = []
    @State private var activeDays: Set<Date> = []

    private func loadRows(_ input: TimelineInput) async {
        let sleep = sleepDay
        let health = data.allHealth
        let index = data.dayIndex
        let narrative = data.analysis?.narrative
        let snapshot = await Task.detached(priority: .userInitiated) {
            let events = TimelineEvent.buildDay(
                input.day, sleep: sleep, health: health, entries: input.entries, calendar: input.calendar,
                dayIndex: index, stressAssessments: input.history, stressCorrections: input.corrections,
                relaxations: Array(input.relaxations.values)
            )
            let days = Set(input.entries.map { input.calendar.startOfDay(for: $0.occurredAt) })
            let facts = narrative?.day(input.day)
            // 健康快照可能晚于当前日记更新，期间不得展示已删除或更正的原话。
            let current = facts?.entries.allSatisfy { input.entries.contains($0) } == true
            return (PulseTimelineRow.build(events, calendar: input.calendar), days,
                    current ? facts?.explanation ?? [] : [], facts?.readings.last { $0.metric == .hrv })
        }.value
        guard !Task.isCancelled, calendar.isDate(selectedDate, inSameDayAs: input.day) else { return }
        rows = snapshot.0
        activeDays = snapshot.1
        explanation = snapshot.2
        hrv = snapshot.3
        loadedInput = input
    }

    private var weekDays: [Date] {
        var weekCalendar = calendar
        weekCalendar.firstWeekday = 2
        let start = weekCalendar.dateInterval(of: .weekOfYear, for: selectedDate)?.start
            ?? calendar.startOfDay(for: selectedDate)
        return (0..<7).compactMap { weekCalendar.date(byAdding: .day, value: $0, to: start) }
    }

    private var todayStepsSummary: Double? {
        data.dayIndex.steps(on: selectedDate, calendar: calendar)
    }

    private var dayRestingHR: Double? {
        data.dayIndex.readings(on: selectedDate, calendar: calendar)
            .last { $0.metric == .restingHeartRate }?.value
    }

    private var dayLatestMood: FeelingEntry? {
        let dayEntries = entries.filter {
            $0.feeling.descriptor.kind == .mood && calendar.isDate($0.occurredAt, inSameDayAs: selectedDate)
        }
        return dayEntries.last(where: { $0.allDay == true }) ?? dayEntries.last
    }

    var body: some View {
        if embedded {
            timelineBody
        } else {
            ScrollView {
                timelineBody
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 36)
            }
            .fgSoftScrollEdges()
            .background(FGSatinBackdrop())
            .toolbar(.visible, for: .navigationBar)
            .navigationTitle("当日时间线")
            .navigationBarTitleDisplayMode(.inline)
            .sensoryFeedback(.selection, trigger: selectionTick)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("记录感受", systemImage: "square.and.pencil") { addFeeling(selectedDate) }
                        Button("补记午睡", systemImage: "moon.zzz") { addNap(selectedDate) }
                        Button("补记体重或体脂", systemImage: "scalemass") { addMeasurement(selectedDate) }
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(FGTheme.brand)
                    }
                    .accessibilityLabel("补记当日记录")
                }
            }
        }
    }

    private var timelineBody: some View {
        let input = TimelineInput(
            day: calendar.startOfDay(for: selectedDate), calendar: calendar, revision: data.revision,
            analysisTime: data.analysis?.index.now,
            entries: entries, history: stressJournal.history, corrections: stressJournal.corrections,
            relaxations: stressJournal.relaxations
        )
        return VStack(alignment: .leading, spacing: 14) {
            weekStripCard

            if loadedInput != input || (rows.isEmpty && data.loading) {
                FGSkeletonBlock(cornerRadius: 20).frame(height: 120)
            } else if rows.isEmpty && todayStepsSummary == nil {
                emptyDayCard
            } else {
                dayOverviewCard

                if !explanation.isEmpty {
                    explanationCard
                }

                LazyVStack(spacing: 0) {
                    ForEach(rows) { row in
                        let isLastRow = row.id == rows.last?.id
                        if let summary = row.summary, let first = row.events.first {
                            timelineRow(first, isLast: isLastRow, dashedNode: true) {
                                foldedPulseCard(row: row, summary: summary)
                            }
                        } else if let event = row.events.first {
                            timelineRow(event, isLast: isLastRow, dashedNode: false) {
                                eventCard(event)
                            }
                        }
                    }
                }
            }
        }
        .task(id: input) { await loadRows(input) }
        .sheet(isPresented: $showDatePicker) { datePickerSheet }
        .onChange(of: selectedDate) { _, _ in
            sleepExpanded = false
            explanationExpanded = false
            expandedCardiacIDs.removeAll()
        }
    }

    // MARK: - 极简单套 7 日日期条

    private var weekStripCard: some View {
        FGCard(padding: 16, cornerRadius: 24) {
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    Button {
                        draftDate = selectedDate
                        showDatePicker = true
                    } label: {
                        HStack(spacing: 5) {
                            Text(selectedDate.formatted(.dateTime.year().month().day()))
                                .font(.system(size: 15, weight: .semibold))
                                .tracking(-0.2)
                                .monospacedDigit()
                                .foregroundStyle(FGTheme.brand)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(FGTheme.inkTertiary)
                        }
                    }
                    .buttonStyle(.plain)

                    let target = originDate ?? Date()
                    if !calendar.isDate(target, inSameDayAs: selectedDate) {
                        Button(originDate == nil ? "回今天" : "原日期") {
                            selectionTick += 1
                            withAnimation(reduceMotion ? nil : FGMotion.snappy) {
                                selectedDate = target
                            }
                        }
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(FGTheme.inkSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(FGRecess(cornerRadius: 999))
                        .buttonStyle(.plain)
                    }

                    Spacer()

                    HStack(spacing: 6) {
                        Button { stepWeek(by: -1) } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(FGTheme.inkSecondary)
                                .frame(width: 26, height: 26)
                                .background(Circle().fill(FGTheme.recessFill))
                                .overlay(Circle().strokeBorder(FGTheme.hairline, lineWidth: 0.5))
                        }
                        .buttonStyle(FGPressButtonStyle(scale: 0.92))
                        .accessibilityLabel("上一周")

                        Button { stepWeek(by: 1) } label: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(FGTheme.inkSecondary)
                                .frame(width: 26, height: 26)
                                .background(Circle().fill(FGTheme.recessFill))
                                .overlay(Circle().strokeBorder(FGTheme.hairline, lineWidth: 0.5))
                        }
                        .buttonStyle(FGPressButtonStyle(scale: 0.92))
                        .disabled(!canStepNextWeek)
                        .opacity(canStepNextWeek ? 1 : 0.30)
                        .accessibilityLabel("下一周")
                    }
                }

                HStack(spacing: 4) {
                    ForEach(weekDays, id: \.self) { day in
                        let isSelected = calendar.isDate(day, inSameDayAs: selectedDate)
                        let isFuture = calendar.startOfDay(for: day) > calendar.startOfDay(for: Date())
                        let hasRecord = activeDays.contains(day) || data.sleep(on: day, calendar: calendar).totalDuration != nil

                        Button {
                            selectionTick += 1
                            withAnimation(reduceMotion ? nil : FGMotion.snappy) {
                                selectedDate = day
                            }
                        } label: {
                            VStack(spacing: 5) {
                                Text(shortWeekday(day))
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(isSelected ? FGTheme.onBrand.opacity(0.78) : FGTheme.inkTertiary)

                                Text("\(calendar.component(.day, from: day))")
                                    .font(.system(size: 14.5, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(isSelected ? FGTheme.onBrand : (isFuture ? FGTheme.inkTertiary : FGTheme.brand))

                                Circle()
                                    .fill(hasRecord ? (isSelected ? FGTheme.onBrand : FGTheme.inkSecondary) : Color.clear)
                                    .frame(width: 3.5, height: 3.5)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(isSelected ? FGTheme.brand : Color.clear)
                            )
                        }
                        .disabled(isFuture)
                        .buttonStyle(FGPressButtonStyle(scale: 0.95))
                        .accessibilityLabel(day.formatted(.dateTime.month().day().weekday()))
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
            }
        }
    }

    private func stepWeek(by delta: Int) {
        guard let next = calendar.date(byAdding: .day, value: delta * 7, to: selectedDate) else { return }
        selectionTick += 1
        withAnimation(reduceMotion ? nil : FGMotion.snappy) {
            selectedDate = min(next, Date())
        }
    }

    // MARK: - 3 列极简概览条（步数 | 静息心率或睡眠 | 今日心情）

    @ViewBuilder
    private var dayOverviewCard: some View {
        let cells: [FGStatFooterGrid.Cell] = {
            var list: [FGStatFooterGrid.Cell] = []
            if let steps = todayStepsSummary {
                let sub: String? = {
                    if calendar.isDateInToday(selectedDate), let cutoff = data.snapshotDate,
                       calendar.isDate(cutoff, inSameDayAs: selectedDate) {
                        return "截至 \(cutoff.formatted(.dateTime.hour().minute()))"
                    }
                    return "当日步数"
                }()
                list.append(.init(label: "步数", value: Int(steps.rounded()).formatted(), sublabel: sub))
            }
            if let total = sleepDay.totalDuration {
                list.append(.init(label: "睡眠", value: FGCompactFormat.duration(total), sublabel: "含已确认午睡"))
            } else if let rhr = dayRestingHR {
                list.append(.init(label: "静息心率", value: "\(Int(rhr.rounded()))", sublabel: "次/分"))
            }
            if let mood = dayLatestMood {
                list.append(.init(
                    label: "当日心情",
                    value: mood.feeling.descriptor.title,
                    sublabel: mood.occurredAt.formatted(.dateTime.hour().minute())
                ))
            }
            return list
        }()

        if !cells.isEmpty {
            FGCard(padding: 16, cornerRadius: 24) {
                FGStatFooterGrid(cells: cells, topBordered: false)
            }
        }
    }

    private var explanationCard: some View {
        FGCard(padding: 16, cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    selectionTick += 1
                    withAnimation(reduceMotion ? nil : FGMotion.standard) {
                        explanationExpanded.toggle()
                    }
                } label: {
                    HStack {
                        Text("当日五维解读")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(FGTheme.brand)
                        Spacer()
                        HStack(spacing: 4) {
                            Text(explanationExpanded ? "收起" : "展开")
                            Image(systemName: "chevron.down")
                                .font(.system(size: 10, weight: .semibold))
                                .rotationEffect(.degrees(explanationExpanded ? 180 : 0))
                        }
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(FGTheme.inkSecondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if explanationExpanded {
                    VStack(alignment: .leading, spacing: 8) {
                        Rectangle().fill(FGTheme.hairline).frame(height: 0.5).padding(.top, 10)
                        ForEach(explanation.indices, id: \.self) { index in
                            Text(explanation[index])
                                .font(.system(size: 13))
                                .foregroundStyle(FGTheme.inkSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if let hrv {
                            Rectangle().fill(FGTheme.hairline).frame(height: 0.5).padding(.vertical, 2)
                            Text("心跳节奏（HRV）· \(hrv.date.formatted(.dateTime.hour().minute())) · \(hrv.source)")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(FGTheme.brand)
                            Text("个人区间只描述过去的读数，偏离区间不能单独判断危险或压力高低。")
                                .font(.system(size: 11.5))
                                .foregroundStyle(FGTheme.inkTertiary)
                        }
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
    }

    private var emptyDayCard: some View {
        FGCard(padding: 24, cornerRadius: 24) {
            VStack(spacing: 10) {
                Image(systemName: "clock")
                    .font(.system(size: 24, weight: .light))
                    .foregroundStyle(FGTheme.inkTertiary)
                Text("当天暂无可读记录")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(FGTheme.brand)
                Button { addFeeling(selectedDate) } label: {
                    Text("补记这一天的感受")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(FGTheme.onBrand)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(Capsule().fill(FGTheme.brand))
                }
                .buttonStyle(FGPressButtonStyle())
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - 双轨时间轴行与卡内折叠后台心率

    private func timelineRow<Content: View>(
        _ event: TimelineEvent, isLast: Bool, dashedNode: Bool, @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(event.occurredAt, format: .dateTime.hour().minute())
                .font(.system(size: 11.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(FGTheme.inkTertiary)
                .lineLimit(1)
                .frame(width: 40, alignment: .trailing)
                .padding(.top, 16)

            VStack(spacing: 0) {
                DualTrackNode(track: event.track, accent: FGTheme.inkSecondary, dashed: dashedNode)
                    .padding(.top, 17)
                if !isLast {
                    Rectangle()
                        .fill(FGTheme.hairline)
                        .frame(width: 1)
                        .frame(maxHeight: .infinity)
                        .padding(.top, 5)
                }
            }
            .frame(width: 14)

            content()
                .padding(.bottom, isLast ? 0 : 11)
        }
    }

    private func foldedPulseCard(row: PulseTimelineRow, summary: String) -> some View {
        let expanded = expandedCardiacIDs.contains(row.id)
        let bpms: [Double] = row.events.compactMap { event in
            if case .stressAssessment(let assessment, _) = event.payload {
                return assessment.samples.last(where: { $0.metric == .pulse })?.value
            }
            return nil
        }
        let rangeSubtitle: String = {
            if let lo = bpms.min(), let hi = bpms.max() {
                let loInt = Int(lo.rounded())
                let hiInt = Int(hi.rounded())
                return loInt == hiInt ? "\(loInt) 次/分 · 后台自动收纳" : "\(loInt)–\(hiInt) 次/分 · 后台自动收纳"
            }
            return "后台自动收纳"
        }()

        return FGCard(padding: 15, cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    selectionTick += 1
                    withAnimation(reduceMotion ? nil : FGMotion.standard) {
                        if expanded {
                            expandedCardiacIDs.remove(row.id)
                        } else {
                            expandedCardiacIDs.insert(row.id)
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(summary)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(FGTheme.brand)
                            Text(rangeSubtitle)
                                .font(.system(size: 11.5))
                                .monospacedDigit()
                                .foregroundStyle(FGTheme.inkTertiary)
                        }
                        Spacer()
                        HStack(spacing: 3) {
                            Text(expanded ? "收起" : "展开")
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9.5, weight: .semibold))
                                .rotationEffect(.degrees(expanded ? 180 : 0))
                        }
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(FGTheme.inkSecondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(expanded ? "已展开" : "已收起")

                if expanded {
                    VStack(spacing: 6) {
                        Rectangle()
                            .fill(FGTheme.hairline)
                            .frame(height: 0.5)
                            .padding(.vertical, 6)

                        ForEach(row.events.reversed()) { event in
                            if case .stressAssessment(let assessment, let correction) = event.payload {
                                let evidence = StressEvidencePresentation.build(
                                    assessment: assessment,
                                    correction: correction,
                                    now: Date(),
                                    calendar: calendar
                                )
                                let shortReason = shortPulseContext(assessment, correction: correction)
                                Button {
                                    openEvidence?(assessment)
                                } label: {
                                    HStack(spacing: 8) {
                                        Text("\(event.occurredAt.formatted(.dateTime.hour().minute())) · \(evidence.pulseValueText) · \(shortReason)")
                                            .font(.system(size: 12))
                                            .monospacedDigit()
                                            .foregroundStyle(FGTheme.inkSecondary)
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                        Spacer(minLength: 4)
                                        Text("说明 ›")
                                            .font(.system(size: 11.5, weight: .medium))
                                            .foregroundStyle(FGTheme.inkTertiary)
                                    }
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 8.5)
                                    .background(FGRecess(cornerRadius: 11))
                                }
                                .buttonStyle(FGPressButtonStyle(scale: 0.98))
                                .disabled(openEvidence == nil)
                            }
                        }
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
    }

    private func shortPulseContext(_ assessment: StressAssessment, correction: String?) -> String {
        if let correction, !correction.isEmpty { return correction }
        switch assessment.unavailable {
        case .exercise: return "活动中"
        case .recovery: return "刚活动完，不计压力"
        case .asleep: return "睡眠中"
        case .practice: return "放松练习中"
        case .mixedSources: return "多设备记录"
        case .baseline: return "熟悉基准中"
        case .unknown: return "静息记录"
        case nil: return "静坐记录"
        }
    }

    @ViewBuilder
    private func eventCard(_ event: TimelineEvent) -> some View {
        switch event.payload {
        case .sleepSummary(let duration, let summary):
            FGCard(padding: 15, cornerRadius: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .center) {
                        Text("昨夜睡眠 · \(DurationFormat.text(duration))")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(FGTheme.brand)
                        Spacer()
                        Button {
                            selectionTick += 1
                            withAnimation(reduceMotion ? nil : FGMotion.standard) {
                                sleepExpanded.toggle()
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(sleepExpanded ? "收起" : "分期")
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .rotationEffect(.degrees(sleepExpanded ? 180 : 0))
                            }
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(FGTheme.inkSecondary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(FGRecess(cornerRadius: 999))
                        }
                        .buttonStyle(.plain)
                    }

                    Text("\(summary.start.formatted(.dateTime.hour().minute())) – \(summary.end.formatted(.dateTime.hour().minute())) · \(summary.sourceLabel)")
                        .font(.system(size: 11.5))
                        .monospacedDigit()
                        .foregroundStyle(FGTheme.inkTertiary)

                    if sleepExpanded {
                        Rectangle().fill(FGTheme.hairline).frame(height: 0.5).padding(.vertical, 2)
                        SleepStagesChartView(summary: summary)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
            }

        case .nap(let nap):
            let span = DurationFormat.text(nap.end.timeIntervalSince(nap.start))
            FGCard(padding: 15, cornerRadius: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("\(nap.status == .pending ? "待确认午睡" : "午睡") · \(span)")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(FGTheme.brand)
                        Spacer()
                        if nap.status == .pending {
                            Button { confirmNap(nap) } label: {
                                Text("确认")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(FGTheme.onBrand)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(FGTheme.brand))
                            }
                            .buttonStyle(FGPressButtonStyle())
                        } else {
                            Menu {
                                Button("删除本人记录", systemImage: "trash", role: .destructive) { deleteNap(nap) }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .foregroundStyle(FGTheme.inkTertiary)
                                    .frame(width: 28, height: 28)
                            }
                            .accessibilityLabel("午睡记录操作")
                        }
                    }

                    Text("\(nap.start.formatted(.dateTime.hour().minute())) – \(nap.end.formatted(.dateTime.hour().minute())) · \(nap.source)\(nap.status == .pending ? " · 待确认" : " · 已计入全天")")
                        .font(.system(size: 11.5))
                        .monospacedDigit()
                        .foregroundStyle(FGTheme.inkTertiary)
                }
            }

        case .feeling(let entry):
            let tint = FGTheme.color(for: entry.feeling)
            let trimmedNote = entry.note.trimmingCharacters(in: .whitespacesAndNewlines)
            FGCard(padding: 15, cornerRadius: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .center, spacing: 7) {
                        if entry.feeling.descriptor.kind == .mood {
                            FGMoodGlyph(feeling: entry.feeling).frame(width: 18, height: 18)
                        }
                        Text("\(entry.allDay == true ? "全天心情" : entry.feeling.descriptor.kind.title) · \(entry.feeling.descriptor.title)")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(FGTheme.brand)
                        Spacer()
                        Menu {
                            Button("更正记录", systemImage: "pencil") { editFeeling(entry) }
                            Button("删除", systemImage: "trash", role: .destructive) { deleteFeeling(entry) }
                        } label: {
                            Image(systemName: "ellipsis")
                                .foregroundStyle(FGTheme.inkTertiary)
                                .frame(width: 28, height: 28)
                        }
                        .accessibilityLabel("感受记录操作")
                    }

                    Text(feelingSubtitle(entry))
                        .font(.system(size: 11.5))
                        .foregroundStyle(FGTheme.inkTertiary)

                    if !trimmedNote.isEmpty {
                        HStack(spacing: 0) {
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(tint.opacity(0.65))
                                .frame(width: 2.5)
                            Text(trimmedNote)
                                .font(.system(size: 13))
                                .foregroundStyle(FGTheme.brand)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .background(FGRecess(cornerRadius: 11))
                        .padding(.top, 2)
                    }
                }
            }
            .contextMenu {
                Button("更正记录", systemImage: "pencil") { editFeeling(entry) }
                Button("删除", systemImage: "trash", role: .destructive) { deleteFeeling(entry) }
            }

        case .reading(let reading):
            let isManualOwned = reading.sourceKey == "feelgood-manual"
            FGCard(padding: 15, cornerRadius: 18) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("\(reading.metric.title) · \(reading.value.formatted(.number.precision(.fractionLength(0...2)))) \(reading.metric.unit)")
                            .font(.system(size: 14.5, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(FGTheme.brand)
                        Spacer()
                        if isManualOwned {
                            Menu {
                                Button("删除", systemImage: "trash", role: .destructive) { deleteMeasurement(reading) }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .foregroundStyle(FGTheme.inkTertiary)
                                    .frame(width: 28, height: 28)
                            }
                            .accessibilityLabel("测量记录操作")
                        }
                    }

                    Text(reading.source + (reading.isManual ? " · 手工录入" : ""))
                        .font(.system(size: 11.5))
                        .foregroundStyle(FGTheme.inkTertiary)

                    if let ref = data.allHealth.cardiacReference(for: reading, calendar: calendar) {
                        Text("平时相近时段中位数 \(ref.median.formatted(.number.precision(.fractionLength(0...1)))) \(reading.metric.unit)（近 28 天 · \(ref.count) 天）")
                            .font(.system(size: 11.5))
                            .foregroundStyle(FGTheme.inkSecondary)
                    }
                }
            }

        case .cardiacSummary(let summary):
            let isExpanded = expandedCardiacIDs.contains(event.id)
            let canExpand = summary.metric == .hrv && summary.samples.count > 1
            let minText = Int(summary.minValue.rounded())
            let maxText = Int(summary.maxValue.rounded())
            let avgText = Int(summary.average.rounded())
            FGCard(padding: 15, cornerRadius: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("\(summary.metric.title) · \(minText)–\(maxText) \(summary.metric.unit)")
                            .font(.system(size: 14.5, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(FGTheme.brand)
                        Spacer()
                        if canExpand {
                            Button {
                                selectionTick += 1
                                withAnimation(reduceMotion ? nil : FGMotion.standard) {
                                    if isExpanded { expandedCardiacIDs.remove(event.id) }
                                    else { expandedCardiacIDs.insert(event.id) }
                                }
                            } label: {
                                HStack(spacing: 3) {
                                    Text(isExpanded ? "收起" : "展开 \(summary.samples.count) 次")
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                                }
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(FGTheme.inkSecondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Text("均值 \(avgText) \(summary.metric.unit) · \(summary.source)")
                        .font(.system(size: 11.5))
                        .monospacedDigit()
                        .foregroundStyle(FGTheme.inkTertiary)

                    if canExpand && isExpanded {
                        VStack(spacing: 6) {
                            Rectangle().fill(FGTheme.hairline).frame(height: 0.5).padding(.vertical, 4)
                            ForEach(summary.samples) { sample in
                                HStack {
                                    Text(sample.date, format: .dateTime.hour().minute())
                                        .foregroundStyle(FGTheme.inkSecondary)
                                    Text("\(sample.value.formatted(.number.precision(.fractionLength(0...1)))) \(sample.metric.unit)")
                                        .fontWeight(.semibold)
                                        .foregroundStyle(FGTheme.brand)
                                    Spacer()
                                    Text(sample.source)
                                        .foregroundStyle(FGTheme.inkTertiary)
                                }
                                .font(.system(size: 12))
                                .monospacedDigit()
                                .padding(.horizontal, 11)
                                .padding(.vertical, 8)
                                .background(FGRecess(cornerRadius: 11))
                            }
                        }
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
            }

        case .workout(let workout):
            FGCard(padding: 15, cornerRadius: 18) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("\(workout.title) · \(DurationFormat.text(workout.duration))")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(FGTheme.brand)
                    Text("\(workout.start.formatted(.dateTime.hour().minute())) – \(workout.end.formatted(.dateTime.hour().minute())) · \(workout.source)")
                        .font(.system(size: 11.5))
                        .monospacedDigit()
                        .foregroundStyle(FGTheme.inkTertiary)
                }
            }

        case .stressAssessment(let row, let correction):
            let evidence = StressEvidencePresentation.build(
                assessment: row,
                correction: correction,
                now: Date(),
                calendar: calendar
            )
            Button { openEvidence?(row) } label: {
                FGCard(padding: 15, cornerRadius: 18) {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(row.samples.contains { $0.metric == .pulse }
                                 ? "心率 · \(evidence.pulseValueText)" : "心跳节奏 · \(evidence.hrvValueText)")
                                .font(.system(size: 14.5, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(FGTheme.brand)
                            Spacer()
                            if openEvidence != nil {
                                Text("说明 ›")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(FGTheme.inkTertiary)
                            }
                        }
                        Text("\(evidence.sourceLabel) · \(shortPulseContext(row, correction: correction))")
                            .font(.system(size: 11.5))
                            .foregroundStyle(FGTheme.inkTertiary)
                    }
                }
            }
            .buttonStyle(FGPressButtonStyle())
            .disabled(openEvidence == nil)

        case .relaxation(let item):
            let seconds = max(1, Int(item.end.timeIntervalSince(item.start)))
            FGCard(padding: 15, cornerRadius: 18) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(item.kind.userTitle)
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(FGTheme.brand)
                        Spacer()
                        SemanticBadge(
                            text: item.completed ? "已完成" : "中途退出 (\(seconds)秒)",
                            tint: item.completed ? FGTheme.feelingGreen : FGTheme.inkSecondary,
                            isEmphasized: item.completed
                        )
                    }
                    let fb = item.feedback.map { " · 感受：\($0.userTitle)" } ?? ""
                    Text("\(item.start.formatted(.dateTime.hour().minute())) – \(item.end.formatted(.dateTime.hour().minute()))\(fb)")
                        .font(.system(size: 11.5))
                        .monospacedDigit()
                        .foregroundStyle(FGTheme.inkTertiary)
                }
            }
        }
    }

    private func feelingSubtitle(_ entry: FeelingEntry) -> String {
        var text = "你自己记下 · \(entry.source.title)"
        if abs(entry.recordedAt.timeIntervalSince(entry.occurredAt)) >= 60 {
            text += " · 补记于 \(entry.recordedAt.formatted(.dateTime.month().day().hour().minute()))"
        }
        return text
    }

    private var datePickerSheet: some View {
        FGSheetContainer(title: "选择日期", detentStyle: .comfortable) {
            FGCard(padding: 10, cornerRadius: 22) {
                DatePicker("选择回顾日期", selection: $draftDate, in: ...Date(), displayedComponents: .date)
                    .datePickerStyle(.graphical)
            }
        } footer: {
            FGSheetPrimaryButton(title: "查看这一天") {
                selectedDate = min(draftDate, Date())
                showDatePicker = false
            }
        }
    }

    private func shortWeekday(_ date: Date) -> String {
        switch calendar.component(.weekday, from: date) {
        case 1: "日"
        case 2: "一"
        case 3: "二"
        case 4: "三"
        case 5: "四"
        case 6: "五"
        case 7: "六"
        default: ""
        }
    }
}
#endif
