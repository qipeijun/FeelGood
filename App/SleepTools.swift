#if os(iOS)
import SwiftUI
import FeelingJournal

/// 本机睡眠修正 Sheet：所有修改仅保存在本机，不改写苹果健康，支持实时预览与一键撤销。
struct SleepCorrection: View {
    let date: Date
    let data: ReviewData
    @Environment(\.calendar) private var calendar
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
        } catch {
            message = "修正未保存，请检查时间并重试"
        }
    }

    var body: some View {
        FGSheetContainer(title: "修正本晚记录", preventDismiss: dirty) {
            fields
        } footer: {
            FGSheetPrimaryButton(title: "保存修正", icon: "checkmark", isDisabled: preview == nil) {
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
        VStack(alignment: .leading, spacing: 16) {
            // 仅本机提示条
            HStack(spacing: 8) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(FGTheme.feelingGreen)
                Text("仅保存在本机，不改写苹果健康原始记录")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(FGTheme.inkSecondary)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(FGRecess(cornerRadius: 13))

            // 修正类型 3×2 网格选择
            VStack(alignment: .leading, spacing: 8) {
                Text("修正方式")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(FGTheme.inkTertiary)

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(SleepEdits.Action.allCases, id: \.self) { item in
                        let selected = action == item
                        Button {
                            withAnimation(reduceMotion ? nil : FGMotion.snappy) { action = item }
                        } label: {
                            Text(item.rawValue)
                                .font(.system(size: 12.5, weight: selected ? .semibold : .medium))
                                .foregroundStyle(selected ? FGTheme.onBrand : FGTheme.inkSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                                .frame(maxWidth: .infinity, minHeight: 38)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(selected ? FGTheme.brand : FGTheme.recessFill)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(selected ? Color.clear : FGTheme.hairline, lineWidth: 0.5)
                                )
                        }
                        .buttonStyle(FGPressButtonStyle(scale: 0.96))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }

                if action == .merge || action == .split {
                    Text("选中两段之间的间隔。合并保留其中的清醒和空缺，拆分会扣除选中时段。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(FGTheme.inkTertiary)
                }
            }

            // 起止时间组
            VStack(spacing: 0) {
                DatePicker("开始时间", selection: $start, in: ...Date())
                    .font(.system(size: 14, weight: .medium))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                Rectangle().fill(FGTheme.hairline).frame(height: 0.5).padding(.leading, 16)
                DatePicker("结束时间", selection: $end, in: ...Date())
                    .font(.system(size: 14, weight: .medium))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
            }
            .background(FGRecess(cornerRadius: 16))

            // 实时变更预览 / 提示
            if let preview {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(FGTheme.feelingGreen)
                    Text(preview)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(FGTheme.brand)
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(FGTheme.feelingGreen.opacity(0.10))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(FGTheme.feelingGreen.opacity(0.22), lineWidth: 0.5)
                )
            } else if !previewHint.isEmpty && message.isEmpty {
                Text(previewHint)
                    .font(.system(size: 12))
                    .foregroundStyle(FGTheme.inkSecondary)
                    .padding(.horizontal, 4)
            }

            if !message.isEmpty {
                HStack(spacing: 7) {
                    Image(systemName: message.hasPrefix("已保存") ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .font(.system(size: 12.5))
                        .foregroundStyle(message.hasPrefix("已保存") ? FGTheme.feelingGreen : FGTheme.feelingAmber)
                    Text(message)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(FGTheme.brand)
                }
                .padding(.horizontal, 4)
            }

            Rectangle().fill(FGTheme.hairline).frame(height: 0.5)

            // 首选来源
            HStack {
                Text("全部日期首选来源")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(FGTheme.brand)
                Spacer()
                Picker("全部日期首选来源", selection: Binding(get: { edits.preferredSource }, set: { value in
                    save { $0.preferredSource = value }
                })) {
                    Text("自动选择").tag(String?.none)
                    ForEach(sources, id: \.self) { Text($0).tag(Optional($0)) }
                }
                .labelsHidden()
                .tint(FGTheme.inkSecondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(FGRecess(cornerRadius: 14))

            // 已保存修正列表
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("已保存的本机修正")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(FGTheme.brand)
                    Spacer()
                    Text("撤销后按原始记录重算")
                        .font(.system(size: 11))
                        .foregroundStyle(FGTheme.inkTertiary)
                }

                if edits.items.isEmpty {
                    Text("当前没有本机修正记录")
                        .font(.system(size: 12.5))
                        .foregroundStyle(FGTheme.inkTertiary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(FGRecess(cornerRadius: 14))
                } else {
                    let reversed = Array(edits.items.reversed())
                    VStack(spacing: 0) {
                        ForEach(Array(reversed.enumerated()), id: \.element.id) { idx, item in
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        SemanticBadge(text: item.action.rawValue, tint: FGTheme.brand, isEmphasized: true)
                                        Text(item.interval.end.sleepDate)
                                            .font(.system(size: 12.5, weight: .medium))
                                            .foregroundStyle(FGTheme.brand)
                                    }
                                    Text(item.interval.sleepRange)
                                        .font(.system(size: 12))
                                        .foregroundStyle(FGTheme.inkSecondary)
                                        .monospacedDigit()
                                }
                                Spacer(minLength: 8)
                                Button {
                                    save { $0.items.removeAll { $0.id == item.id } }
                                } label: {
                                    Text("撤销")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(FGTheme.feelingCoral)
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 6)
                                        .background(Capsule().fill(FGTheme.feelingCoral.opacity(0.11)))
                                }
                                .buttonStyle(FGPressButtonStyle(scale: 0.94))
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)

                            if idx < reversed.count - 1 {
                                Rectangle().fill(FGTheme.hairline).frame(height: 0.5).padding(.leading, 14)
                            }
                        }
                    }
                    .background(FGRecess(cornerRadius: 15))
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

/// 睡眠目标与日程 Sheet：工作日/休息日分设、单日调休例外与 7/14/28 天夜间缺口统计。
struct SleepGoals: View {
    let date: Date
    let data: ReviewData
    @Environment(\.calendar) private var calendar
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var plan = SleepSchedule.Plan()
    @State private var exception: Bool?
    @State private var message = ""
    private var schedule: SleepSchedule { data.preferences.schedule }

    var body: some View {
        let dirty = plan != schedule.plan(date) || exception != schedule.exceptions[date]
        FGSheetContainer(title: "睡眠目标与日程", preventDismiss: dirty) {
            fields
        } footer: {
            FGSheetPrimaryButton(title: "保存日程", icon: "checkmark") {
                do {
                    try data.updateSleep(calendar: calendar) { value in
                        if plan != value.schedule.plan(date) { value.schedule.plans[date] = plan }
                        value.schedule.exceptions[date] = exception
                    }
                    message = "已保存"
                } catch {
                    message = "保存失败，请重试"
                }
            }
        }
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(date.sleepDate + " 起生效")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(FGTheme.brand)
                Text("按起床日选择工作日，其余为休息日。每项目标都可单独关闭，支持无目标日。")
                    .font(.system(size: 12))
                    .foregroundStyle(FGTheme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // 7 日圆形工作日选择器
            HStack(spacing: 6) {
                ForEach(1...7, id: \.self) { i in
                    let isWork = plan.workdays.contains(i)
                    Button {
                        withAnimation(reduceMotion ? nil : FGMotion.snappy) {
                            if isWork { plan.workdays.remove(i) } else { plan.workdays.insert(i) }
                        }
                    } label: {
                        Text(calendar.veryShortWeekdaySymbols[i - 1])
                            .font(.system(size: 13.5, weight: isWork ? .bold : .medium))
                            .foregroundStyle(isWork ? FGTheme.onBrand : FGTheme.inkSecondary)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .background(Circle().fill(isWork ? FGTheme.brand : FGTheme.recessFill))
                            .overlay(Circle().strokeBorder(isWork ? Color.clear : FGTheme.hairline, lineWidth: 0.5))
                    }
                    .buttonStyle(FGPressButtonStyle(scale: 0.92))
                    .accessibilityLabel("星期\(calendar.veryShortWeekdaySymbols[i - 1])，\(isWork ? "工作日" : "休息日")")
                    .accessibilityAddTraits(isWork ? .isSelected : [])
                }
            }

            // 工作日 & 休息日目标配置卡
            VStack(spacing: 10) {
                goalDisclosure(title: "工作日目标", summary: duration(plan.work), goal: $plan.work)
                goalDisclosure(title: "休息日目标", summary: duration(plan.rest), goal: $plan.rest)
            }

            // 单日调休例外
            VStack(alignment: .leading, spacing: 7) {
                Text("仅 \(date.sleepDate) 当天调休")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(FGTheme.inkTertiary)
                FGSegmentedControl(
                    items: [Bool?.none, Optional(true), Optional(false)],
                    selection: $exception,
                    title: { item in
                        switch item {
                        case nil: "按常规"
                        case true: "工作日"
                        case false: "休息日"
                        }
                    },
                    compact: true
                )
            }

            if !message.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: message == "已保存" ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .font(.system(size: 12.5))
                        .foregroundStyle(message == "已保存" ? FGTheme.feelingGreen : FGTheme.feelingAmber)
                    Text(message)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(FGTheme.brand)
                }
            }

            Rectangle().fill(FGTheme.hairline).frame(height: 0.5)

            // 夜间缺口统计
            shortfallSection
        }
        .onAppear {
            plan = schedule.plan(date)
            exception = schedule.exceptions[date]
        }
    }

    private func goalDisclosure(title: String, summary: String, goal: Binding<SleepSchedule.Goal>) -> some View {
        DisclosureGroup {
            VStack(spacing: 0) {
                Rectangle().fill(FGTheme.hairline).frame(height: 0.5).padding(.bottom, 8)
                GoalFields(goal: goal)
            }
        } label: {
            HStack {
                Text(title)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(FGTheme.brand)
                Spacer()
                Text(summary)
                    .font(.system(size: 12.5))
                    .foregroundStyle(FGTheme.inkSecondary)
                    .monospacedDigit()
            }
        }
        .tint(FGTheme.inkTertiary)
        .padding(.horizontal, 15)
        .padding(.vertical, 12)
        .background(FGRecess(cornerRadius: 15))
    }

    private var shortfallSection: some View {
        let today = schedule.goal(date, calendar: calendar)
        let origin = schedule.isWork(date, calendar: calendar) ? "工作日" : "休息日"
        let periods: [SleepPeriod] = [.week7, .fortnight, .month28]
        let month = SleepTrend(index: data.sleepIndex, schedule: schedule, ending: date, period: .month28, calendar: calendar)

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("已保存目标 · 夜间缺口")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(FGTheme.brand)
                Spacer()
                SemanticBadge(text: (schedule.exceptions[date] == nil ? "常规" : "调休") + origin)
            }

            Text("当天目标：\(duration(today))")
                .font(.system(size: 13))
                .foregroundStyle(FGTheme.inkSecondary)

            if today.duration != nil, data.sleep(on: date, calendar: calendar).night?.gaps.isEmpty != true {
                Text("当晚记录不全，暂不计算缺口。")
                    .font(.system(size: 12))
                    .foregroundStyle(FGTheme.feelingAmber)
            }

            VStack(spacing: 0) {
                ForEach(Array(periods.enumerated()), id: \.element) { idx, period in
                    let report = SleepTrend(index: data.sleepIndex, schedule: schedule, ending: date, period: period, calendar: calendar)
                    let count = report.days.compactMap(\.gap).count
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(period.rawValue)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(FGTheme.brand)
                            Text("有效 \(count) 晚")
                                .font(.system(size: 11))
                                .foregroundStyle(FGTheme.inkTertiary)
                        }
                        Spacer()
                        if count == 0 {
                            Text("暂无可比记录")
                                .font(.system(size: 12.5))
                                .foregroundStyle(FGTheme.inkTertiary)
                        } else {
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(FGCompactFormat.duration(report.shortfall))
                                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                    .foregroundStyle(FGTheme.brand)
                                Text("连续不足 \(report.streak) 晚")
                                    .font(.system(size: 11))
                                    .foregroundStyle(report.streak > 0 ? FGTheme.feelingAmber : FGTheme.inkTertiary)
                            }
                        }
                    }
                    .monospacedDigit()
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)

                    if idx < periods.count - 1 {
                        Rectangle().fill(FGTheme.hairline).frame(height: 0.5).padding(.leading, 14)
                    }
                }
            }
            .background(FGRecess(cornerRadius: 15))

            Text("仅累计有目标、记录完整的主睡眠差额。午睡单列，无需照数补睡。")
                .font(.system(size: 11.5))
                .foregroundStyle(FGTheme.inkTertiary)

            ForEach([true, false], id: \.self) { work in
                let days = month.days.filter { $0.work == work }
                let valid = days.compactMap(\.night).filter { $0.gaps.isEmpty }
                let gaps = days.compactMap(\.gap)
                let label = work ? "工作日" : "休息日"
                if !gaps.isEmpty || valid.count >= 7 {
                    VStack(alignment: .leading, spacing: 5) {
                        if !gaps.isEmpty {
                            HStack {
                                Text("\(label) · 近 28 天有效 \(gaps.count) 晚")
                                    .foregroundStyle(FGTheme.inkSecondary)
                                Spacer()
                                Text("均缺 " + FGCompactFormat.duration(gaps.reduce(0, +) / Double(gaps.count)))
                                    .fontWeight(.semibold)
                                    .foregroundStyle(FGTheme.brand)
                            }
                            .font(.system(size: 12.5))
                            .monospacedDigit()
                        }
                        if valid.count >= 7 {
                            let typical = valid.map(\.duration).sorted()[valid.count / 2]
                            Text("\(label)近 28 天有 \(valid.count) 晚完整记录，调整时长时可参考中位值 \(DurationFormat.text(typical))。")
                                .font(.system(size: 11.5))
                                .foregroundStyle(FGTheme.inkTertiary)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(FGRecess(cornerRadius: 13))
                }
            }

            if !schedule.plans.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("历史日程生效记录")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(FGTheme.inkTertiary)
                    ForEach(schedule.plans.keys.sorted(by: >), id: \.self) { day in
                        let saved = schedule.plan(day)
                        Text(day.formatted(date: .numeric, time: .omitted) + " 起 · 工作日 " + duration(saved.work) + " / 休息日 " + duration(saved.rest))
                            .font(.system(size: 11.5))
                            .foregroundStyle(FGTheme.inkSecondary)
                            .monospacedDigit()
                    }
                }
            }
        }
    }

    private func duration(_ goal: SleepSchedule.Goal) -> String {
        goal.duration.map { DurationFormat.text(Double($0 * 60)) } ?? "无时长目标"
    }
}

