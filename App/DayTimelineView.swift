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
    @State private var selectionTick = 0

    private var canStepNextWeek: Bool {
        guard let last = weekDays.last else { return false }
        return calendar.startOfDay(for: last) < calendar.startOfDay(for: Date())
    }

    private var sleepDay: SleepDay {
        data.sleep(on: selectedDate, calendar: calendar)
    }

    private var events: [TimelineEvent] {
        TimelineEvent.buildDay(
            selectedDate,
            sleep: sleepDay,
            health: data.allHealth,
            entries: entries,
            calendar: calendar,
            dayIndex: data.dayIndex,
            stressAssessments: stressJournal.history,
            stressCorrections: stressJournal.corrections,
            relaxations: Array(stressJournal.relaxations.values)
        )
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
            .navigationTitle(selectedDate.formatted(.dateTime.month().day().weekday()))
            .navigationBarTitleDisplayMode(.large)
            .sensoryFeedback(.selection, trigger: selectionTick)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { showDatePicker = true } label: {
                        Image(systemName: "calendar")
                    }
                    .accessibilityLabel("选择回顾日期")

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
            .sheet(isPresented: $showDatePicker) {
                datePickerSheet
            }
            .onChange(of: selectedDate) { _, _ in
                sleepExpanded = false
                expandedCardiacIDs.removeAll()
            }
        }
    }

    private var timelineBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            weekStripCard

            if let steps = todayStepsSummary {
                dayOverviewRibbon(steps: steps)
            }

            if events.isEmpty {
                emptyDayCard
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(events.enumerated()), id: \.element.id) { index, event in
                        timelineRow(event, isLast: index == events.count - 1)
                    }
                }
            }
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

                    if !embedded, let origin = originDate, !calendar.isDate(origin, inSameDayAs: selectedDate) {
                        Button("回到原日期 (\(origin.formatted(.dateTime.month().day())))") {
                            selectionTick += 1
                            withAnimation(reduceMotion ? nil : FGMotion.snappy) {
                                selectedDate = origin
                            }
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(FGTheme.brand)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(FGTheme.brandSoft))
                    } else if !calendar.isDateInToday(selectedDate) {
                        Button("回到今天") {
                            selectionTick += 1
                            withAnimation(reduceMotion ? nil : FGMotion.snappy) {
                                selectedDate = Date()
                            }
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(FGTheme.brand)
                    } else if let first = weekDays.first, let last = weekDays.last {
                        Text("\(first.formatted(.dateTime.month().day())) – \(last.formatted(.dateTime.month().day()))")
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
                        let hasFeeling = entries.contains { calendar.isDate($0.occurredAt, inSameDayAs: day) }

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
                        .tracking(-0.3)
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
                            .tracking(-0.3)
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
                Text("未佩戴手表或尚未填写感受时保持空白，不自动补零。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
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

    private func timelineRow(_ event: TimelineEvent, isLast: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(event.occurredAt, format: .dateTime.hour().minute())
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 42, alignment: .trailing)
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

            eventCard(event)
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
            let tint = FGTheme.color(for: evidence.badge)
            Button {
                openEvidence?(row)
            } label: {
                FGCard(padding: 14, cornerRadius: 18) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 7) {
                            Image(systemName: evidence.badge.symbolName)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(tint)
                            Text("日间生理 · \(evidence.badge.title)")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Spacer()
                            if openEvidence != nil {
                                Text("依据 ›")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(FGTheme.brand)
                            }
                        }

                        HStack(spacing: 6) {
                            SemanticBadge(text: "心率 \(evidence.pulseValueText)")
                            SemanticBadge(text: "HRV \(evidence.hrvValueText)")
                            if evidence.isLate {
                                SemanticBadge(text: "延迟补传", tint: FGTheme.feelingAmber, isEmphasized: true)
                            }
                        }

                        if let note = correction, !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            HStack(spacing: 0) {
                                RoundedRectangle(cornerRadius: 2, style: .continuous)
                                    .fill(FGTheme.brand.opacity(0.65))
                                    .frame(width: 3)
                                Text("情境补充：\(note)")
                                    .font(.caption)
                                    .foregroundStyle(.primary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(FGTheme.surfaceSubtle))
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
                DatePicker("选择回顾日期", selection: $selectedDate, in: ...Date(), displayedComponents: .date)
                    .datePickerStyle(.graphical)
            }
        } footer: {
            FGSheetPrimaryButton(title: "查看这一天") {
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
