#if os(iOS)
import SwiftUI
import FeelingJournal

extension SleepPhase {
    var sleepLabel: String {
        switch self {
        case .deep: "深睡"
        case .core: "核心"
        case .rem: "REM"
        case .awake: "清醒"
        case .asleep: "未分期"
        case .inBed: "卧床"
        }
    }
    var tint: Color { self == .asleep ? .secondary : FGTheme.color(for: self) }
}

/// 缩略图、单晚、两晚共用同一比例。缺测区不补线，未分期单列。
struct SleepTrack: View {
    let night: SleepNight
    let range: DateInterval
    let focus: SleepPhase?

    var body: some View {
        Canvas { context, size in
            let stages: [SleepPhase] = [.awake, .rem, .core, .deep, .asleep]
            let height = size.height / (night.share(of: .asleep) == nil ? 4 : 5)
            func x(_ date: Date) -> CGFloat { size.width * date.timeIntervalSince(range.start) / range.duration }
            for gap in night.gaps {
                let rect = CGRect(x: x(gap.start), y: 0, width: x(gap.end) - x(gap.start), height: size.height)
                context.stroke(Path(rect), with: .color(.secondary), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            var previous: CGPoint?
            for sample in night.summary.samples {
                guard let lane = stages.firstIndex(of: sample.phase) else { continue }
                let y = (CGFloat(lane) + 0.5) * height
                let start = x(sample.start)
                let end = x(sample.end)
                let color = sample.phase.tint.opacity(focus == nil || focus == sample.phase ? 1 : 0.18)
                if let previous, previous.x == start {
                    var link = Path()
                    link.move(to: previous)
                    link.addLine(to: CGPoint(x: start, y: y))
                    context.stroke(link, with: .color(color.opacity(0.45)), lineWidth: 1.5)
                }
                previous = CGPoint(x: end, y: y)
                let rect = CGRect(x: start, y: y - height * 0.37, width: max(1, end - start), height: height * 0.74)
                let shape = Path(roundedRect: rect, cornerRadius: min(4, rect.width / 2))
                context.fill(shape, with: .color(color))
                if sample.phase == .asleep {
                    var striped = context
                    striped.clip(to: shape)
                    var lines = Path()
                    for offset in stride(from: start - height, to: end, by: 6) {
                        lines.move(to: CGPoint(x: offset, y: rect.maxY))
                        lines.addLine(to: CGPoint(x: offset + height, y: rect.minY))
                    }
                    striped.stroke(lines, with: .color(.white.opacity(0.7)), lineWidth: 1)
                }
            }
        }.clipped()
    }
}

struct NightCurve: View {
    let points: [HealthReading]
    let range: DateInterval
    let gaps: [DateInterval]
    var bounds: ClosedRange<Double>?
    var dashed = false

    var body: some View {
        Canvas { context, size in
            let values = points.map(\.value)
            guard let low = bounds?.lowerBound ?? values.min(), let high = bounds?.upperBound ?? values.max() else { return }
            var previous: (Date, CGPoint)?
            let ink = dashed ? Color.secondary : FGTheme.brand
            for point in points {
                let x = size.width * point.date.timeIntervalSince(range.start) / range.duration
                let ratio = high > low ? (high - point.value) / (high - low) : 0.5
                let y = 4 + (size.height - 8) * ratio
                let pos = CGPoint(x: x, y: y)
                if point.metric == .heartRate, let previous,
                   point.date.timeIntervalSince(previous.0) <= 15 * 60,
                   !gaps.contains(where: { $0.start < point.date && $0.end > previous.0 }) {
                    var line = Path()
                    line.move(to: previous.1)
                    line.addLine(to: pos)
                    context.stroke(line, with: .color(ink.opacity(0.76)),
                                   style: StrokeStyle(lineWidth: 1.4, dash: dashed ? [3, 2] : []))
                }
                let dot = Path(ellipseIn: CGRect(x: x - 2, y: y - 2, width: 4, height: 4))
                if point.metric == .hrv { context.stroke(dot, with: .color(ink), lineWidth: 1.3) }
                else { context.fill(dot, with: .color(ink)) }
                previous = (point.date, pos)
            }
        }.clipped()
    }
}

struct SleepNightChart: View {
    let night: SleepNight
    let data: ReviewData
    let date: Date
    @Binding var selected: DateInterval?
    let showSegments: () -> Void
    @Environment(\.calendar) private var calendar

    @State private var focus: SleepPhase?
    @State private var readings: NightReadings?
    @State private var metric = HealthMetric.heartRate
    @State private var optional: SleepVital?
    @State private var series: SleepVitals?
    @State private var unavailable = false
    @State private var zoom = false
    @State private var position = 0.5
    @ScaledMetric private var readHeight = 68.0

    private var range: DateInterval {
        guard zoom else { return night.interval }
        let width = night.interval.duration / 2
        return DateInterval(start: night.interval.start.addingTimeInterval(width * position), duration: width)
    }

    private func hit(_ date: Date) -> DateInterval? {
        if let gap = night.gaps.first(where: { $0.start <= date && date < $0.end }) { return gap }
        guard let row = night.summary.samples.first(where: { $0.start <= date && date < $0.end }) else { return nil }
        return DateInterval(start: row.start, end: row.end)
    }

    private func title(_ span: DateInterval) -> String {
        night.summary.samples.first(where: { $0.start <= span.start && span.start < $0.end })?.phase.sleepLabel ?? "记录空缺"
    }

    private func reading(_ span: DateInterval) -> String {
        if night.gaps.contains(span) { return "缺少睡眠记录，未计入清醒" }
        if let optional {
            guard series?.metric == optional, let points = series?.samples(in: span), !points.isEmpty else { return "时段内暂无实测" }
            return points.prefix(2).map { $0.date.sleepTime + " " + $0.value.formatted(.number.precision(.fractionLength(1))) + optional.unit }.joined(separator: " · ")
        }
        guard let readings else { return "正在读取测量" }
        if readings.failed.contains(metric) { return "读取失败，请下拉重试" }
        let points = readings.points(metric, in: span)
        guard let low = points.map(\.value).min(), let high = points.map(\.value).max() else {
            if metric == .hrv, let nearby = readings.points(.hrv).min(by: {
                abs($0.date.timeIntervalSince(span.start)) < abs($1.date.timeIntervalSince(span.start))
            }) {
                return "无 HRV 实测 · 相邻参考 \(nearby.date.sleepTime)  \(Int(nearby.value.rounded())) ms"
            }
            return metric == .hrv ? "该时段无 HRV 实测" : "该时段无心率实测"
        }
        let times = points.prefix(2).map { $0.date.sleepTime }.joined(separator: "、")
        let values = low == high ? "\(Int(low.rounded()))" : "\(Int(low.rounded()))–\(Int(high.rounded()))"
        return "\(values) \(metric.unit) · \(times)" + (points.count > 2 ? " 等 \(points.count) 次" : "")
    }

    var body: some View {
        VStack(spacing: 14) {
            FGCard(padding: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("整晚过程").font(.headline)
                        Spacer()
                        Menu(optional?.rawValue ?? metric.title) {
                            ForEach([HealthMetric.heartRate, .hrv]) { option in
                                Button(option.title) { optional = nil; metric = option }
                            }
                            Section("按需读取苹果健康") {
                                ForEach(SleepVital.allCases, id: \.self) { option in
                                    Button(option.rawValue) { optional = option }
                                }
                            }
                        }
                        Button(zoom ? "还原" : "放大") { zoom.toggle(); center() }.font(.subheadline)
                    }
                    readout
                    plot
                    if zoom { Slider(value: $position, in: 0...1).accessibilityLabel("调整时间窗口") }
                    legend
                    if let optional {
                        if unavailable { Button("读取失败，重试") { Task { await load(optional) } } }
                        else if let series, series.metric == optional {
                            VitalSummary(series: series, night: night, data: data, date: date)
                        } else { ProgressView() }
                    } else { Text(measurementSummary).font(.caption).foregroundStyle(.secondary) }
                    NavigationLink("深度解读 ›") { NightAnalysis(night: night, readings: readings, date: date, data: data) }
                        .font(.subheadline)
                }
            }
            events
        }
        .onChange(of: selected) {
            if let selected, !range.intersects(selected) { center() }
        }
        .task { readings = await data.nightReadings(on: date, calendar: calendar) }
        .task(id: optional) {
            series = nil
            if let optional { await load(optional) }
        }
    }

