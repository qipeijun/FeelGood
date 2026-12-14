#if os(iOS)
import SwiftUI
import FeelingJournal

extension Date {
    var sleepTime: String { formatted(.dateTime.hour().minute()) }
    var sleepDate: String { formatted(.dateTime.month().day().weekday()) }
}

extension DateInterval {
    var sleepRange: String { "\(start.sleepTime) – \(end.sleepTime)" }
}

struct SleepOverview: View {
    let night: SleepNight
    let data: ReviewData
    let date: Date
    var compact = false
    @Environment(\.calendar) private var calendar
    @State private var difference: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits {
                HStack {
                    FGDurationHero(duration: night.duration, size: compact ? 32 : 38)
                    Spacer()
                    delta
                }
                VStack(alignment: .leading) {
                    FGDurationHero(duration: night.duration)
                    delta
                }
            }
            Text(night.interval.sleepRange + (night.efficiency.map { " · 睡眠效率 \($0.formatted(.percent))" } ?? ""))
                .monospacedDigit().foregroundStyle(.secondary)
            if compact {
                SleepTrack(night: night, range: night.interval, focus: nil)
                    .frame(height: 34).accessibilityHidden(true)
            }
            if data.sleepReadFailed {
                Text("读取失败，显示上次同步记录")
            } else if !night.gaps.isEmpty {
                Text("记录中有 \(DurationFormat.text(night.gaps.reduce(0) { $0 + $1.duration })) 空缺，未计入睡眠")
            } else if !night.summary.hasDetailedStages {
                Text("已记录睡眠时长，暂无详细分期")
            } else {
                Text("最长连续睡眠 \(DurationFormat.text(night.longestSleep.duration))")
            }
        }
        .font(.subheadline)
        .task(id: SleepRequest(day: calendar.startOfDay(for: date), revision: data.revision)) {
            difference = nil
            let history = SleepHistory(index: data.sleepIndex, calendar: calendar)
            let row = await Task.detached {
                history.compare(date, against: .mean28).rows[.sleep]
            }.value
            guard !Task.isCancelled, let row, row.referenceCount >= 7 else { return }
            difference = row.difference
        }
    }

    @ViewBuilder private var delta: some View {
        if let difference {
            let minutes = Int((difference / 60).rounded())
            Text(minutes == 0 ? "与近 28 天均值持平" : "较近 28 天均值 \(minutes > 0 ? "+" : "")\(minutes) 分")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct SleepRequest: Hashable {
    let day: Date
    let revision: Int
}

struct SleepDetailView: View {
    let date: Date
    let data: ReviewData
    @Environment(\.calendar) private var calendar
    @State private var selected: Date?
    @State private var selectedSpan: DateInterval?
    @State private var sheet: Panel?

    private enum Panel: String, Identifiable {
        case calendar = "睡眠月历" // 按起床日选夜
        case segments = "整晚时段" // 查看分期和空缺
        case sources = "记录来源" // 查看重叠取舍
        case correction = "修正本晚记录" // 仅在本机修改
        case goals = "睡眠目标与日程" // 起床日目标、调休与累计缺口
        case share = "分享睡眠报告" // 筛选隐私信息并预览
        case naps = "午睡管理与补记" // 查看并确认午睡
        var id: Self { self }
    }

    private var day: Date { calendar.startOfDay(for: selected ?? date) }
    private var sleep: SleepDay { data.sleep(on: day, calendar: calendar) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                dateBar
                if let change = data.sleepChanges[day] {
                    Label(change.summary, systemImage: "arrow.triangle.2.circlepath").font(.caption)
                }
                if let night = sleep.night {
                    SleepOverview(night: night, data: data, date: day)
                    SleepNightChart(night: night, data: data, date: day, selected: $selectedSpan) { sheet = .segments }
                        .id(SleepRequest(day: day, revision: data.revision))
                } else if !data.sleepReadFailed && !data.loading && !sourceRows.isEmpty {
                    FGCard {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("睡眠记录有冲突").font(.headline)
                            Text("不同来源对同一时段的判断不一致，暂未计入睡眠。").font(.subheadline)
                            Button("查看冲突来源") { sheet = .sources }
                            Button("修正本晚记录") { sheet = .correction }
                        }
                    }
                } else {
                    empty
                }
                MorningCheckIn(date: day, journal: data.wakingJournal).id(day)
                if sleep.observedNapDuration != nil || !sleep.naps.isEmpty {
                    Button { sheet = .naps } label: {
                        Label(napText, systemImage: "sun.haze")
                    }
                }
            }
            .padding()
        }
        .background(FGSatinBackdrop())
        .navigationTitle("睡眠")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            NavigationLink("对比") { SleepComparisonView(date: day, data: data) }
            Menu {
                Button("整晚时段") { sheet = .segments }
                Button("修正本晚记录") { sheet = .correction }
                Button("午睡管理与补记") { sheet = .naps }
                Button("睡眠目标与日程") { sheet = .goals }
                Button("分享睡眠报告") { sheet = .share }
                Button("记录来源") { sheet = .sources }
            } label: {
                Image(systemName: "ellipsis.circle").accessibilityLabel("更多睡眠信息")
            }
        }
        .refreshable { await data.refresh(around: day, calendar: calendar, force: true) }
        .onChange(of: SleepRequest(day: day, revision: data.revision)) { selectedSpan = nil }
        .task(id: day) { await data.refresh(around: day, calendar: calendar) }
        .sheet(item: $sheet) { panel in
            switch panel {
            case .correction: SleepCorrection(date: day, data: data, selected: selectedSpan)
            case .goals: SleepGoals(date: day, data: data)
            default:
                FGSheetContainer(title: panel.rawValue) {
                    panelContent(panel)
                } footer: { EmptyView() }
            }
        }
    }

    private var dateBar: some View {
        VStack(spacing: 8) {
            HStack {
                Button { move(-1) } label: { Image(systemName: "chevron.left") }.accessibilityLabel("前一天")
                Spacer()
                Button { sheet = .calendar } label: { Label(day.sleepDate, systemImage: "calendar") }
                Spacer()
                Button { move(1) } label: { Image(systemName: "chevron.right") }
                    .disabled(calendar.isDateInToday(day)).accessibilityLabel("后一天")
            }
            .font(.headline).frame(minHeight: 44)
            HStack {
                if !calendar.isDate(day, inSameDayAs: date) {
                    Button("回到原进入日") { selected = date }
                }
                if !calendar.isDateInToday(day) { Button("回到昨晚") { selected = Date() } }
            }.font(.caption)
        }.frame(maxWidth: .infinity)
    }

    private func move(_ days: Int) {
        selected = calendar.date(byAdding: .day, value: days, to: day)
    }

    private var sourceRows: [SleepResolution] {
        data.sleepIndex.sourceRows(on: day, calendar: calendar)
    }

    private var napText: String {
        if let duration = sleep.observedNapDuration {
            return "午睡 \(DurationFormat.text(duration)) · 全天 \(DurationFormat.text(sleep.totalDuration))"
        }
        return sleep.naps.contains { $0.status == .pending } ? "午睡待确认" : "查看午睡修正"
    }

    private var empty: some View {
        FGCard {
            VStack(alignment: .leading, spacing: 10) {
                Text(data.sleepReadFailed ? "睡眠读取失败" : "暂无当晚睡眠记录").font(.headline)
                if data.loading {
                    ProgressView()
                } else {
                    Text("请在苹果健康中核对该日期的记录和好状态的睡眠读取权限。")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Button(data.canRequestHealthAccess ? "检查苹果健康权限" : "重新读取") {
                        Task {
                            if data.canRequestHealthAccess { await data.authorize(calendar: calendar) }
                            else { await data.refresh(around: day, calendar: calendar, force: true) }
                        }
                    }.disabled(!data.canReadHealth)
                    Button("手动补记") { sheet = .correction }
                    if let error = data.authorizationError { Text(error).font(.caption) }
                }
            }
        }
    }

    @ViewBuilder private func panelContent(_ panel: Panel) -> some View {
        switch panel {
        case .calendar:
            SleepCalendar(date: day, data: data) { selected = $0; sheet = nil }
        case .segments:
            if let night = sleep.night {
                let rows = night.summary.samples.map { DateInterval(start: $0.start, end: $0.end) }
                ForEach((rows + night.gaps).sorted(), id: \.self) { span in
                    let phase = night.summary.samples.first { $0.start == span.start }?.phase.sleepLabel
                    Button {
                        selectedSpan = span
                        sheet = nil
                    } label: {
                        LabeledContent(phase ?? "记录空缺", value: span.sleepRange + " · " + DurationFormat.text(span.duration))
                    }
                }
            } else { Text("暂无夜间时段") }
        case .sources:
            let rows = sourceRows
            if !rows.isEmpty {
                ForEach(rows, id: \.interval) { row in
                    VStack(alignment: .leading) {
                        Text(row.interval.sleepRange + " · " + row.reason.explanation)
                        Text(row.records.map { "\($0.source) · \($0.phase.sleepLabel)" }.joined(separator: " / "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if rows.contains(where: { $0.reason == .uncertain }) {
                    Button("修正记录或选择首选来源") { sheet = .correction }
                }
            } else { Text("暂无主睡眠来源") }
        case .naps:
            NapAnalysis(date: day, data: data)
        case .goals, .correction:
            EmptyView()
        case .share:
            SleepReportView(date: day, data: data)

        }
    }
}

private extension SleepResolution.Reason {
    var explanation: String {
        switch self {
        case .corrected: "本人修正"
        case .single: "单一来源"
        case .preferred: "优先采用指定来源"
        case .device: "优先采用手表实测分期"
        case .detailed: "采用具体分期"
        case .duplicate: "重叠只计一次"
        case .unstaged: "分期不一致，仅计睡着"
        case .uncertain: "记录冲突，保留未知"
        }
    }
}

extension WakingFeeling {
    var label: String {
        switch self {
        case .refreshed: "精神饱满"
        case .rested: "还不错"
        case .neutral: "一般"
        case .tired: "有点累"
        case .exhausted: "很疲惫"
        }
    }
}

private extension WakingContext {
    var label: String {
        switch self {
        case .dreams: "多梦"
        case .wokeUp: "半夜醒来"
        case .troubleSleeping: "入睡困难"
        case .troubleWaking: "起床困难"
        case .unwell: "身体不适"
        case .alcohol: "睡前饮酒"
        case .coffee: "睡前咖啡"
        }
    }
}

private struct MorningCheckIn: View {
    let date: Date
    let journal: WakingJournal
    @Environment(\.calendar) private var calendar
    @State private var entry: WakingEntry?
    @State private var editing = false
    @State private var errorText: String?
    @State private var ready = false

    var body: some View {
        Group {
            if ready {
                FGCard(padding: 15) {
                    VStack(alignment: .leading, spacing: 10) {
                        if case .answered(let feeling, let tags) = entry {
                            HStack {
                                Text("晨起 · " + feeling.label).font(.headline)
                                Spacer()
                                Button(editing ? "完成" : "修改") { editing.toggle() }
                            }
                            if editing {
                                choices(tags)
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 95))]) {
                                    ForEach(WakingContext.allCases, id: \.self) { tag in
                                        Button {
                                            var updated = tags
                                            if !updated.insert(tag).inserted { updated.remove(tag) }
                                            save(.answered(feeling, updated))
                                        } label: {
                                            Label(tag.label, systemImage: tags.contains(tag) ? "checkmark.circle.fill" : "circle")
                                        }
                                    }
                                }
                                Button("删除自评", role: .destructive) { save(nil); editing = false }
                            } else if !tags.isEmpty {
                                Text(WakingContext.allCases.filter(tags.contains).map(\.label).joined(separator: " · "))
                            }
                        } else if editing || (entry == nil && calendar.isDateInToday(date)) {
                            HStack {
                                Text("醒来感觉怎么样？").font(.headline)
                                Spacer()
                                Button("跳过") { save(.skipped); editing = false }
                            }
                            choices([])
                        } else {
                            Button("补记晨起感受") { editing = true }
                        }
                    }.font(.subheadline)
                }
            }
            if let errorText {
                Text(errorText).foregroundStyle(.secondary)
                if !ready { Button("重新读取", action: load) }
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        do {
            entry = try journal.entry(on: date)
            ready = true
            errorText = nil
        } catch {
            Diagnostics.failure("晨起记录读取失败", batch: UUID(), error: error)
            errorText = "晨起记录读取失败"
        }
    }

    private func choices(_ tags: Set<WakingContext>) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 48))]) {
            ForEach(WakingFeeling.allCases, id: \.self) { feeling in
                Button { save(.answered(feeling, tags)); editing = true } label: {
                    Text(feeling.label).font(.caption).frame(minHeight: 44)
                }
            }
        }
    }

    private func save(_ next: WakingEntry?) {
        do { try journal.save(next, on: date); entry = next; errorText = nil }
        catch {
            Diagnostics.failure("晨起记录保存失败", batch: UUID(), error: error)
            errorText = "晨起记录未保存，请重试"
        }
    }
}
#endif
