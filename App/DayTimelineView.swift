#if os(iOS)
import SwiftUI
import Charts
import FeelingJournal

/// 全应用唯一共用的单日状态回顾页：双轨时间刻度轴 + 睡眠折叠展开 + `•••` 上下文菜单。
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
    @State private var feelingDays: Set<Date> = []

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
        feelingDays = snapshot.1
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

    var body: some View {
        if embedded {
            timelineBody
        } else {
            ScrollView {
                timelineBody
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 36)
            }
            .background(FGSatinBackdrop())
            .navigationTitle("当日时间线")
            .navigationBarTitleDisplayMode(.inline)
            .sensoryFeedback(.selection, trigger: selectionTick)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {

                    Menu {
                        Button("记录感受", systemImage: "square.and.pencil") { addFeeling(selectedDate) }
                        Button("补记午睡", systemImage: "moon.zzz") { addNap(selectedDate) }
                        Button("补记体重或体脂", systemImage: "scalemass") { addMeasurement(selectedDate) }
                    } label: {
                        Image(systemName: "plus")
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
                ProgressView().frame(maxWidth: .infinity)
            } else if rows.isEmpty && todayStepsSummary == nil {
                emptyDayCard
            } else {
                if !explanation.isEmpty {
                    FGCard(padding: 14) {
                        DisclosureGroup("当日解读") {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(explanation.indices, id: \.self) { index in
                                    Text(explanation[index])
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                if let hrv {
                                    Divider()
                                    Text("HRV · \(hrv.date.formatted(.dateTime.year().month().day().hour().minute())) · \(hrv.source)")
                                    Text("个人区间只描述过去的读数，偏离区间不能单独判断危险或压力高低。")
                                }
                            }
                            .font(.subheadline)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 8)
                        }
                        .font(.headline)
                        .id(input.day)
                    }
                }
                if let steps = todayStepsSummary {
                    dayOverviewRibbon(steps: steps)
                }
                LazyVStack(spacing: 0) {
                    ForEach(rows) { row in
                        if let summary = row.summary, let first = row.events.first {
                            let expanded = expandedCardiacIDs.contains(row.id)
                            timelineRow(first, isLast: !expanded && row.id == rows.last?.id) {
                                Button {
                                    selectionTick += 1
                                    if expanded {
                                        expandedCardiacIDs.remove(row.id)
                                    } else {
                                        expandedCardiacIDs.insert(row.id)
                                    }
                                } label: {
                                    FGCard(padding: 14) {
                                        HStack {
                                            Text(summary).font(.subheadline.weight(.semibold))
                                            Spacer()
                                            Image(systemName: expanded ? "chevron.up" : "chevron.down")
                                                .font(.caption)
                                        }
                                    }
                                }
                                .buttonStyle(FGPressButtonStyle())
                                .accessibilityValue(expanded ? "已展开" : "已收起")
                            }
                        }
                        if row.summary == nil || expandedCardiacIDs.contains(row.id) {
                            ForEach(row.events) { event in
                                timelineRow(event, isLast: event.id == rows.last?.events.last?.id) {
                                    eventCard(event)
                                }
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
            expandedCardiacIDs.removeAll()
        }
    }

    private var weekStripCard: some View {
        FGCard(padding: 10, cornerRadius: 20) {
            VStack(spacing: 8) {
                HStack {
                    Button { stepWeek(by: -1) } label: {
                        Image(systemName: "chevron.left")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(FGTheme.surfaceSubtle))
                    }
                    .accessibilityLabel("上一周")

                    Spacer()

                    Button {
                        draftDate = selectedDate
                        showDatePicker = true
                    } label: {
                        Label(selectedDate.formatted(.dateTime.year().month().day()), systemImage: "calendar")
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(.primary)

                    let target = originDate ?? Date()
                    if !calendar.isDate(target, inSameDayAs: selectedDate) {
                        Button(originDate == nil ? "今天" : "原日期") {
                            selectionTick += 1
                            selectedDate = target
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button { stepWeek(by: 1) } label: {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(FGTheme.surfaceSubtle))
                    }
                    .disabled(!canStepNextWeek)
                    .opacity(canStepNextWeek ? 1 : 0.3)
                    .accessibilityLabel("下一周")
                }

                HStack(spacing: 2) {
                    ForEach(weekDays, id: \.self) { day in
                        let isSelected = calendar.isDate(day, inSameDayAs: selectedDate)
                        let isFuture = calendar.startOfDay(for: day) > calendar.startOfDay(for: Date())
                        let hasSleep = data.sleep(on: day, calendar: calendar).totalDuration != nil
                        let hasFeeling = feelingDays.contains(day)

                        Button {
                            selectionTick += 1
                            withAnimation(reduceMotion ? nil : FGMotion.snappy) {
                                selectedDate = day
                            }
                        } label: {
                            VStack(spacing: 5) {
                                Text(shortWeekday(day))
                                    .font(.caption2.weight(.semibold))
                                    .opacity(isSelected ? 0.85 : 0.65)

                                Text("\(calendar.component(.day, from: day))")
                                    .font(.system(size: 15, weight: .semibold))
                                    .monospacedDigit()

                                HStack(spacing: 3) {
                                    if hasSleep {
                                        Circle()
                                            .fill(isSelected ? FGTheme.onBrand.opacity(0.85) : FGTheme.sleepCore)
                                            .frame(width: 4.5, height: 4.5)
                                    }
                                    if hasFeeling {
                                        Circle()
                                            .fill(isSelected ? FGTheme.onBrand : FGTheme.feelingCoral)
                                            .frame(width: 4.5, height: 4.5)
                                    }
                                }
                                .frame(height: 5)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .foregroundStyle(isSelected ? FGTheme.onBrand : (isFuture ? Color.secondary.opacity(0.45) : Color.primary))
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(isSelected ? FGTheme.brand : Color.clear)
                            )
                        }
                        .disabled(isFuture)
                        .buttonStyle(FGPressButtonStyle())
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

    private func dayOverviewRibbon(steps: Double) -> some View {
        FGCard(padding: 13, cornerRadius: 18) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("当日步数")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("\(Int(steps).formatted()) 步")
                        .font(.system(size: 17, weight: .semibold))
                        .monospacedDigit()
                }
                if let total = sleepDay.totalDuration {
                    Divider().frame(height: 26)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("全天已确认睡眠")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(DurationFormat.text(total))
                            .font(.system(size: 17, weight: .semibold))
                            .monospacedDigit()
                    }
                }
                Spacer()
            }
        }
    }

    private var emptyDayCard: some View {
        FGCard(padding: 24) {
            VStack(spacing: 8) {
                Image(systemName: "clock.badge.questionmark")
                    .font(.system(size: 26))
                    .foregroundStyle(.tertiary)
                Text("当天暂无可读记录")
                    .font(.headline)
                Button("补记这一天的感受") { addFeeling(selectedDate) }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(FGTheme.onBrand)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(Capsule().fill(FGTheme.brand))
                    .padding(.top, 6)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func timelineRow<Content: View>(
        _ event: TimelineEvent, isLast: Bool, @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(event.occurredAt, format: .dateTime.hour().minute())
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .frame(width: 58, alignment: .trailing)
                .padding(.top, 14)

            VStack(spacing: 0) {
                DualTrackNode(track: event.track, accent: accentColor(for: event))
                    .padding(.top, 14)
                if !isLast {
                    Rectangle()
                        .fill(FGTheme.cardStroke)
                        .frame(width: 1.5)
                        .frame(maxHeight: .infinity)
                        .padding(.top, 4)
                }
            }
            .frame(width: 16)

            content()
                .padding(.bottom, isLast ? 0 : 12)
        }
    }

    @ViewBuilder
    private func eventCard(_ event: TimelineEvent) -> some View {
        switch event.payload {
        case .sleepSummary(let duration, let summary):
            FGCard(padding: 14, cornerRadius: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("昨夜睡眠 · \(DurationFormat.text(duration))")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Button {
                            selectionTick += 1
                            withAnimation(reduceMotion ? nil : FGMotion.standard) {
                                sleepExpanded.toggle()
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(sleepExpanded ? "收起" : "查看分期")
                                Image(systemName: "chevron.down")
                                    .font(.caption2.weight(.bold))
                                    .rotationEffect(.degrees(sleepExpanded ? 180 : 0))
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(FGTheme.brand)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(FGTheme.brandSoft))
                        }
                    }

                    HStack(spacing: 6) {
                        Text("\(summary.start.formatted(.dateTime.hour().minute())) – \(summary.end.formatted(.dateTime.hour().minute()))")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        SemanticBadge(text: summary.sourceLabel)
                    }

                    if sleepExpanded {
                        Divider().padding(.vertical, 2)
                        SleepStagesChartView(summary: summary)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
            }

        case .nap(let nap):
            let span = DurationFormat.text(nap.end.timeIntervalSince(nap.start))
            FGCard(padding: 14, cornerRadius: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("\(nap.status == .pending ? "待确认午睡" : "午睡") · \(span)")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        if nap.status == .pending {
                            Button("确认") { confirmNap(nap) }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(FGTheme.onBrand)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(FGTheme.brand))
                        } else {
                            Menu {
                                Button("删除本人记录", systemImage: "trash", role: .destructive) { deleteNap(nap) }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .foregroundStyle(.secondary)
                                    .frame(width: 28, height: 28)
                            }
                            .accessibilityLabel("午睡记录操作")
                        }
                    }

                    HStack(spacing: 6) {
                        Text("\(nap.start.formatted(.dateTime.hour().minute())) – \(nap.end.formatted(.dateTime.hour().minute()))")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        SemanticBadge(
                            text: nap.status == .pending ? "待确认" : "已计入全天",
                            tint: nap.status == .pending ? FGTheme.feelingAmber : FGTheme.brand,
                            isEmphasized: true
                        )
                        SemanticBadge(text: nap.source)
                    }
                }
            }

        case .feeling(let entry):
            let tint = FGTheme.color(for: entry.feeling)
            let trimmedNote = entry.note.trimmingCharacters(in: .whitespacesAndNewlines)
            FGCard(padding: 14, cornerRadius: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .center, spacing: 7) {
                        Text(entry.allDay == true ? "全天心情" : entry.feeling.descriptor.kind.title)
                            .font(.subheadline.weight(.semibold))
                        SemanticBadge(text: entry.feeling.descriptor.title, tint: tint, isEmphasized: true)
                        Spacer()
                        Menu {
                            Button("更正记录", systemImage: "pencil") { editFeeling(entry) }
                            Button("删除", systemImage: "trash", role: .destructive) { deleteFeeling(entry) }
                        } label: {
                            Image(systemName: "ellipsis")
                                .foregroundStyle(.secondary)
                                .frame(width: 28, height: 28)
                        }
                        .accessibilityLabel("感受记录操作")
                    }

                    HStack(spacing: 6) {
                        SemanticBadge(text: entry.source.title)
                        if abs(entry.recordedAt.timeIntervalSince(entry.occurredAt)) >= 60 {
                            Text("填写于 \(entry.recordedAt.formatted(.dateTime.month().day().hour().minute()))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if !trimmedNote.isEmpty {
                        HStack(spacing: 0) {
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(tint.opacity(0.65))
                                .frame(width: 3)
                            Text(trimmedNote)
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(FGTheme.surfaceSubtle))
                    }
                }
            }
            .contextMenu {
                Button("更正记录", systemImage: "pencil") { editFeeling(entry) }
                Button("删除", systemImage: "trash", role: .destructive) { deleteFeeling(entry) }
            }

        case .reading(let reading):
            let isManualOwned = reading.sourceKey == "feelgood-manual"
            FGCard(padding: 14, cornerRadius: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("\(reading.metric.title) · \(reading.value.formatted(.number.precision(.fractionLength(0...2)))) \(reading.metric.unit)")
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                        Spacer()
                        if isManualOwned {
                            Menu {
                                Button("删除", systemImage: "trash", role: .destructive) { deleteMeasurement(reading) }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .foregroundStyle(.secondary)
                                    .frame(width: 28, height: 28)
                            }
                            .accessibilityLabel("测量记录操作")
                        }
                    }

                    HStack(spacing: 6) {
                        SemanticBadge(text: reading.source + (reading.isManual ? " · 手工录入" : ""))
                    }

                    if let ref = data.allHealth.cardiacReference(for: reading, calendar: calendar) {
                        Text("近 28 天同来源相近时段中位数 \(ref.median.formatted(.number.precision(.fractionLength(0...1)))) \(reading.metric.unit)（\(ref.count) 天）")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

        case .cardiacSummary(let summary):
            let isExpanded = expandedCardiacIDs.contains(event.id)
            let canExpand = summary.metric == .hrv && summary.samples.count > 1
            let minText = Int(summary.minValue.rounded())
            let maxText = Int(summary.maxValue.rounded())
            let avgText = Int(summary.average.rounded())
            FGCard(padding: 14, cornerRadius: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(summary.metric.title) · \(minText)–\(maxText) \(summary.metric.unit)")
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                        Spacer()
                        if canExpand {
                            Button {
                                selectionTick += 1
                                withAnimation(reduceMotion ? nil : FGMotion.standard) {
                                    if isExpanded {
                                        expandedCardiacIDs.remove(event.id)
                                    } else {
                                        expandedCardiacIDs.insert(event.id)
                                    }
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(isExpanded ? "收起" : "展开 \(summary.samples.count) 次")
                                    Image(systemName: "chevron.down")
                                        .font(.caption2.weight(.bold))
                                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(FGTheme.cardiacRose)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(FGTheme.cardiacRose.opacity(0.12)))
                            }
                        }
                    }

                    HStack(spacing: 6) {
                        SemanticBadge(
                            text: "均值 \(avgText) \(summary.metric.unit)",
                            tint: FGTheme.cardiacRose,
                            isEmphasized: true
                        )
                        if summary.sampleCount > 1 && !canExpand {
                            SemanticBadge(text: "\(summary.sampleCount) 次采样")
                        }
                        SemanticBadge(text: summary.source)
                    }

                    if canExpand && isExpanded {
                        Divider().padding(.vertical, 2)
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(summary.samples) { sample in
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack {
                                        Text(sample.date, format: .dateTime.hour().minute())
                                            .font(.caption.weight(.semibold))
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                        Text("\(sample.value.formatted(.number.precision(.fractionLength(0...1)))) \(sample.metric.unit)")
                                            .font(.caption.weight(.bold))
                                            .monospacedDigit()
                                        Spacer()
                                        Text(sample.source)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    if let ref = data.allHealth.cardiacReference(for: sample, calendar: calendar) {
                                        Text("近 28 天相近时段中位数 \(ref.median.formatted(.number.precision(.fractionLength(0...1)))) \(sample.metric.unit)（\(ref.count) 天）")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
            }

        case .workout(let workout):
            FGCard(padding: 14, cornerRadius: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(workout.title) · \(DurationFormat.text(workout.duration))")
                        .font(.subheadline.weight(.semibold))
                    HStack(spacing: 6) {
                        Text("\(workout.start.formatted(.dateTime.hour().minute())) – \(workout.end.formatted(.dateTime.hour().minute()))")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        SemanticBadge(text: workout.source)
                    }
                }
            }

        case .stressAssessment(let row, let correction):
            let evidence = StressEvidencePresentation.build(
                assessment: row,
                correction: correction,
                now: Date(),
                calendar: calendar
            )
            Button {
                openEvidence?(row)
            } label: {
                FGCard(padding: 14) {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Text(row.samples.contains { $0.metric == .pulse }
                                 ? "心率 · \(evidence.pulseValueText)" : "恢复力 · \(evidence.hrvValueText)")
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                            Spacer()
                            if openEvidence != nil {
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Text(row.publishedTier == nil ? row.pulseExplanation : evidence.badge.title)
                            .font(.footnote)
                        Text(evidence.sourceLabel)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if let note = correction, !note.isEmpty {
                            Text("本人补充：\(note)")
                                .font(.footnote)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
            .buttonStyle(FGPressButtonStyle())
            .disabled(openEvidence == nil)

        case .relaxation(let item):
            let seconds = max(1, Int(item.end.timeIntervalSince(item.start)))
            FGCard(padding: 14, cornerRadius: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(item.kind.userTitle)
                            .font(.subheadline.weight(.semibold))
                        SemanticBadge(
                            text: item.completed ? "已完成" : "中途退出 (\(seconds)秒)",
                            tint: item.completed ? FGTheme.feelingGreen : FGTheme.moodCalm,
                            isEmphasized: true
                        )
                        Spacer()
                    }
                    HStack(spacing: 6) {
                        Text("\(item.start.formatted(.dateTime.hour().minute())) – \(item.end.formatted(.dateTime.hour().minute()))")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        if let feedback = item.feedback {
                            SemanticBadge(text: "反馈：\(feedback.userTitle)", tint: FGTheme.brand, isEmphasized: true)
                        }
                    }
                }
            }
        }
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

    private func accentColor(for event: TimelineEvent) -> Color {
        switch event.payload {
        case .sleepSummary, .nap:
            return FGTheme.sleepCore
        case .feeling:
            return FGTheme.feelingCoral
        case .reading(let reading):
            return (reading.metric == .hrv || reading.metric == .restingHeartRate || reading.metric == .heartRate)
                ? FGTheme.cardiacRose : FGTheme.brand
        case .cardiacSummary:
            return FGTheme.cardiacRose
        case .workout:
            return FGTheme.feelingGreen
        case .stressAssessment(let row, _):
            if let tier = row.publishedTier { return FGTheme.color(for: tier) }
            return FGTheme.moodCalm
        case .relaxation:
            return FGTheme.brand
        }
    }
}
#endif