    private func load(_ option: SleepVital) async {
        unavailable = false
        let start = calendar.date(byAdding: .day, value: -29, to: date) ?? night.interval.start
        do {
            let result = try await data.vital(option, range: DateInterval(start: start, end: night.interval.end))
            if !Task.isCancelled, optional == option { series = result }
        } catch { if !Task.isCancelled, optional == option { unavailable = true } }
    }

    private var measurementSummary: String {
        guard let readings else { return "正在读取夜间测量" }
        if readings.failed.contains(metric) { return "读取失败，请下拉重试" }
        guard let stats = metric == .hrv ? readings.hrv : readings.heart else { return "暂无该指标的夜间测量" }
        return "均值 \(Int(stats.average.rounded())) \(metric.unit) · 最低 \(Int(stats.minimum.value.rounded()))（\(stats.minimum.date.sleepTime)）"
    }

    private var readout: some View {
        HStack {
            if let selected {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(title(selected)) · \(selected.sleepRange) · \(DurationFormat.text(selected.duration))")
                    Text(reading(selected)).foregroundStyle(.secondary)
                }
                Spacer()
                Button { self.selected = nil } label: { Image(systemName: "xmark.circle.fill") }
                    .accessibilityLabel("清除选点")
            } else {
                Text("轻点或横拖查看时段，松手保留").foregroundStyle(.secondary)
            }
        }.font(.caption).monospacedDigit().frame(height: readHeight)
    }

    private var plot: some View {
        VStack(spacing: 4) {
            VStack(spacing: 12) {
                SleepTrack(night: night, range: range, focus: focus).frame(height: 110)
                if let optional {
                    VitalDots(points: series?.metric == optional ? series?.samples(in: range) ?? [] : [], range: range)
                        .frame(height: 62)
                } else {
                    NightCurve(points: readings?.points(metric) ?? [], range: range, gaps: night.gaps).frame(height: 62)
                }
            }
            .overlay {
                GeometryReader { geo in
                    if let span = selected?.intersection(with: range) {
                        Rectangle().fill(.primary.opacity(0.09))
                            .frame(width: max(1, geo.size.width * span.duration / range.duration))
                            .offset(x: geo.size.width * span.start.timeIntervalSince(range.start) / range.duration)
                    }
                }
            }
            .overlay {
                TrendScrubOverlay(selection: $selected) { point, geo in
                    let ratio = max(0, min(0.999999, point.x / max(1, geo.size.width)))
                    return hit(range.start.addingTimeInterval(range.duration * ratio))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("睡眠和身体测量时间轴")
            .accessibilityValue(selected.map { "\(title($0))，\($0.sleepRange)，\(reading($0))" } ?? "上下轻扫查看")
            .accessibilityAdjustableAction { direction in
                let spans = (night.summary.samples.map { DateInterval(start: $0.start, end: $0.end) } + night.gaps).sorted()
                let i = selected.flatMap { spans.firstIndex(of: $0) } ?? -1
                selected = spans[max(0, min(spans.count - 1, i + (direction == .increment ? 1 : -1)))]
                center()
            }
            HStack { Text(range.start.sleepTime); Spacer(); Text(range.end.sleepTime) }
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    private var legend: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), alignment: .leading)]) {
            ForEach([SleepPhase.awake, .rem, .core, .deep, .asleep], id: \.self) { phase in
                let runs = night.runs(for: phase)
                if !runs.isEmpty {
                    Button {
                        focus = focus == phase ? nil : phase
                    } label: {
                        HStack(spacing: 4) {
                            Circle().fill(phase.tint).frame(width: 7, height: 7)
                            Text(phase.sleepLabel)
                            Text(DurationFormat.text(runs.reduce(0) { $0 + $1.duration }))
                        }.font(.caption).bold(focus == phase)
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    private func center() {
        guard let selected else { position = 0.5; return }
        let middle = selected.start.timeIntervalSince(night.interval.start) + selected.duration / 2
        position = max(0, min(1, middle * 2 / night.interval.duration - 0.5))
    }

    private func event(_ label: String, _ span: DateInterval, pulse: Bool = false) -> some View {
        Button {
            selected = span
            focus = nil
            if pulse { optional = nil; metric = .heartRate }
            center()
        } label: {
            HStack {
                Text(span.start.sleepTime).foregroundStyle(.secondary).monospacedDigit()
                Text(label)
                Spacer()
                Image(systemName: "scope")
            }.frame(minHeight: 36)
        }.buttonStyle(.plain)
    }

    private var events: some View {
        FGCard(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Text("值得回看").font(.headline)
                if let gap = night.gaps.first { event("记录空缺 · \(DurationFormat.text(gap.duration))", gap) }
                let picks = night.highlights.filter { [.longestAwake, .longestDeep, .longestREM].contains($0.kind) }
                ForEach(picks.prefix(night.gaps.isEmpty ? 2 : 1), id: \.interval) { item in
                    event("\(title(item.interval)) · \(DurationFormat.text(item.interval.duration))", item.interval)
                }
                if let low = readings?.heart?.minimum, let span = hit(low.date), !night.gaps.contains(span) {
                    event("最低心率 \(Int(low.value.rounded())) 次/分 · \(low.date.sleepTime)", span, pulse: true)
                }
                Divider()
                Button("查看整晚全部时段 ›", action: showSegments)
            }.font(.subheadline)
        }
    }
}

private struct NightAnalysis: View {
    let night: SleepNight
    let readings: NightReadings?
    let date: Date
    let data: ReviewData

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                SleepTrendsView(date: date, data: data)
                FGCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("睡眠连续性").font(.headline)
                        LabeledContent("最长连续睡眠", value: DurationFormat.text(night.longestSleep.duration))
                        LabeledContent("睡眠中点", value: night.midpoint.sleepTime)
                        if !night.gaps.isEmpty {
                            LabeledContent("记录空缺", value: DurationFormat.text(night.gaps.reduce(0) { $0 + $1.duration }))
                            Text("未计入实睡或清醒，连续睡眠在空缺处中断。").font(.caption)
                        }
                        if let bed = night.bed {
                            LabeledContent("卧床", value: bed.sleepRange)
                            LabeledContent("卧床时长", value: DurationFormat.text(bed.duration))
                            LabeledContent("入睡耗时", value: DurationFormat.text(night.latency))
                        }
                        ForEach([SleepPhase.awake, .rem, .core, .deep, .asleep], id: \.self) { phase in
                            let spans = night.runs(for: phase)
                            if let longest = spans.max(by: { $0.duration < $1.duration }) {
                                Divider()
                                let percent = night.share(of: phase).map { " · " + $0.formatted(.percent) } ?? ""
                                LabeledContent(phase.sleepLabel + percent, value: DurationFormat.text(spans.reduce(0) { $0 + $1.duration }))
                                Text("\(spans.count) 段 · 最长 \(longest.sleepRange)").font(.caption).foregroundStyle(.secondary)
                                let firstHalf = DateInterval(start: night.interval.start, end: night.midpoint)
                                let early = spans.compactMap { $0.intersection(with: firstHalf) }.reduce(0) { $0 + $1.duration }
                                let late = spans.reduce(0) { $0 + $1.duration } - early
                                Text("前半夜 \(DurationFormat.text(early)) · 后半夜 \(DurationFormat.text(late))").font(.caption)
                                if phase == .asleep { Text("已计入睡眠，具体阶段未知。").font(.caption) }
                            }
                        }
                    }
                }
                if let readings {
                    FGCard {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("夜间测量").font(.headline)
                            ForEach([HealthMetric.heartRate, .hrv]) { metric in
                                if let stats = metric == .hrv ? readings.hrv : readings.heart {
                                    Text("\(metric.title) · \(stats.count) 次实测")
                                    Text("\(Int(stats.minimum.value.rounded())) – \(Int(stats.maximum.value.rounded())) \(metric.unit)")
                                    ForEach([readings.before, readings.after].indices, id: \.self) { i in
                                        let items = (i == 0 ? readings.before : readings.after).filter { $0.metric == metric }
                                        if !items.isEmpty {
                                            let avg = items.reduce(0) { $0 + $1.value } / Double(items.count)
                                            Text("\(i == 0 ? "入睡前" : "醒来后") 30 分钟 · \(items.count) 次均值 \(Int(avg.rounded())) \(metric.unit)")
                                                .font(.caption)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }.padding()
        }.background(FGSatinBackdrop()).navigationTitle("深度解读")
    }
}
#endif
