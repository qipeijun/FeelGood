#if os(iOS)
import SwiftUI
import FeelingJournal

struct SleepCorrection: View {
    let date: Date
    let data: ReviewData
    @Environment(\.calendar) private var calendar
    @State private var start: Date
    @State private var end: Date
    @State private var action = SleepEdits.Action.awake
    @State private var message = ""
    @State private var preview: String?
    @State private var previewHint = ""
    @State private var dirty = false

    init(date: Date, data: ReviewData, selected: DateInterval?) {
        self.date = date
        self.data = data
        let interval = selected ?? data.sleep(on: date, calendar: .current).mainInterval
        let wake = min(Date(), date.addingTimeInterval(7 * 3600))
        _start = State(initialValue: interval?.start ?? wake.addingTimeInterval(-28800))
        _end = State(initialValue: interval?.end ?? wake)
        _action = State(initialValue: interval == nil ? .sleep : selected == nil ? .adjust : .awake)
    }

    private var sleep: SleepDay { data.sleep(on: date, calendar: calendar) }
    private var edits: SleepEdits { data.preferences.edits }
    private var sources: [String] { Set(data.health.sleep.map(\.source) + [edits.preferredSource].compactMap { $0 }).sorted() }

    private func save(_ change: (inout SleepEdits) throws -> Void) {
        do {
            let before = sleep
            let count = edits.items.count
            try data.updateSleep(calendar: calendar) { try change(&$0.edits) }
            if data.preferences.edits.items.count > count { dirty = false }
            preview = nil
            message = before == sleep ? "已保存" : "已保存 · " + SleepReview.Change(previous: before, current: sleep).summary
        } catch { message = "修正未保存，请检查时间并重试" }
    }

    var body: some View {
        FGSheetContainer(title: "修正本晚记录", preventDismiss: dirty) {
            fields
        } footer: {
            FGSheetPrimaryButton(title: "保存修正", isDisabled: preview == nil) {
                let original = sleep.mainInterval
                save {
                    try $0.add(action, start: start, end: end, original: original)
                }
            }
        }
        .onChange(of: start) { edited() }
        .onChange(of: end) { edited() }
        .onChange(of: action) { edited() }
    }

    private func edited() {
        dirty = true
        message = ""
        preview = nil
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("仅保存在本机，不改写苹果健康", systemImage: "lock")
            Picker("操作", selection: $action) {
                ForEach(SleepEdits.Action.allCases, id: \.self) { Text($0.rawValue) }
            }
            if action == .merge || action == .split {
                Text("选中两段之间的间隔。合并保留其中的清醒和空缺，拆分会扣除选中时段。").font(.caption)
            }
            DatePicker("开始", selection: $start, in: ...Date())
            DatePicker("结束", selection: $end, in: ...Date())
            if let preview { Text(preview).monospacedDigit() }
            else if !previewHint.isEmpty && message.isEmpty { Text(previewHint).font(.caption) }
            if !message.isEmpty { Text(message).font(.caption) }
            Divider()
            Picker("全部日期首选来源", selection: Binding(get: { edits.preferredSource }, set: { value in
                save { $0.preferredSource = value }
            })) {
                Text("自动选择").tag(String?.none)
                ForEach(sources, id: \.self) { Text($0).tag(Optional($0)) }
            }
            Text("撤销后按当前可读的原始记录重算。").font(.caption).foregroundStyle(.secondary)
            ForEach(edits.items.reversed()) { item in
                LabeledContent(item.action.rawValue + " · " + item.interval.end.sleepDate + "\n" + item.interval.sleepRange) {
                    Button("撤销") { save { $0.items.removeAll { $0.id == item.id } } }
                }
            }
        }
        .task(id: "\(start.timeIntervalSince1970)/\(end.timeIntervalSince1970)/\(action.rawValue)/\(data.revision)") {
            preview = nil
            previewHint = ""
            var next = edits
            guard (try? next.add(action, start: start, end: end, original: sleep.mainInterval)) != nil else {
                previewHint = "请选择有效时段，最长 24 小时。调整起止须与原主睡眠有交集。"
                return
            }
            guard next != edits else {
                previewHint = "与已保存记录一致"
                return
            }
            let samples = data.health.sleep
            let naps = data.naps
            let calendar = calendar
            let date = date
            let after = await Task.detached { [next] in
                SleepReview(samples: samples, naps: naps, calendar: calendar, edits: next).day(date, calendar: calendar)
            }.value
            guard !Task.isCancelled else { return }
            let change = SleepReview.Change(previous: sleep, current: after)
            preview = date.sleepDate + " · " + (sleep == after ? "当日时长不变" : change.summary)
        }
    }
}

struct SleepGoals: View {
    let date: Date
    let data: ReviewData
    @Environment(\.calendar) private var calendar
    @State private var plan = SleepSchedule.Plan()
    @State private var exception: Bool?
    @State private var message = ""
    private var schedule: SleepSchedule { data.preferences.schedule }

