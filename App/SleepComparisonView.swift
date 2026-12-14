#if os(iOS)
import SwiftUI
import FeelingJournal

/// 睡眠月历选择器：用实条/斜纹/空心圆/修改微点直观编码每日睡眠记录状态。
struct SleepCalendar: View {
    let date: Date
    let data: ReviewData
    let pick: (Date) -> Void
    @State private var month: Date?
    @Environment(\.calendar) private var calendar
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var anchor: Date { month ?? date }

    private func move(_ count: Int) {
        withAnimation(reduceMotion ? nil : FGMotion.snappy) {
            month = calendar.date(byAdding: .month, value: count, to: anchor)
        }
    }

    var body: some View {
        let isCurrentMonth = calendar.isDate(anchor, equalTo: Date(), toGranularity: .month)
        let days = SleepHistory(index: data.sleepIndex, calendar: calendar).month(containing: anchor)
        let weekday = calendar.component(.weekday, from: days.first?.date ?? anchor)
        let padding = (weekday - calendar.firstWeekday + 7) % 7
        let now = Date()

        VStack(spacing: 16) {
            // 月份导航条
            HStack {
                Button { move(-1) } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(FGTheme.brand)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(FGTheme.recessFill))
                        .overlay(Circle().strokeBorder(FGTheme.hairline, lineWidth: 0.5))
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .buttonStyle(FGPressButtonStyle(scale: 0.90))
                .accessibilityLabel("上个月")

                Spacer()

                Text(anchor.formatted(.dateTime.year().month()))
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundStyle(FGTheme.brand)
                    .monospacedDigit()

                Spacer()

                Button { move(1) } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isCurrentMonth ? FGTheme.inkTertiary.opacity(0.4) : FGTheme.brand)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(FGTheme.recessFill))
                        .overlay(Circle().strokeBorder(FGTheme.hairline, lineWidth: 0.5))
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .buttonStyle(FGPressButtonStyle(scale: 0.90))
                .disabled(isCurrentMonth)
                .accessibilityLabel("下个月")
            }

            // 星期列与日期格
            VStack(spacing: 8) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                    ForEach(0..<7, id: \.self) { i in
                        Text(calendar.veryShortWeekdaySymbols[(calendar.firstWeekday - 1 + i) % 7])
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(FGTheme.inkTertiary)
                            .frame(height: 18)
                    }
                    ForEach(0..<padding, id: \.self) { _ in
                        Color.clear.frame(height: 1)
                    }
                    ForEach(days, id: \.date) { item in
                        let selected = calendar.isDate(item.date, inSameDayAs: date)
                        let future = item.date > now
                        let edited = data.sleepIndex.editedDays.contains(item.date)
                        let hasAny = item.duration != nil || item.hasNap

                        Button { pick(item.date) } label: {
                            VStack(spacing: 4) {
                                Text(item.date.formatted(.dateTime.day()))
                                    .font(.system(size: 13, weight: selected || hasAny ? .semibold : .regular))
                                    .monospacedDigit()
                                    .foregroundStyle(
                                        selected ? FGTheme.onBrand :
                                        future ? FGTheme.inkTertiary.opacity(0.45) :
                                        hasAny ? FGTheme.brand : FGTheme.inkSecondary
                                    )

                                dayIndicator(item: item, selected: selected)
                            }
                            .frame(maxWidth: .infinity)
                            .aspectRatio(1, contentMode: .fit)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(selected ? FGTheme.brand : FGTheme.recessFill.opacity(future ? 0.45 : 1))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(selected ? Color.clear : FGTheme.hairline, lineWidth: 0.5)
                            )
                            .overlay(alignment: .topTrailing) {
                                if edited {
                                    Circle()
                                        .fill(selected ? FGTheme.onBrand : FGTheme.feelingGreen)
                                        .frame(width: 4.5, height: 4.5)
                                        .padding(5)
                                }
                            }
                        }
                        .buttonStyle(FGPressButtonStyle(scale: 0.93))
                        .disabled(future)
                        .accessibilityLabel(item.date.sleepDate + " · " + DurationFormat.text(item.duration))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }

            // 矢量图例行
            HStack(spacing: 14) {
                legendItem(label: "有分期") {
                    Capsule().fill(FGTheme.barHigh).frame(width: 14, height: 3)
                }
                legendItem(label: "未分期") {
                    unstagedBar(tint: FGTheme.inkSecondary).frame(width: 14, height: 3)
                }
                legendItem(label: "仅午睡") {
                    Circle().strokeBorder(FGTheme.inkSecondary, lineWidth: 1.2).frame(width: 6, height: 6)
                }
                legendItem(label: "本机修正") {
                    Circle().fill(FGTheme.feelingGreen).frame(width: 5, height: 5)
                }
            }
            .padding(.top, 2)

            Button {
                pick(calendar.startOfDay(for: Date()))
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "moon.stars")
                        .font(.system(size: 13, weight: .semibold))
                    Text("回到昨晚")
                        .font(.system(size: 14, weight: .semibold))
                }
                .foregroundStyle(FGTheme.brand)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(FGRecess(cornerRadius: 14))
            }
            .buttonStyle(FGPressButtonStyle(scale: 0.97))
        }
        .task(id: anchor) { await data.refresh(around: anchor, calendar: calendar) }
    }

    @ViewBuilder
    private func dayIndicator(item: SleepHistory.Day, selected: Bool) -> some View {
        let tint = selected ? FGTheme.onBrand : FGTheme.barHigh
        if item.duration != nil {
            if item.hasStages {
                Capsule()
                    .fill(tint)
                    .frame(width: 15, height: 3)
            } else {
                unstagedBar(tint: selected ? FGTheme.onBrand.opacity(0.85) : FGTheme.inkSecondary)
                    .frame(width: 15, height: 3)
            }
        } else if item.hasNap {
            Circle()
                .strokeBorder(selected ? FGTheme.onBrand : FGTheme.inkSecondary, lineWidth: 1.2)
                .frame(width: 5.5, height: 5.5)
        } else {
            Color.clear.frame(width: 15, height: 3)
        }
    }

    private func unstagedBar(tint: Color) -> some View {
        Canvas { context, size in
            var path = Path()
            path.move(to: CGPoint(x: 0, y: size.height / 2))
            path.addLine(to: CGPoint(x: size.width, y: size.height / 2))
            context.stroke(path, with: .color(tint), style: StrokeStyle(lineWidth: size.height, lineCap: .round, dash: [3, 2.5]))
        }
    }

    private func legendItem<Glyph: View>(label: String, @ViewBuilder glyph: () -> Glyph) -> some View {
        HStack(spacing: 5) {
            glyph()
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(FGTheme.inkTertiary)
        }
    }
}

