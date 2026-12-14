#if os(iOS)
import SwiftUI
import FeelingJournal

struct VitalDots: View {
    let points: [SleepVitalPoint]
    let range: DateInterval

    var body: some View {
        Canvas { context, size in
            let values = points.map(\.value)
            guard let low = values.min(), let high = values.max() else { return }
            for point in points {
                let x = point.date.timeIntervalSince(range.start) / range.duration * size.width
                let ratio = high == low ? 0.5 : (high - point.value) / (high - low)
                let y = ratio * (size.height - 8) + 4
                context.fill(Path(ellipseIn: CGRect(x: x - 3, y: y - 3, width: 6, height: 6)), with: .color(FGTheme.brand))
            }
        }
    }
}

private func decimal(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(1)))
}

struct VitalSummary: View {
    let series: SleepVitals
    let night: SleepNight
    let data: ReviewData
    let date: Date
    @Environment(\.calendar) private var calendar

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let stats = series.statistics(in: night.interval) {
                Text("均值 \(decimal(stats.mean)) · 范围 \(decimal(stats.min))–\(decimal(stats.max)) \(series.metric.unit)")
                if series.metric == .temperature {
                    let history = (1...28).compactMap { offset in
                        calendar.date(byAdding: .day, value: -offset, to: date).flatMap { data.sleep(on: $0, calendar: calendar).mainInterval }
                    }
                    if let delta = series.deviation(in: night.interval, history: history) {
                        Text("较此前 28 天同源夜均值 \(delta > 0 ? "+" : "")\(decimal(delta)) ℃")
                    } else { Text("需同一来源和此前 28 天至少 7 晚实测，才显示偏移。") }
                }
                DisclosureGroup("\(stats.count) 次实测 · 未采样时段不连线") {
                    ForEach(series.samples(in: night.interval)) { point in
                        LabeledContent(point.date.sleepTime + " · " + point.sourceName, value: decimal(point.value) + series.metric.unit)
                    }
                }
            } else { Text("当晚暂无可读测量，可检查苹果健康中的记录及权限。") }
        }.font(.caption)
    }
}

struct SleepTrendsView: View {
    let date: Date
    let data: ReviewData
    @Environment(\.calendar) private var calendar
    @State private var group = Grouping.stages
    @State private var period = SleepPeriod.month28
    @State private var filter: Bool?
    @State private var metric = Metric.sleep
    @ScaledMetric private var slotHeight = 68.0
    @State private var rows = [SleepTrend.Day]()
    @State private var baseline = [SleepTrend.Day]()
    @State private var feelings = [Date: WakingFeeling]()
    @State private var measures = [Date: Double]()
    @State private var selected: Date?
    @State private var busy = false
    @State private var failed = false
    @State private var retry = 0

    private enum Grouping: String, CaseIterable {
        case stages = "分期分析" // 睡眠结构和连续性
        case measurements = "夜间指标" // 夜间的设备实测
        case schedule = "睡眠缺口" // 目标与个人作息

        var metrics: [Metric] {
            switch self {
            case .stages: [.sleep, .deep, .core, .rem, .awake, .longest, .nap]
            case .measurements: [.heart, .hrv, .respiration, .oxygen, .temperature]
            case .schedule: [.gap, .shift, .bedtime, .rise, .onset, .wake, .morning]
            }
        }
    }

    private enum Metric: String, CaseIterable {
        case sleep = "主睡眠" // 夜间实睡
        case deep = "深睡" // 已记录深度睡眠
        case core = "核心" // 已记录核心睡眠
        case rem = "快速眼动" // 已记录 REM
        case awake = "清醒" // 有明确记录的清醒
        case longest = "最长连续睡眠" // 以清醒或空缺分界
        case nap = "午睡" // 已纳入全天的午睡
        case heart = "心率" // 夜间实测均值
        case hrv = "HRV" // SDNN 均值
        case respiration = "呼吸频率" // 次/分
        case oxygen = "血氧" // 实测百分比
        case temperature = "手腕温度" // 腕温实测均值
        case gap = "目标缺口" // 主睡眠相对目标缺少的时长
        case shift = "作息波动" // 相邻入睡和起床时间变动较大值
        case bedtime = "实际入睡" // 当地中午切开跨午夜时刻
        case rise = "实际起床" // 相对当地零点的时间
        case onset = "入睡偏移" // 相对入睡目标，正为晚
        case wake = "起床偏移" // 相对起床目标，正为晚
        case morning = "晨起感受" // 本人回答，保留原标签

