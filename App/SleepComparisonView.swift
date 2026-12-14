#if os(iOS)
import SwiftUI
import FeelingJournal

struct SleepCalendar: View {
    let date: Date
    let data: ReviewData
    let pick: (Date) -> Void
    @State private var month: Date?
    @Environment(\.calendar) private var calendar

    private var anchor: Date { month ?? date }
    private func move(_ count: Int) { month = calendar.date(byAdding: .month, value: count, to: anchor) }

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Button { move(-1) } label: { Image(systemName: "chevron.left") }.accessibilityLabel("上个月")
                Spacer()
                Text(anchor.formatted(.dateTime.year().month()))
                Spacer()
                Button { move(1) } label: { Image(systemName: "chevron.right") }
                    .disabled(calendar.isDate(anchor, equalTo: Date(), toGranularity: .month))
                    .accessibilityLabel("下个月")
            }
            let days = SleepHistory(index: data.sleepIndex, calendar: calendar).month(containing: anchor)
            let weekday = calendar.component(.weekday, from: days.first?.date ?? anchor)
            let padding = (weekday - calendar.firstWeekday + 7) % 7
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7)) {
                ForEach(0..<7, id: \.self) { i in
                    Text(calendar.veryShortWeekdaySymbols[(calendar.firstWeekday - 1 + i) % 7])
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach(0..<padding, id: \.self) { _ in Color.clear.frame(height: 1) }
                ForEach(days, id: \.date) { item in
                    let mark = item.duration != nil ? (item.hasStages ? "━" : "┄") : (item.hasNap ? "○" : "")
                    Button { pick(item.date) } label: {
                        VStack(spacing: 1) {
                            Text(item.date.formatted(.dateTime.day()))
                            let edited = data.preferences.edits.items.contains { calendar.isDate($0.interval.end, inSameDayAs: item.date) }
                            Text(mark + (edited ? " •" : "")).font(.caption2)
                        }.frame(minWidth: 32, minHeight: 38)
                            .background(.primary.opacity(calendar.isDate(item.date, inSameDayAs: date) ? 0.12 : 0), in: Circle())
                    }.disabled(item.date > Date())
                    .accessibilityLabel(item.date.sleepDate + " · " + DurationFormat.text(item.duration))
                }
            }
            Text("━ 有分期    ┄ 未分期    ○ 仅午睡    • 本机修正").font(.caption).foregroundStyle(.secondary)
            Button("回到昨晚") { pick(calendar.startOfDay(for: Date())) }
        }
        .task(id: anchor) { await data.refresh(around: anchor, calendar: calendar) }
    }
}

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
    private var request: SleepRequest { SleepRequest(day: mean ? date.addingTimeInterval(1) : other, revision: data.revision) }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                HStack {
                    Text("A · " + date.sleepDate)
                    Spacer()
                    Menu {
                        Button("前一晚") { mean = false; target = nil }
                        Button("指定日期") { choosing = true }
                        Button("近 28 天均值") { mean = true }
                    } label: {
                        Text("B · " + (mean ? "近 28 天均值" : other.sleepDate) + " ﹀")
                    }
                }.font(.subheadline)
                if let result, result.referenceDates.count == (mean ? 28 : 1),
                   mean || result.referenceDates.first == other {
                    if let a = result.currentNight, let b = result.referenceNight {
                        PairChart(a: a, b: b, first: measurements[date], second: measurements[other]).id(request)
                    }
                    values(result)
                } else { ProgressView() }
                if failed { Text("部分记录读取失败，缺失项未纳入比较").font(.caption) }
            }.padding()
        }
        .background(FGSatinBackdrop())
        .navigationTitle("两晚对比")
        .sheet(isPresented: $choosing) {
            FGSheetContainer(title: "选择对比日期") {
                SleepCalendar(date: other, data: data) { target = $0; mean = false; choosing = false }
            } footer: { EmptyView() }
        }
        .task(id: request) { await load() }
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
        return metric.unit == "秒" ? DurationFormat.text(amount) : "\(Int(amount.rounded())) \(metric.unit)"
    }

    private func values(_ comparison: SleepHistory.Comparison) -> some View {
        FGCard(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                Text("关键变化").font(.headline)
                if !mean {
                    LabeledContent("入睡", value: (comparison.currentNight?.interval.start.sleepTime ?? "—") + " / " + (comparison.referenceNight?.interval.start.sleepTime ?? "—"))
                }
                ForEach(SleepHistory.Metric.allCases, id: \.self) { metric in
                    if let row = comparison.rows[metric] {
                        Divider()
                        LabeledContent(metric.label, value: value(row.current, metric) + " / " + value(row.reference, metric))
                        HStack {
                            if mean { Text("参考 \(row.referenceCount) 晚") }
                            if let delta = row.difference {
                                Text("A 较 B " + (delta < 0 ? "−" : "+") + value(abs(delta), metric))
                            }
                        }.font(.caption).foregroundStyle(.secondary)
                    }
                }
                if !mean {
                    Divider()
                    LabeledContent("晨起", value: feeling(comparison.currentEntry) + " / " + feeling(comparison.referenceEntry))
                }
            }.font(.subheadline)
        }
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
}

