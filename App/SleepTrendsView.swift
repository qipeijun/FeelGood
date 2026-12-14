#if os(iOS)
import SwiftUI
import FeelingJournal

/// 可选身体指标（呼吸频率/血氧/手腕温度）离散实测点图，绝不对未采样时段伪连线。
struct VitalDots: View {
    let points: [SleepVitalPoint]
    let range: DateInterval
    var highlight: DateInterval? = nil

    var body: some View {
        let values = points.map(\.value)
        let low = values.min()
        let high = values.max()

        ZStack {
            Canvas { context, size in
                guard range.duration > 0, size.width > 0, size.height > 0 else { return }
                let padTop: CGFloat = 6
                let padBottom: CGFloat = 6
                let plotHeight = max(1, size.height - padTop - padBottom)

                var guides = Path()
                guides.move(to: CGPoint(x: 0, y: padTop))
                guides.addLine(to: CGPoint(x: size.width, y: padTop))
                guides.move(to: CGPoint(x: 0, y: size.height - padBottom))
                guides.addLine(to: CGPoint(x: size.width, y: size.height - padBottom))
                context.stroke(guides, with: .color(FGTheme.hairline), lineWidth: 0.5)

                guard let low, let high else { return }
                for point in points {
                    let x = point.date.timeIntervalSince(range.start) / range.duration * size.width
                    guard x >= -4, x <= size.width + 4 else { continue }
                    let ratio = high == low ? 0.5 : (high - point.value) / (high - low)
                    let y = padTop + ratio * plotHeight
                    let inSpan = highlight.map { $0.start <= point.date && point.date < $0.end } ?? true
                    let accented = highlight != nil && inSpan
                    let alpha: Double = inSpan ? 1.0 : 0.24
                    let r: CGFloat = accented ? 3.5 : 2.8

                    if accented {
                        let halo = Path(ellipseIn: CGRect(x: x - 6, y: y - 6, width: 12, height: 12))
                        context.fill(halo, with: .color(FGTheme.brand.opacity(0.16)))
                    }
                    let dot = Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
                    context.fill(dot, with: .color(FGTheme.brand.opacity(alpha)))
                }
            }
            .clipped()

            if let low, let high {
                VStack {
                    HStack {
                        Spacer()
                        Text(decimal(high))
                    }
                    Spacer()
                    HStack {
                        Spacer()
                        Text(decimal(low))
                    }
                }
                .font(.system(size: 9.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(FGTheme.inkTertiary)
                .padding(.vertical, 2)
                .allowsHitTesting(false)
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
                HStack(spacing: 8) {
                    Text("均值 \(decimal(stats.mean)) \(series.metric.unit)")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(FGTheme.brand)
                    Text("范围 \(decimal(stats.min))–\(decimal(stats.max))")
                        .font(.system(size: 12))
                        .foregroundStyle(FGTheme.inkSecondary)
                    Spacer()
                    SemanticBadge(text: "\(stats.count) 次实测")
                }
                .monospacedDigit()

                if series.metric == .temperature {
                    let history = (1...28).compactMap { offset in
                        calendar.date(byAdding: .day, value: -offset, to: date).flatMap { data.sleep(on: $0, calendar: calendar).mainInterval }
                    }
                    if let delta = series.deviation(in: night.interval, history: history) {
                        Text("较此前 28 天同源夜均值 \(delta > 0 ? "+" : "")\(decimal(delta)) ℃")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(FGTheme.inkSecondary)
                            .monospacedDigit()
                    } else {
                        Text("需同一来源和此前 28 天至少 7 晚实测，才显示偏移。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(FGTheme.inkTertiary)
                    }
                }

                DisclosureGroup {
                    VStack(spacing: 0) {
                        let samples = series.samples(in: night.interval)
                        ForEach(Array(samples.enumerated()), id: \.element.id) { idx, point in
                            HStack {
                                Text(point.date.sleepTime)
                                    .fontWeight(.medium)
                                    .foregroundStyle(FGTheme.brand)
                                Text(point.sourceName)
                                    .foregroundStyle(FGTheme.inkTertiary)
                                    .lineLimit(1)
                                Spacer()
                                Text(decimal(point.value) + " " + series.metric.unit)
                                    .fontWeight(.semibold)
                                    .foregroundStyle(FGTheme.brand)
                            }
                            .font(.system(size: 11.5))
                            .monospacedDigit()
                            .padding(.vertical, 7)

                            if idx < samples.count - 1 {
                                Rectangle().fill(FGTheme.hairline).frame(height: 0.5)
                            }
                        }
                    }
                    .padding(.top, 4)
                } label: {
                    Text("查看 \(stats.count) 次实测明细 · 未采样不连线")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(FGTheme.inkSecondary)
                }
                .tint(FGTheme.inkTertiary)
            } else {
                Text("当晚暂无可读测量，可检查苹果健康中的记录及权限。")
                    .font(.system(size: 12))
                    .foregroundStyle(FGTheme.inkSecondary)
            }
        }
    }
}

struct SleepTrendsView: View {
    let date: Date
    let data: ReviewData
    @Environment(\.calendar) private var calendar
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var group = Grouping.stages
    @State private var period = SleepPeriod.month28
    @State private var filter: Bool?
    @State private var metric = Metric.sleep
    @ScaledMetric private var slotHeight = 64.0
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
        default: return FGCompactFormat.duration(number)
        }
    }

    var body: some View {
        FGCard(padding: 18) {
            VStack(alignment: .leading, spacing: 13) {
                FGSegmentedControl(
                    items: Grouping.allCases,
                    selection: $group,
                    title: \.rawValue
                )

                HStack(spacing: 8) {
                    Menu {
                        ForEach(group.metrics, id: \.self) { option in
                            Button {
                                metric = option
                            } label: {
                                if metric == option { Label(option.rawValue, systemImage: "checkmark") }
                                else { Text(option.rawValue) }
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(metric.rawValue)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(FGTheme.brand)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(FGTheme.inkTertiary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(FGRecess(cornerRadius: 11))
                    }

                    Menu {
                        ForEach(SleepPeriod.allCases, id: \.self) { option in
                            Button {
                                period = option
                            } label: {
                                if period == option { Label(option.rawValue, systemImage: "checkmark") }
                                else { Text(option.rawValue) }
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(period.rawValue)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(FGTheme.brand)
                                .monospacedDigit()
                            Image(systemName: "chevron.down")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(FGTheme.inkTertiary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(FGRecess(cornerRadius: 11))
                    }

                    Spacer(minLength: 0)
                }

                FGSegmentedControl(
                    items: [Bool?.none, Optional(true), Optional(false)],
                    selection: $filter,
                    title: { item in
                        switch item {
                        case nil: "全部"
                        case true: "工作日"
                        case false: "休息日"
                        }
                    },
                    compact: true
                )

                if busy {
                    FGSkeletonBlock(cornerRadius: 14).frame(height: 168)
                } else if failed {
                    HStack(spacing: 10) {
                        Text("趋势记录读取失败")
                            .font(.system(size: 13))
                            .foregroundStyle(FGTheme.feelingAmber)
                        Spacer()
                        Button {
                            retry += 1
                        } label: {
                            Text("重试")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(FGTheme.onBrand)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(Capsule().fill(FGTheme.brand))
                        }
                        .buttonStyle(FGPressButtonStyle(scale: 0.95))
                    }
                    .padding(14)
                    .background(FGRecess(cornerRadius: 14))
                } else {
                    chart
                }

                Text(metric.hint)
                    .font(.system(size: 11.5))
                    .foregroundStyle(FGTheme.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .sensoryFeedback(.selection, trigger: selected)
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

        HStack(spacing: 8) {
            Text("截至 \(date.sleepDate)")
                .font(.system(size: 11.5))
                .foregroundStyle(FGTheme.inkTertiary)
                .monospacedDigit()
            Spacer()
            SemanticBadge(text: "有效 \(numbers.count) / \(days.count) 晚")
        }

        if numbers.isEmpty && metric == .sleep && days.contains(where: { $0.night != nil }) {
            VStack(alignment: .leading, spacing: 10) {
                Text("该范围内的夜晚都有记录空缺，暂不计算均值。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(FGTheme.inkSecondary)
                VStack(spacing: 0) {
                    let items = days.reversed().filter { $0.night != nil }
                    ForEach(Array(items.enumerated()), id: \.element.id) { idx, day in
                        NavigationLink { SleepDetailView(date: day.id, data: data) } label: {
                            HStack {
                                Text(day.id.sleepDate)
                                    .foregroundStyle(FGTheme.brand)
                                Spacer()
                                Text(description(day))
                                    .foregroundStyle(FGTheme.inkSecondary)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(FGTheme.inkTertiary)
                            }
                            .font(.system(size: 12.5))
                            .monospacedDigit()
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                        }
                        if idx < items.count - 1 {
                            Rectangle().fill(FGTheme.hairline).frame(height: 0.5).padding(.leading, 12)
                        }
                    }
                }
                .background(FGRecess(cornerRadius: 13))
            }
        } else if numbers.isEmpty {
            Text(metric.vital == nil ? "该范围暂无可用记录" : "暂无可读实测，请核对苹果健康记录和权限")
                .font(.system(size: 13))
                .foregroundStyle(FGTheme.inkSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(FGRecess(cornerRadius: 13))
        } else {
            if metric == .morning {
                VStack(spacing: 0) {
                    let activeAnswers = WakingFeeling.allCases.filter { answer in
                        days.contains { feelings[$0.id] == answer }
                    }
                    ForEach(Array(activeAnswers.enumerated()), id: \.element) { idx, answer in
                        let count = days.filter { feelings[$0.id] == answer }.count
                        HStack(spacing: 10) {
                            FGMoodGlyph(feeling: answer.moodGlyph)
                                .frame(width: 18, height: 18)
                                .accessibilityHidden(true)
                            Text(answer.label)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(FGTheme.brand)
                            Spacer()
                            Text("\(count) 晚")
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .foregroundStyle(FGTheme.brand)
                                .monospacedDigit()
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        if idx < activeAnswers.count - 1 {
                            Rectangle().fill(FGTheme.hairline).frame(height: 0.5).padding(.leading, 40)
                        }
                    }
                }
                .background(FGRecess(cornerRadius: 13))
            } else {
                let sum = numbers.reduce(0, +)
                VStack(alignment: .leading, spacing: 4) {
                    Text(metric == .gap ? "累计" : "平均")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(FGTheme.inkTertiary)
                    Text(metric == .gap ? formatted(sum) : formatted(sum / Double(numbers.count)))
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .tracking(-0.6)
                        .foregroundStyle(FGTheme.brand)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    comparison
                }
            }

            // ADR-0002 固定高度读数槽
            VStack(alignment: .leading, spacing: 4) {
                if let bucket, let day = days.first(where: { $0.id == bucket.trace }) {
                    HStack(spacing: 8) {
                        NavigationLink { SleepDetailView(date: day.id, data: data) } label: {
                            HStack(spacing: 5) {
                                Text(day.id.sleepDate)
                                    .fontWeight(.semibold)
                                    .foregroundStyle(FGTheme.brand)
                                Text("·")
                                    .foregroundStyle(FGTheme.inkTertiary)
                                Text(description(day))
                                    .foregroundStyle(FGTheme.inkSecondary)
                                Text("看当晚")
                                    .fontWeight(.semibold)
                                    .foregroundStyle(FGTheme.brand)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundStyle(FGTheme.brand)
                            }
                            .lineLimit(1)
                            .minimumScaleFactor(0.84)
                        }
                        Spacer(minLength: 4)
                        Button {
                            withAnimation(reduceMotion ? nil : FGMotion.snappy) { selected = nil }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(FGTheme.inkSecondary)
                                .frame(width: 22, height: 22)
                                .background(Circle().fill(FGTheme.recessFill))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("清除选点")
                    }

                    if period == .quarter90 || period == .quarter || period == .year {
                        let unit = period == .year ? "月" : "周"
                        if let mean = bucket.mean, let low = bucket.values.min(), let high = bucket.values.max() {
                            Text(metric == .morning
                                 ? "本\(unit)回答 \(bucket.values.count) 晚"
                                 : "\(unit)均 \(formatted(mean)) · \(formatted(low))–\(formatted(high)) · \(bucket.values.count) 晚")
                                .foregroundStyle(FGTheme.inkSecondary)
                        }
                    }

                    if group == .schedule { target(day) }
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: "hand.point.up.left")
                            .font(.system(size: 11))
                            .foregroundStyle(FGTheme.inkTertiary)
                        Text("轻点或横拖查看" + (period == .year ? "每月" : period == .quarter90 || period == .quarter ? "每周" : "单晚") + "记录")
                            .foregroundStyle(FGTheme.inkSecondary)
                    }
                    .frame(maxHeight: .infinity, alignment: .center)
                }
            }
            .font(.system(size: 11.5))
            .monospacedDigit()
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .frame(height: group == .schedule ? slotHeight * 1.65 : slotHeight, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(bucket != nil ? FGTheme.pillFill : FGTheme.recessFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(bucket != nil ? FGTheme.hairlineStrong : FGTheme.hairline, lineWidth: 0.5)
            )

            bars(buckets, values: numbers)

            if period == .quarter || period == .year || period == .quarter90 {
                DisclosureGroup {
                    VStack(spacing: 0) {
                        let list = Array(days.reversed())
                        ForEach(Array(list.enumerated()), id: \.element.id) { idx, day in
                            NavigationLink { SleepDetailView(date: day.id, data: data) } label: {
                                HStack {
                                    Text(day.id.sleepDate)
                                        .foregroundStyle(FGTheme.brand)
                                    Spacer()
                                    Text(description(day))
                                        .foregroundStyle(FGTheme.inkSecondary)
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(FGTheme.inkTertiary)
                                }
                                .font(.system(size: 12.5))
                                .monospacedDigit()
                                .padding(.vertical, 9)
                            }
                            if idx < list.count - 1 {
                                Rectangle().fill(FGTheme.hairline).frame(height: 0.5)
                            }
                        }
                    }
                    .padding(.top, 4)
                } label: {
                    Text("逐晚查看（\(days.count) 晚）")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(FGTheme.inkSecondary)
                }
                .tint(FGTheme.inkTertiary)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(FGRecess(cornerRadius: 13))
            }
        }
    }

    private func description(_ row: SleepTrend.Day) -> String {
        if metric == .morning { return feelings[row.id]?.label ?? "未回答" }
        if metric == .sleep, let night = row.night, night.durationForAverage == nil {
            return "已记录 " + FGCompactFormat.duration(night.duration) + " · 有空缺"
        }
        if metric == .gap && row.goal.duration == nil { return "未设目标" }
        return value(row).map(formatted) ?? "缺测"
    }

    private func bars(_ days: [SleepTrend.Bucket], values: [Double]) -> some View {
        let low = min(0, values.min() ?? 0)
        let high = max(0, values.max() ?? 0)
        let chartH: CGFloat = 86
        let scale = (chartH - 6) / max(high - low, 0.01)

        return ZStack(alignment: .bottom) {
            VStack {
                Rectangle().fill(FGTheme.hairline).frame(height: 0.5)
                Spacer()
                Rectangle().fill(FGTheme.hairline).frame(height: 0.5)
                Spacer()
                Rectangle().fill(FGTheme.hairline).frame(height: 0.5)
            }
            .frame(height: chartH)

            HStack(alignment: .top, spacing: days.count > 60 ? 1 : 3) {
                ForEach(days) { row in
                    let n = row.mean
                    let isSelected = row.id == selected
                    let dimmed = selected != nil && !isSelected

                    Group {
                        if let n {
                            Capsule()
                                .fill(isSelected ? FGTheme.brand : FGTheme.barMid.opacity(dimmed ? 0.35 : 0.88))
                                .frame(height: max(3, abs(n) * scale))
                                .offset(y: (high - max(n, 0)) * scale)
                        } else {
                            // 缺测留空：仅在底部留极细 2pt 标记，绝不归零
                            Capsule()
                                .fill(FGTheme.hairlineStrong.opacity(dimmed ? 0.35 : 0.8))
                                .frame(height: 2)
                                .offset(y: chartH - 4)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(row.id.sleepDate + " " + (n.map(formatted) ?? "缺测"))
                }
            }
            .frame(height: chartH, alignment: .top)
            .overlay {
                TrendScrubOverlay(selection: $selected) { point, proxy in
                    guard !days.isEmpty else { return nil }
                    let index = Int(point.x / max(1, proxy.size.width) * CGFloat(days.count))
                    return days[max(0, min(index, days.count - 1))].id
                }
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private func target(_ row: SleepTrend.Day) -> some View {
        let exception = data.preferences.schedule.exceptions[row.id] != nil
        let origin = (exception ? "调休" : "常规") + (row.work ? "工作日" : "休息日")
        Text(origin + (row.goal.duration.map { " · 目标 " + FGCompactFormat.duration(Double($0 * 60)) } ?? " · 无时长目标"))
            .foregroundStyle(FGTheme.inkSecondary)
        if let interval = row.sleep.mainInterval {
            Text("实际作息 " + interval.sleepRange)
                .foregroundStyle(FGTheme.inkTertiary)
        }
        if let limit = row.goal.regularity, let shift = row.shift {
            Text("波动 \(shift) 分 · " + (shift <= limit ? "在设定范围内" : "超过 \(limit) 分目标"))
                .foregroundStyle(shift <= limit ? FGTheme.feelingGreen : FGTheme.feelingAmber)
        }
    }

    @ViewBuilder private var comparison: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach([7, 28], id: \.self) { length in
                let prior = baseline.suffix(length).filter { filter == nil || $0.work == filter }.compactMap(value)
                if let low = prior.min(), let high = prior.max(), prior.count >= (length == 7 ? 3 : 7) {
                    let mean = prior.reduce(0, +) / Double(prior.count)
                    Text("此前 \(length) 天（\(prior.count) 晚）· 均 \(formatted(mean)) · \(formatted(low))–\(formatted(high))")
                        .font(.system(size: 11.5))
                        .foregroundStyle(FGTheme.inkSecondary)
                        .monospacedDigit()
                }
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