        var vital: SleepVital? {
            switch self {
            case .respiration: .respiration
            case .oxygen: .oxygen
            case .temperature: .temperature
            default: nil
            }
        }

        var hint: String {
            switch self {
            case .sleep: "均值只统计记录无空缺的夜晚。缺测夜可点开查看已记录的时段。"
            case .gap: "按当天目标计算，午睡不抵消。没有目标或记录不全的夜晚不参与。"
            case .shift: "相邻两晚入睡、起床时间变化中较大的一个。记录断开时不跨天比较。"
            case .bedtime, .rise: "按当地时刻比较，入睡时间以中午为分界，跨午夜连续统计。"
            case .onset, .wake: "与当天目标比较，正值为晚，负值为早。"
            case .heart, .hrv: "按夜统计实测均值。HRV 使用 SDNN，稀疏采样不能代表整晚变化。"
            case .temperature: "腕温只反映测量时的皮肤温度。个人偏移见单晚记录。"
            case .oxygen, .respiration: "按夜统计实测均值。间歇采样不能推断两次测量之间的变化。"
            case .morning: "只统计本人填写的回答，未填写与跳过不参与。"
            default: "缺测留空。分期来自设备估计，未分期的时段只计入实睡。"
            }
        }
    }

    private var visible: [SleepTrend.Day] { rows.filter { filter == nil || $0.work == filter } }

    private func value(_ row: SleepTrend.Day) -> Double? {
        switch metric {
        case .sleep: return row.night?.durationForAverage
        case .nap: return row.sleep.observedNapDuration
        case .longest: return row.night?.longestSleep.duration
        case .gap: return row.gap
        case .shift: return row.shift.map(Double.init)
        case .bedtime: return row.sleep.mainInterval.map { Double(SleepSchedule.clockDifference(SleepSchedule.minute($0.start, calendar), 0)) }
        case .rise: return row.sleep.mainInterval.map { Double(SleepSchedule.minute($0.end, calendar)) }
        case .onset: return row.onsetOffset.map(Double.init)
        case .wake: return row.wakeOffset.map(Double.init)
        case .morning: return feelings[row.id] == nil ? nil : 1
        case .deep, .core, .rem, .awake:
            let phase: SleepPhase = metric == .deep ? .deep : metric == .core ? .core : metric == .rem ? .rem : .awake
            guard let runs = row.night?.runs(for: phase), !runs.isEmpty else { return nil }
            return runs.reduce(0) { $0 + $1.duration }
        default: return measures[row.id]
        }
    }

    private func formatted(_ number: Double) -> String {
        if let vital = metric.vital { return decimal(number) + " " + vital.unit }
        switch metric {
        case .heart, .hrv: return decimal(number) + (metric == .heart ? " 次/分" : " ms")
        case .bedtime, .rise:
            let minute = (Int(number.rounded()) + 1440) % 1440
            return String(format: "%02d:%02d", minute / 60, minute % 60)
        case .shift, .onset, .wake: return "\(Int(number.rounded())) 分"
        case .morning: return "\(Int(number)) 晚"
        default: return DurationFormat.text(number)
        }
    }