private struct GoalFields: View {
    @Binding var goal: SleepSchedule.Goal

    var body: some View {
        VStack(spacing: 10) {
            minutes("睡眠时长", $goal.duration, initial: 480, range: 15...1440)
            Rectangle().fill(FGTheme.hairline).frame(height: 0.5)
            clock("入睡目标", $goal.bedtime, initial: 1380)
            Rectangle().fill(FGTheme.hairline).frame(height: 0.5)
            clock("起床目标", $goal.wake, initial: 420)
            Rectangle().fill(FGTheme.hairline).frame(height: 0.5)
            minutes("相邻两晚作息偏差上限", $goal.regularity, initial: 30, range: 15...720)
        }
        .font(.system(size: 13.5))
    }

    private func enabled(_ item: Binding<Int?>, _ initial: Int) -> Binding<Bool> {
        Binding(get: { item.wrappedValue != nil }, set: { item.wrappedValue = $0 ? initial : nil })
    }

    @ViewBuilder private func minutes(_ title: String, _ item: Binding<Int?>, initial: Int, range: ClosedRange<Int>) -> some View {
        VStack(spacing: 6) {
            Toggle(title, isOn: enabled(item, initial))
                .tint(FGTheme.feelingGreen)
            if let value = Binding(item) {
                Stepper(value: value, in: range, step: 15) {
                    Text(DurationFormat.text(Double(value.wrappedValue * 60)))
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(FGTheme.brand)
                        .monospacedDigit()
                }
            }
        }
    }

    @ViewBuilder private func clock(_ title: String, _ item: Binding<Int?>, initial: Int) -> some View {
        VStack(spacing: 6) {
            Toggle(title, isOn: enabled(item, initial))
                .tint(FGTheme.feelingGreen)
            if let value = Binding(item) {
                let calendar = Calendar.current
                DatePicker(title, selection: Binding(get: {
                    calendar.date(bySettingHour: value.wrappedValue / 60, minute: value.wrappedValue % 60, second: 0, of: Date()) ?? Date()
                }, set: { value.wrappedValue = SleepSchedule.minute($0, calendar) }), displayedComponents: .hourAndMinute)
                    .font(.system(size: 13.5))
            }
        }
    }
}
#endif