/// 两晚对比二级页：顶部 A/B 对照切换 + 合并式双晚同步对齐图 + 4 列 Swiss 关键变化表。
struct SleepComparisonView: View {
    let date: Date
    let data: ReviewData
    @Environment(\.calendar) private var calendar
    @State private var target: Date?
    @State private var mean = false
    @State private var choosing = false
    @State private var result: SleepHistory.Comparison?
    @State private var measurements: [Date: NightReadings] = [:]
    @State private var failed = false

    private var other: Date {
        calendar.startOfDay(for: target ?? calendar.date(byAdding: .day, value: -1, to: date) ?? date)
    }

    private var request: SleepRequest {
        SleepRequest(day: mean ? date.addingTimeInterval(1) : other, revision: data.revision)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                headerSelector

                if let result, result.referenceDates.count == (mean ? 28 : 1),
                   mean || result.referenceDates.first == other {
                    if let a = result.currentNight, let b = result.referenceNight {
                        PairChart(a: a, b: b, first: measurements[date], second: measurements[other])
                            .id(request)
                    } else if mean, result.currentNight != nil {
                        meanStageBars(result)
                    } else {
                        missingSideNotice(result)
                    }

                    values(result)
                } else {
                    VStack(spacing: 14) {
                        FGSkeletonBlock(cornerRadius: 24).frame(height: 260)
                        FGSkeletonBlock(cornerRadius: 24).frame(height: 210)
                    }
                }

                if failed {
                    HStack(spacing: 8) {
                        Image(systemName: "info.circle")
                            .font(.system(size: 12))
                            .foregroundStyle(FGTheme.feelingAmber)
                        Text("部分记录读取失败，缺失项未纳入比较")
                            .font(.system(size: 12))
                            .foregroundStyle(FGTheme.inkSecondary)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(FGRecess(cornerRadius: 13))
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .fgSoftScrollEdges()
        .background(FGSatinBackdrop())
        .tint(FGTheme.brand)
        .navigationTitle("两晚对比")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $choosing) {
            FGSheetContainer(title: "选择对比日期", detentStyle: .compact) {
                SleepCalendar(date: other, data: data) {
                    target = $0
                    mean = false
                    choosing = false
                }
            } footer: { EmptyView() }
        }
        .task(id: request) { await load() }
    }

    // MARK: - 顶部 A / B 对照条

    private var headerSelector: some View {
        HStack(spacing: 10) {
            HStack(spacing: 7) {
                Circle()
                    .fill(FGTheme.brand)
                    .frame(width: 7, height: 7)
                VStack(alignment: .leading, spacing: 1) {
                    Text("A · 当前晚")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(FGTheme.inkTertiary)
                    Text(date.sleepDate)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(FGTheme.brand)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(FGRecess(cornerRadius: 14))

            Text("VS")
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                .foregroundStyle(FGTheme.inkTertiary)

            Menu {
                Button {
                    mean = false
                    target = nil
                } label: {
                    if !mean && target == nil { Label("前一晚", systemImage: "checkmark") }
                    else { Text("前一晚") }
                }
                Button {
                    choosing = true
                } label: {
                    Label("从月历选择日期…", systemImage: "calendar")
                }
                Divider()
                Button {
                    mean = true
                } label: {
                    if mean { Label("近 28 天均值", systemImage: "checkmark") }
                    else { Text("近 28 天均值") }
                }
            } label: {
                HStack(spacing: 7) {
                    Circle()
                        .strokeBorder(FGTheme.inkSecondary, lineWidth: 1.4)
                        .frame(width: 7, height: 7)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("B · 对比对象")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(FGTheme.inkTertiary)
                        Text(mean ? "近 28 天均值" : other.sleepDate)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(FGTheme.brand)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    Spacer(minLength: 2)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(FGTheme.inkTertiary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(FGRecess(cornerRadius: 14))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(FGTheme.hairlineStrong, lineWidth: 0.6)
                )
            }
        }
    }

    // MARK: - 选近 28 天均值时的分期时长对照条（不伪造平均单晚时间轴）

    private func meanStageBars(_ comparison: SleepHistory.Comparison) -> some View {
        let stageMetrics: [(SleepHistory.Metric, SleepPhase)] = [
            (.deep, .deep), (.core, .core), (.rem, .rem), (.awake, .awake)
        ]
        let maxDuration = stageMetrics.compactMap { pair -> Double? in
            guard let row = comparison.rows[pair.0] else { return nil }
            return max(row.current ?? 0, row.reference ?? 0)
        }.max() ?? 1

        return FGCard(padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("分期时长对照")
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(FGTheme.brand)
                    Spacer()
                    HStack(spacing: 10) {
                        HStack(spacing: 4) {
                            Circle().fill(FGTheme.brand).frame(width: 6, height: 6)
                            Text("当晚")
                        }
                        HStack(spacing: 4) {
                            Circle().fill(FGTheme.barMid).frame(width: 6, height: 6)
                            Text("近 28 天均")
                        }
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(FGTheme.inkTertiary)
                }

                VStack(spacing: 12) {
                    ForEach(stageMetrics, id: \.0) { metric, phase in
                        if let row = comparison.rows[metric], row.current != nil || row.reference != nil {
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    SleepStageSwatch(phase: phase, size: 8)
                                    Text(metric.label)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(FGTheme.brand)
                                    Spacer()
                                    Text("\(value(row.current, metric)) vs \(value(row.reference, metric))")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(FGTheme.inkSecondary)
                                        .monospacedDigit()
                                }
                                GeometryReader { geo in
                                    let scale = max(1, maxDuration)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Capsule()
                                            .fill(phase.tint)
                                            .frame(width: max(3, geo.size.width * CGFloat((row.current ?? 0) / scale)), height: 5)
                                        Capsule()
                                            .fill(FGTheme.barLow)
                                            .frame(width: max(3, geo.size.width * CGFloat((row.reference ?? 0) / scale)), height: 4)
                                    }
                                }
                                .frame(height: 12)
                            }
                        }
                    }
                }

                Text("近 28 天均值不合成虚拟时间轴，按各阶段有效晚数分别统计。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(FGTheme.inkTertiary)
            }
        }
    }

    private func missingSideNotice(_ comparison: SleepHistory.Comparison) -> some View {
        let missingA = comparison.currentNight == nil
        let missingB = comparison.referenceNight == nil
        let message: String = if missingA && missingB {
            "所选两晚均暂无可对齐的睡眠过程记录。"
        } else if missingA {
            "A 晚暂无完整过程记录，无法绘制同步时间轴。"
        } else {
            "B 晚暂无完整过程记录，已诚实留空缺失一侧。"
        }
        return FGCard(padding: 16) {
            HStack(spacing: 10) {
                Image(systemName: "moon.zzz")
                    .font(.system(size: 15))
                    .foregroundStyle(FGTheme.inkTertiary)
                Text(message)
                    .font(.system(size: 13))
                    .foregroundStyle(FGTheme.inkSecondary)
                Spacer()
            }
        }
    }

    private func load() async {
        result = nil
        measurements = [:]
        failed = false
        let reference: SleepHistory.Reference = mean ? .mean28 : .date(other)
        let history = SleepHistory(index: data.sleepIndex, calendar: calendar)
        let dates = history.referenceDates(for: date, reference: reference)
        let revision = data.revision
        var entries: [Date: WakingEntry] = [:]
        var values: [Date: NightReadings] = [:]
        var incomplete = false
        for key in Set([date] + dates) {
            guard !Task.isCancelled, revision == data.revision else { return }
            if !mean || key == date {
                do { entries[key] = try data.wakingJournal.entry(on: key) }
                catch {
                    Diagnostics.failure("睡眠对比自评读取失败", batch: UUID(), error: error)
                    incomplete = true
                }
            }
            if let reading = await data.nightReadings(on: key, calendar: calendar) {
                incomplete = incomplete || !reading.failed.isEmpty
                values[key] = reading
            }
        }
        guard !Task.isCancelled, revision == data.revision else { return }
        measurements = values
        failed = incomplete
        result = history.compare(date, against: reference, readings: values, entries: entries)
    }

    private func feeling(_ entry: WakingEntry?) -> String {
        if case .answered(let feeling, _) = entry { return feeling.label }
        return "—"
    }

    private func value(_ amount: Double?, _ metric: SleepHistory.Metric) -> String {
        guard let amount else { return "—" }
        return metric.unit == "秒" ? FGCompactFormat.duration(amount) : "\(Int(amount.rounded())) \(metric.unit)"
    }

    // MARK: - 卡 ② 4 列 Swiss 关键变化对照表

    private func values(_ comparison: SleepHistory.Comparison) -> some View {
        FGCard(padding: 18) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("关键变化")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(FGTheme.brand)
                    Spacer()
                    Text(mean ? "A 较 28 天均" : "A 较 B")
                        .font(.system(size: 11.5))
                        .foregroundStyle(FGTheme.inkTertiary)
                }
                .padding(.bottom, 4)

                // 表头
                HStack(spacing: 6) {
                    Text("指标").frame(width: 66, alignment: .leading)
                    Text("A").frame(maxWidth: .infinity, alignment: .leading)
                    Text("差值").frame(width: 66, alignment: .center)
                    Text("B").frame(maxWidth: .infinity, alignment: .trailing)
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(FGTheme.inkTertiary)
                .padding(.bottom, 2)

                Rectangle().fill(FGTheme.hairline).frame(height: 0.5)

                VStack(spacing: 0) {
                    if !mean {
                        comparisonRow(
                            label: "入睡",
                            phase: nil,
                            a: comparison.currentNight?.interval.start.sleepTime ?? "—",
                            delta: "—",
                            deltaTint: FGTheme.inkTertiary,
                            b: comparison.referenceNight?.interval.start.sleepTime ?? "—",
                            footnote: nil
                        )
                        Rectangle().fill(FGTheme.hairline).frame(height: 0.5)
                    }

                    ForEach(Array(SleepHistory.Metric.allCases.enumerated()), id: \.element) { idx, metric in
                        if let row = comparison.rows[metric] {
                            let deltaText: String = {
                                guard let d = row.difference else { return "—" }
                                if abs(d) < (metric.unit == "秒" ? 30 : 0.5) { return "持平" }
                                return (d > 0 ? "+" : "−") + value(abs(d), metric)
                            }()
                            let tint: Color = {
                                guard let d = row.difference else { return FGTheme.inkTertiary }
                                if abs(d) < (metric.unit == "秒" ? 30 : 0.5) { return FGTheme.inkSecondary }
                                switch metric {
                                case .sleep, .deep, .rem, .hrv:
                                    return d > 0 ? FGTheme.feelingGreen : FGTheme.inkSecondary
                                case .awake:
                                    return d < 0 ? FGTheme.feelingGreen : FGTheme.feelingAmber
                                default:
                                    return FGTheme.inkSecondary
                                }
                            }()

                            comparisonRow(
                                label: metric.label,
                                phase: metric.phase,
                                a: value(row.current, metric),
                                delta: deltaText,
                                deltaTint: tint,
                                b: value(row.reference, metric),
                                footnote: mean ? "参考 \(row.referenceCount) 晚" : nil
                            )

                            if idx < SleepHistory.Metric.allCases.count - 1 || !mean {
                                Rectangle().fill(FGTheme.hairline).frame(height: 0.5)
                            }
                        }
                    }

                    if !mean {
                        comparisonRow(
                            label: "晨起",
                            phase: nil,
                            a: feeling(comparison.currentEntry),
                            delta: "—",
                            deltaTint: FGTheme.inkTertiary,
                            b: feeling(comparison.referenceEntry),
                            footnote: nil
                        )
                    }
                }
            }
        }
    }

    private func comparisonRow(
        label: String,
        phase: SleepPhase?,
        a: String,
        delta: String,
        deltaTint: Color,
        b: String,
        footnote: String?
    ) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                HStack(spacing: 5) {
                    if let phase {
                        SleepStageSwatch(phase: phase, size: 7)
                    }
                    Text(label)
                        .foregroundStyle(FGTheme.inkSecondary)
                        .lineLimit(1)
                }
                .frame(width: 66, alignment: .leading)

                Text(a)
                    .fontWeight(.semibold)
                    .foregroundStyle(FGTheme.brand)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Text(delta)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(deltaTint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.76)
                    .frame(width: 66, alignment: .center)

                Text(b)
                    .foregroundStyle(FGTheme.inkSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .font(.system(size: 12.5))
            .monospacedDigit()

            if let footnote {
                Text(footnote)
                    .font(.system(size: 10.5))
                    .foregroundStyle(FGTheme.inkTertiary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(.vertical, 10)
    }
}

private extension SleepHistory.Metric {
    var label: String {
        switch self {
        case .sleep: "实睡"
        case .core: "核心"
        case .deep: "深睡"
        case .rem: "REM"
        case .awake: "已知清醒"
        case .heart: "心率"
        case .hrv: "HRV"
        }
    }

    var phase: SleepPhase? {
        switch self {
        case .core: .core
        case .deep: .deep
        case .rem: .rem
        case .awake: .awake
        default: nil
        }
    }
}

// MARK: - 卡 ① 合并式双晚同步对齐图

private struct PairChart: View {
    let a: SleepNight
    let b: SleepNight
    let first: NightReadings?
    let second: NightReadings?
    @State private var clock = false
    @State private var cursor: Double?
    @State private var metric = HealthMetric.heartRate
    @Environment(\.calendar) private var calendar
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func offset(_ night: SleepNight) -> Double {
        night.offset(of: night.interval.start, alignment: clock ? .clock : .onset, calendar: calendar)
    }

    private func window(_ night: SleepNight) -> DateInterval {
        let left = min(offset(a), offset(b))
        let right = max(offset(a) + a.interval.duration, offset(b) + b.interval.duration)
        return DateInterval(start: night.interval.start.addingTimeInterval(left - offset(night)), duration: max(1, right - left))
    }

    private func description(_ night: SleepNight, _ values: NightReadings?) -> String {
        guard let cursor else { return "—" }
        let range = window(night)
        let time = range.start.addingTimeInterval(cursor * range.duration)
        if night.gaps.contains(where: { $0.start <= time && time < $0.end }) { return "记录空缺" }
        guard let row = night.summary.samples.first(where: { $0.start <= time && time < $0.end }) else { return "—" }
        let points = values?.points(metric, in: DateInterval(start: row.start, end: row.end)) ?? []
        let point = points.min { abs($0.date.timeIntervalSince(time)) < abs($1.date.timeIntervalSince(time)) }
        return row.phase.sleepLabel + " · " + (point.map { "\($0.date.sleepTime) \(Int($0.value.rounded()))" } ?? "无实测")
    }

    var body: some View {
        FGCard(padding: 18) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Text("同步过程对照")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(FGTheme.brand)
                    Spacer()
                    FGSegmentedControl(
                        items: [false, true],
                        selection: $clock,
                        title: { $0 ? "按时钟" : "入睡起点" },
                        fullWidth: false,
                        compact: true
                    )
                }
                .onChange(of: clock) { cursor = nil }

                readoutSlot
                charts

                HStack {
                    HStack(spacing: 12) {
                        HStack(spacing: 5) {
                            Rectangle().fill(FGTheme.brand).frame(width: 12, height: 1.8)
                            Text("A 实线")
                        }
                        HStack(spacing: 5) {
                            Canvas { ctx, sz in
                                var p = Path()
                                p.move(to: CGPoint(x: 0, y: sz.height / 2))
                                p.addLine(to: CGPoint(x: sz.width, y: sz.height / 2))
                                ctx.stroke(p, with: .color(FGTheme.inkSecondary), style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
                            }
                            .frame(width: 12, height: 4)
                            Text("B 虚线")
                        }
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(FGTheme.inkTertiary)

                    Spacer()

                    FGSegmentedControl(
                        items: [HealthMetric.heartRate, .hrv],
                        selection: $metric,
                        title: { $0 == .heartRate ? "心率" : "HRV" },
                        fullWidth: false,
                        compact: true
                    )
                }
            }
        }
        .sensoryFeedback(.selection, trigger: cursor != nil)
    }

    private var readoutSlot: some View {
        let locked = cursor != nil
        return HStack(spacing: 8) {
            if locked {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Circle().fill(FGTheme.brand).frame(width: 6, height: 6)
                        Text("A")
                            .fontWeight(.semibold)
                            .foregroundStyle(FGTheme.brand)
                        Text(description(a, first))
                            .foregroundStyle(FGTheme.inkSecondary)
                            .lineLimit(1)
                    }
                    HStack(spacing: 6) {
                        Circle().strokeBorder(FGTheme.inkSecondary, lineWidth: 1.2).frame(width: 6, height: 6)
                        Text("B")
                            .fontWeight(.semibold)
                            .foregroundStyle(FGTheme.inkSecondary)
                        Text(description(b, second))
                            .foregroundStyle(FGTheme.inkSecondary)
                            .lineLimit(1)
                    }
                }
                .font(.system(size: 11.5))
                .monospacedDigit()

                Spacer(minLength: 4)

                Button {
                    withAnimation(reduceMotion ? nil : FGMotion.snappy) { cursor = nil }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(FGTheme.inkSecondary)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(FGTheme.recessFill))
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(FGPressButtonStyle(scale: 0.90))
                .accessibilityLabel("清除对比游标")
            } else {
                HStack(spacing: 7) {
                    Image(systemName: "hand.point.up.left")
                        .font(.system(size: 11))
                        .foregroundStyle(FGTheme.inkTertiary)
                    Text("轻点或横拖共用游标，同时对照两晚阶段与测量")
                        .font(.system(size: 12))
                        .foregroundStyle(FGTheme.inkSecondary)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
        .frame(height: 52)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(locked ? FGTheme.pillFill : FGTheme.recessFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(locked ? FGTheme.hairlineStrong : FGTheme.hairline, lineWidth: 0.5)
        )
    }

    private var charts: some View {
        let values = ((first?.points(metric) ?? []) + (second?.points(metric) ?? [])).map(\.value)
        let bounds: ClosedRange<Double>? = {
            guard let lo = values.min(), let hi = values.max() else { return nil }
            return lo...hi
        }()
        return VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Circle().fill(FGTheme.brand).frame(width: 5.5, height: 5.5)
                    Text("A · \(a.interval.sleepRange)")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(FGTheme.inkSecondary)
                        .monospacedDigit()
                }
                SleepTrack(night: a, range: window(a), focus: nil)
                    .frame(height: 58)
                    .accessibilityLabel("A · " + a.interval.sleepRange)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Circle().strokeBorder(FGTheme.inkSecondary, lineWidth: 1.2).frame(width: 5.5, height: 5.5)
                    Text("B · \(b.interval.sleepRange)")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(FGTheme.inkTertiary)
                        .monospacedDigit()
                }
                SleepTrack(night: b, range: window(b), focus: nil)
                    .frame(height: 58)
                    .accessibilityLabel("B · " + b.interval.sleepRange)
            }

            Rectangle().fill(FGTheme.hairline).frame(height: 0.5)

            ZStack {
                NightCurve(points: second?.points(metric) ?? [], range: window(b), gaps: b.gaps, bounds: bounds, dashed: true, showGuides: true)
                NightCurve(points: first?.points(metric) ?? [], range: window(a), gaps: a.gaps, bounds: bounds, showGuides: false)
            }
            .frame(height: 70)
        }
        .overlay {
            GeometryReader { geo in
                if let cursor {
                    Rectangle()
                        .fill(FGTheme.brand.opacity(0.65))
                        .frame(width: 1)
                        .offset(x: geo.size.width * cursor)
                }
            }
            .allowsHitTesting(false)
        }
        .overlay {
            TrendScrubOverlay(selection: $cursor) { point, geo in
                min(0.999999, max(0, point.x / max(1, geo.size.width)))
            }
        }
    }
}
#endif