    var body: some View {
        let dirty = plan != schedule.plan(date) || exception != schedule.exceptions[date]
        FGSheetContainer(title: "睡眠目标与日程", preventDismiss: dirty) {
            fields
        } footer: {
            FGSheetPrimaryButton(title: "保存日程") {
                do {
                    try data.updateSleep(calendar: calendar) { value in
                        if plan != value.schedule.plan(date) { value.schedule.plans[date] = plan }
                        value.schedule.exceptions[date] = exception
                    }
                    message = "已保存"
                } catch { message = "保存失败，请重试" }
            }
        }
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(date.sleepDate + " 起生效，至下一次目标调整").font(.headline)
            Text("按起床日选择工作日，其余为休息日。每项目标都可以关闭。").font(.caption)
            HStack {
                ForEach(1...7, id: \.self) { i in
                    Button(calendar.veryShortWeekdaySymbols[i-1]) {
                        if plan.workdays.contains(i) { plan.workdays.remove(i) } else { plan.workdays.insert(i) }
                    }.buttonStyle(.bordered).tint(plan.workdays.contains(i) ? FGTheme.brand : .secondary)
                }
            }
            DisclosureGroup("工作日目标") { GoalFields(goal: $plan.work) }
            DisclosureGroup("休息日目标") { GoalFields(goal: $plan.rest) }
            Picker("仅当天调休", selection: $exception) {
                Text("按常规").tag(Bool?.none)
                Text("工作日").tag(Optional(true))
                Text("休息日").tag(Optional(false))
            }
            if !message.isEmpty { Text(message) }
            Divider()
            Text("已保存目标 · 夜间缺口").font(.headline)
            let today = schedule.goal(date, calendar: calendar)
            let origin = schedule.isWork(date, calendar: calendar) ? "工作日" : "休息日"
            Text((schedule.exceptions[date] == nil ? "常规" : "调休") + origin + " · " + duration(today))
            if today.duration != nil, data.sleep(on: date, calendar: calendar).night?.gaps.isEmpty != true {
                Text("当晚记录不全，暂不计算缺口。").font(.caption)
            }
            ForEach([SleepPeriod.week7, .fortnight, .month28], id: \.self) { period in
                let report = SleepTrend(index: data.sleepIndex, schedule: schedule, ending: date, period: period, calendar: calendar)
                let count = report.days.compactMap(\.gap).count
                LabeledContent(period.rawValue + " · 有效 \(count) 晚",
                               value: count == 0 ? "暂无可比记录" : "\(DurationFormat.text(report.shortfall)) · 连续不足 \(report.streak) 晚")
            }
            Text("仅累计有目标、记录完整的主睡眠差额。午睡单列，无需照数补睡。").font(.caption)
            let month = SleepTrend(index: data.sleepIndex, schedule: schedule, ending: date, period: .month28, calendar: calendar)
            ForEach([true, false], id: \.self) { work in
                let days = month.days.filter { $0.work == work }
                let valid = days.compactMap(\.night).filter { $0.gaps.isEmpty }
                let gaps = days.compactMap(\.gap)
                let label = work ? "工作日" : "休息日"
                if !gaps.isEmpty {
                    LabeledContent(label + " · 近 28 天有效 \(gaps.count) 晚",
                                   value: "平均缺口 " + DurationFormat.text(gaps.reduce(0,+) / Double(gaps.count)))
                }
                if valid.count >= 7 {
                    let typical = valid.map(\.duration).sorted()[valid.count / 2]
                    Text(label + "近 28 天有 \(valid.count) 晚完整记录，调整时长时可参考中间值 " + DurationFormat.text(typical) + "。").font(.caption)
                }
            }
            ForEach(schedule.plans.keys.sorted(by: >), id: \.self) { day in
                let saved = schedule.plan(day)
                Text(day.formatted(date: .numeric, time: .omitted) + " 起 · 工作日 " + duration(saved.work) + " / 休息日 " + duration(saved.rest)).font(.caption)
            }
        }
        .onAppear { plan = schedule.plan(date); exception = schedule.exceptions[date] }
    }

    private func duration(_ goal: SleepSchedule.Goal) -> String {
        goal.duration.map { DurationFormat.text(Double($0 * 60)) } ?? "无时长目标"
    }
}

private struct GoalFields: View {
    @Binding var goal: SleepSchedule.Goal
    var body: some View {
        minutes("睡眠时长", $goal.duration, initial: 480, range: 15...1440)
        clock("入睡", $goal.bedtime, initial: 1380)
        clock("起床", $goal.wake, initial: 420)
        minutes("相邻两晚作息偏差上限", $goal.regularity, initial: 30, range: 15...720)
    }

    private func enabled(_ item: Binding<Int?>, _ initial: Int) -> Binding<Bool> {
        Binding(get: { item.wrappedValue != nil }, set: { item.wrappedValue = $0 ? initial : nil })
    }

    @ViewBuilder private func minutes(_ title: String, _ item: Binding<Int?>, initial: Int, range: ClosedRange<Int>) -> some View {
        Toggle(title, isOn: enabled(item, initial))
        if let value = Binding(item) {
            Stepper(DurationFormat.text(Double(value.wrappedValue * 60)), value: value, in: range, step: 15)
        }
    }

    @ViewBuilder private func clock(_ title: String, _ item: Binding<Int?>, initial: Int) -> some View {
        Toggle(title, isOn: enabled(item, initial))
        if let value = Binding(item) {
            let calendar = Calendar.current
            DatePicker(title, selection: Binding(get: {
                calendar.date(bySettingHour: value.wrappedValue / 60, minute: value.wrappedValue % 60, second: 0, of: Date()) ?? Date()
            }, set: { value.wrappedValue = SleepSchedule.minute($0, calendar) }), displayedComponents: .hourAndMinute)
        }
    }
}
#endif