private struct PairChart: View {
    let a: SleepNight
    let b: SleepNight
    let first: NightReadings?
    let second: NightReadings?
    @State private var clock = false
    @State private var cursor: Double?
    @State private var metric = HealthMetric.heartRate
    @Environment(\.calendar) private var calendar

    private func offset(_ night: SleepNight) -> Double {
        night.offset(of: night.interval.start, alignment: clock ? .clock : .onset, calendar: calendar)
    }

    private func window(_ night: SleepNight) -> DateInterval {
        let left = min(offset(a), offset(b))
        let right = max(offset(a) + a.interval.duration, offset(b) + b.interval.duration)
        return DateInterval(start: night.interval.start.addingTimeInterval(left - offset(night)), duration: right - left)
    }

    private func description(_ night: SleepNight, _ values: NightReadings?) -> String {
        guard let cursor else { return "—" }
        let range = window(night)
        let time = range.start.addingTimeInterval(cursor * range.duration)
        guard let row = night.summary.samples.first(where: { $0.start <= time && time < $0.end }) else { return "—" }
        let points = values?.points(metric, in: DateInterval(start: row.start, end: row.end)) ?? []
        let point = points.min { abs($0.date.timeIntervalSince(time)) < abs($1.date.timeIntervalSince(time)) }
        return row.phase.sleepLabel + " " + (point.map { "\($0.date.sleepTime) · \(Int($0.value.rounded()))" } ?? "—")
    }

    var body: some View {
        FGCard(padding: 16) {
            VStack(spacing: 12) {
                Picker("对齐", selection: $clock) {
                    Text("入睡起点").tag(false)
                    Text("按时钟").tag(true)
                }.pickerStyle(.segmented).onChange(of: clock) { cursor = nil }
                HStack {
                    Text("A " + description(a, first))
                    Spacer()
                    Text("B " + description(b, second))
                }.font(.caption).frame(minHeight: 32)
                charts
                Picker("测量", selection: $metric) {
                    Text("心率 · 次/分").tag(HealthMetric.heartRate)
                    Text("HRV · ms").tag(HealthMetric.hrv)
                }.pickerStyle(.segmented)
            }
        }
    }

    private var charts: some View {
        let values = ((first?.points(metric) ?? []) + (second?.points(metric) ?? [])).map(\.value)
        let bounds = (values.min() ?? 0)...(values.max() ?? 1)
        return VStack(spacing: 10) {
            SleepTrack(night: a, range: window(a), focus: nil).frame(height: 62).accessibilityLabel("A · " + a.interval.sleepRange)
            SleepTrack(night: b, range: window(b), focus: nil).frame(height: 62).accessibilityLabel("B · " + b.interval.sleepRange)
            ZStack {
                NightCurve(points: first?.points(metric) ?? [], range: window(a), gaps: a.gaps, bounds: bounds)
                NightCurve(points: second?.points(metric) ?? [], range: window(b), gaps: b.gaps, bounds: bounds, dashed: true)
            }.frame(height: 70)
        }
        .overlay {
            GeometryReader { geo in
                if let cursor {
                    Rectangle().fill(.secondary).frame(width: 1).offset(x: geo.size.width * cursor)
                }
            }
        }
        .overlay {
            TrendScrubOverlay(selection: $cursor) { point, geo in
                min(0.999999, max(0, point.x / max(1, geo.size.width)))
            }
        }
    }
}
#endif