    var body: some View {
        FGCard(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                Picker("分析", selection: $group) {
                    ForEach(Grouping.allCases, id: \.self) { Text($0.rawValue) }
                }.pickerStyle(.segmented)
                HStack {
                    Picker("指标", selection: $metric) {
                        ForEach(group.metrics, id: \.self) { Text($0.rawValue) }
                    }
                    Spacer()
                    Picker("周期", selection: $period) {
                        ForEach(SleepPeriod.allCases, id: \.self) { Text($0.rawValue) }
                    }
                }
                Picker("日程", selection: $filter) {
                    Text("全部").tag(Bool?.none)
                    Text("工作日").tag(Optional(true))
                    Text("休息日").tag(Optional(false))
                }.pickerStyle(.segmented)
                if busy { ProgressView() }
                else if failed { Button("读取失败，重试") { retry += 1 } }
                else { chart }
                Text(metric.hint).foregroundStyle(.secondary).font(.caption)
            }
        }
        .onChange(of: group) { metric = group.metrics[0] }
        .onChange(of: data.preferences.schedule) { retry += 1 }
        .onChange(of: filter) { selected = nil }
        .task(id: "\(date)/\(period.rawValue)/\(metric.rawValue)/\(data.revision)/\(retry)") { await refresh() }
    }

    @ViewBuilder private var chart: some View {
        let days = visible
        let numbers = days.compactMap(value)
        let buckets = SleepTrend.buckets(days, period: period, calendar: calendar, value: value)
        let bucket = buckets.first { $0.id == selected }
        Text("截至 \(date.sleepDate) · 有效 \(numbers.count) / \(days.count) 晚").font(.caption)

        if numbers.isEmpty && metric == .sleep && days.contains(where: { $0.night != nil }) {
            Text("该范围内的夜晚都有记录空缺，暂不计算均值。")
            ForEach(days.reversed().filter { $0.night != nil }) { day in
                NavigationLink { SleepDetailView(date: day.id, data: data) } label: {
                    LabeledContent(day.id.sleepDate, value: description(day))
                }
            }
        } else if numbers.isEmpty {
            Text(metric.vital == nil ? "该范围暂无可用记录" : "暂无可读实测，请核对苹果健康记录和权限")
        } else {
            if metric == .morning {
                ForEach(WakingFeeling.allCases, id: \.self) { answer in
                    let count = days.filter { feelings[$0.id] == answer }.count
                    if count > 0 { LabeledContent(answer.label, value: "\(count) 晚") }
                }
            } else {
                let sum = numbers.reduce(0,+)
                Text(metric == .gap ? "累计 " + formatted(sum) : "平均 " + formatted(sum / Double(numbers.count))).font(.headline)
                comparison
            }
            VStack(alignment: .leading, spacing: 5) {
                if let bucket, let day = days.first(where: { $0.id == bucket.trace }) {
                    HStack {
                        NavigationLink { SleepDetailView(date: day.id, data: data) } label: {
                            Text(day.id.sleepDate + " · " + description(day) + " · 看当晚 ›")
                        }
                        Spacer()
                        Button { selected = nil } label: { Image(systemName: "xmark.circle") }.accessibilityLabel("清除选点")
                    }
                    if period == .quarter90 || period == .quarter || period == .year {
                        let unit = period == .year ? "月" : "周"
                        if let mean = bucket.mean, let low = bucket.values.min(), let high = bucket.values.max() {
                            Text(metric == .morning ? "本\(unit)回答 \(bucket.values.count) 晚" :
                                 "\(unit)均 \(formatted(mean)) · \(formatted(low))–\(formatted(high)) · \(bucket.values.count) 晚")
                        }
                    }
                    if group == .schedule { target(day) }
                } else {
                    Text("轻点或横拖查看" + (period == .year ? "每月" : period == .quarter90 || period == .quarter ? "每周" : "单晚") + "记录")
                }
            }.font(.caption).frame(height: group == .schedule ? slotHeight * 1.8 : slotHeight, alignment: .topLeading)
            bars(buckets, values: numbers)
            if period == .quarter || period == .year || period == .quarter90 {
                DisclosureGroup("逐晚查看") {
                    ForEach(days.reversed()) { day in
                        NavigationLink { SleepDetailView(date: day.id, data: data) } label: {
                            LabeledContent(day.id.sleepDate, value: description(day))
                        }
                    }
                }
            }
        }
    }

    private func description(_ row: SleepTrend.Day) -> String {
        if metric == .morning { return feelings[row.id]?.label ?? "未回答" }
        if metric == .sleep, let night = row.night, night.durationForAverage == nil {
            return "已记录 " + DurationFormat.text(night.duration) + " · 有空缺"
        }
        if metric == .gap && row.goal.duration == nil { return "未设目标" }
        return value(row).map(formatted) ?? "缺测"
    }

    private func bars(_ days: [SleepTrend.Bucket], values: [Double]) -> some View {
        let low = min(0, values.min() ?? 0)
        let high = max(0, values.max() ?? 0)
        let scale = 76 / max(high - low, 0.01)
        return HStack(alignment: .top, spacing: days.count > 90 ? 0 : 1) {
            ForEach(days) { row in
                let n = row.mean
                Capsule().fill(row.id == selected ? FGTheme.brand : FGTheme.brand.opacity(0.45))
                    .frame(height: n.map { max(2, abs($0) * scale) } ?? 0)
                    .offset(y: (high - max(n ?? 0, 0)) * scale)
                    .accessibilityLabel(row.id.sleepDate + " " + (n.map(formatted) ?? "缺测"))
            }
        }
        .frame(height: 80, alignment: .top)
        .overlay {
            TrendScrubOverlay(selection: $selected) { point, proxy in
                let index = Int(point.x / max(1, proxy.size.width) * CGFloat(days.count))
                return days[max(0, min(index, days.count - 1))].id
            }
        }
    }

    @ViewBuilder private func target(_ row: SleepTrend.Day) -> some View {
        let exception = data.preferences.schedule.exceptions[row.id] != nil
        let origin = (exception ? "调休" : "常规") + (row.work ? "工作日" : "休息日")
        Text(origin + (row.goal.duration.map { " · 目标 " + DurationFormat.text(Double($0 * 60)) } ?? " · 无时长目标"))
        if let interval = row.sleep.mainInterval {
            Text("实际作息 " + interval.sleepRange)
        }
        if let limit = row.goal.regularity, let shift = row.shift {
            Text("波动 \(shift) 分 · " + (shift <= limit ? "在设定范围内" : "超过 \(limit) 分目标"))
        }
    }

    @ViewBuilder private var comparison: some View {
        ForEach([7, 28], id: \.self) { length in
            let prior = baseline.suffix(length).filter { filter == nil || $0.work == filter }.compactMap(value)
            if let low = prior.min(), let high = prior.max(), prior.count >= (length == 7 ? 3 : 7) {
                let mean = prior.reduce(0,+) / Double(prior.count)
                Text("此前 \(length) 天 · \(prior.count) 晚均值 \(formatted(mean)) · \(formatted(low))–\(formatted(high))").font(.caption)
            }
        }
    }

    private func refresh() async {
        busy = true
        failed = false
        selected = nil
        let index = data.sleepIndex
        let schedule = data.preferences.schedule
        let calendar = calendar
        let date = date
        let period = period
        let (report, prior) = await Task.detached {
            let yesterday = calendar.date(byAdding: .day, value: -1, to: date) ?? date
            return (SleepTrend(index: index, schedule: schedule, ending: date, period: period, calendar: calendar),
                    SleepTrend(index: index, schedule: schedule, ending: yesterday, period: .month28, calendar: calendar))
        }.value
        guard !Task.isCancelled else { return }
        rows = report.days
        baseline = prior.days
        let all = baseline.filter { $0.id < (rows.first?.id ?? date) } + rows
        measures = [:]
        do {
            if metric == .morning { feelings = try data.wakingJournal.feelings(on: rows.map(\.id)) }
            let nights = all.compactMap(\.night)
            if let first = nights.first, let last = nights.last {
                let range = DateInterval(start: first.interval.start, end: last.interval.end)
                if let vital = metric.vital {
                    let series = try await data.vital(vital, range: range)
                    guard !Task.isCancelled else { return }
                    for row in all {
                        if let span = row.sleep.mainInterval { measures[row.id] = series.statistics(in: span)?.mean }
                    }
                } else if metric == .heart || metric == .hrv {
                    let key: HealthMetric = metric == .heart ? .heartRate : .hrv
                    let raw = await data.rawSleepReadings(range)
                    guard !Task.isCancelled else { return }
                    failed = raw.failed.contains(key)
                    var cursor = raw.overnight[...]
                    for row in all {
                        guard let span = row.sleep.mainInterval else { continue }
                        cursor = cursor.drop { $0.date < span.start }
                        let points = cursor.prefix { $0.date < span.end }.filter { $0.metric == key }
                        if !points.isEmpty { measures[row.id] = points.reduce(0) { $0 + $1.value } / Double(points.count) }
                    }
                }
            }
        } catch { if !Task.isCancelled { failed = true } }
        if !Task.isCancelled { busy = false }
    }
}
#endif
