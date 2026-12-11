import SwiftUI
import Charts
import FeelingJournal

struct PeriodSections: View {
    let current: PeriodReview
    let previous: PeriodReview?
    let select: (Date) -> Void
    var feedbackKind: FeelingKind? = nil

    var body: some View {
        Section(feedbackKind?.title ?? "按日期回顾") {
            ForEach(current.days, id: \.self) { day in
                Button {
                    select(day)
                } label: {
                    LabeledContent {
                        feedbackSummary(on: day)
                    } label: {
                        Text(day, format: .dateTime.month().day().weekday())
                    }
                }
            }
        }
        if feedbackKind == nil {
            overview
        }
        Section("本人填写的分布") {
            ForEach(Feeling.allCases.filter { feeling in
                let kind = feeling.descriptor.kind
                return feedbackKind.map { $0 == kind } ?? (kind != .energy)
            }) { feeling in
                let label = feeling.descriptor.kind.title + " · " + feeling.descriptor.title
                let kind = feeling.descriptor.kind
                dateCount(label, current.reportedDates(feeling), nil, denominator: current.feedbackDates(kind).count)
                if kind == .mood {
                    dateCount("全天" + label, current.reportedDates(feeling, allDay: true), nil,
                              denominator: current.feedbackDates(.mood, allDay: true).count)
                }
            }
        }
    }

    private func feedbackSummary(on day: Date) -> some View {
        let kind = feedbackKind ?? .mood
        let instant = current.feedback(on: day, kind: kind, allDay: false)
        let allDay = current.feedback(on: day, kind: kind, allDay: true)
        return VStack(alignment: .trailing, spacing: 4) {
            if kind == .mood {
                Text("即时 · \(titles(instant))")
                Text("全天 · \(titles(allDay))")
            } else {
                Text(titles(instant))
            }
        }
    }

    private func titles(_ entries: [FeelingEntry]) -> String {
        entries.isEmpty ? "未填" : entries.map { $0.feeling.descriptor.title }.joined(separator: "、")
    }

    private var overview: some View {
        Section("五维记录覆盖") {
            dateCount("即时心情", current.feedbackDates(.mood), previous?.feedbackDates(.mood))
            dateCount("全天心情", current.feedbackDates(.mood, allDay: true), previous?.feedbackDates(.mood, allDay: true))
            dateCount("自觉压力", current.feedbackDates(.pressure), previous?.feedbackDates(.pressure))
            dateCount("体重", current.readingDates(.weight), previous?.readingDates(.weight))
            dateCount("体脂率", current.readingDates(.bodyFat), previous?.readingDates(.bodyFat))
            dateCount("步数", current.readingDates(.steps), previous?.readingDates(.steps))
            dateCount("训练", current.workoutDates(), previous?.workoutDates())
            sleepCoverage
            weightChanges
            numericCoverage("平均步数", metric: .steps)
            numericCoverage("平均静息心率", metric: .restingHeartRate)
            numericCoverage("平均 HRV · SDNN", metric: .hrv)
            let workoutDates = current.workoutDates()
            if !workoutDates.isEmpty {
                let total = current.workoutMinutes()
                Text("训练共 \(Int(total)) 分钟 · \(workoutDates.count) 天")
                if let previous, !previous.workoutDates().isEmpty {
                    Text("上期训练共 \(Int(previous.workoutMinutes())) 分钟")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func dateCount(_ label: String, _ dates: [Date], _ older: [Date]?, denominator: Int? = nil) -> some View {
        DisclosureGroup {
            ForEach(dates, id: \.self) { date in
                Button { select(date) } label: { Text(date, format: .dateTime.month().day().weekday()) }
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(label)
                Text(dates.isEmpty ? "暂无记录" : "\(dates.count)/\(denominator ?? current.days.count) 天")
                    .font(.caption)
                if let older, let previous {
                    Text("上期 \(older.count)/\(previous.days.count) 天")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .disabled(dates.isEmpty)
    }

    @ViewBuilder private var weightChanges: some View {
        let metrics = [HealthMetric.weight, .bodyFat]
        ForEach(metrics) { metric in
            let grouped = Dictionary(grouping: current.readings(metric), by: \.sourceKey)
            ForEach(grouped.keys.sorted(), id: \.self) { key in
                if let source = grouped[key]?.first?.source,
                   let comparison = current.dailyMean(metric, sourceKey: key) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(metric.title + " · " + source)
                        Text("\(comparison.mean.formatted(.number.precision(.fractionLength(1)))) \(metric.unit) · \(comparison.count) 天")
                            .font(.caption)
                        if let older = previous?.dailyMean(metric, sourceKey: key) {
                            Text("上期 \(older.mean.formatted(.number.precision(.fractionLength(1)))) \(metric.unit) · \(older.count) 天")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private func numericCoverage(_ title: String, metric: HealthMetric) -> some View {
        if let mean = current.dailyMean(metric) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                Text("\(mean.mean.formatted(.number.precision(.fractionLength(1)))) \(metric.unit) · \(mean.count) 天")
                    .font(.caption)
                if let older = previous?.dailyMean(metric) {
                    Text("上期 \(older.mean.formatted(.number.precision(.fractionLength(1)))) \(metric.unit) · \(older.count) 天")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var sleepCoverage: some View {
        let total = current.sleepDurations()
        let earlier = previous?.sleepDurations() ?? []
        return VStack(alignment: .leading, spacing: 4) {
            Text("全天睡眠")
            if total.isEmpty {
                Text("暂无记录").font(.caption)
            } else {
                Text("有记录的 \(total.count) 天平均 \(Int(total.reduce(0, +) / Double(total.count) / 60)) 分钟")
                    .font(.caption)
            }
            if !earlier.isEmpty {
                Text("上期 \(earlier.count) 天平均 \(Int(earlier.reduce(0, +) / Double(earlier.count) / 60)) 分钟")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct ReportRevisionView: View {
    let metadata: ReportRevision?

    var body: some View {
        if let metadata {
            Section("生成信息") {
                LabeledContent("规则版本", value: String(metadata.version))
                LabeledContent("首次生成") {
                    VStack(alignment: .trailing) {
                        Text(metadata.firstGeneratedAt, format: .dateTime.month().day().hour().minute())
                        Text("规则 \(metadata.firstVersion ?? metadata.version)").font(.caption)
                    }
                }
                if metadata.wasRecomputed {
                    LabeledContent("最近重算") {
                        Text(metadata.generatedAt, format: .dateTime.month().day().hour().minute())
                    }
                }
            }
        }
    }
}

struct TrendView: View {
    let date: Date
    let data: ReviewData
    let entries: [FeelingEntry]
    let select: (Date) -> Void
    @Environment(\.calendar) private var calendar
    @Environment(\.dismiss) private var dismiss
    @State private var window = 7
    @State private var metric: Axis = .sleep
    @State private var inspected: Date?

    private enum Axis: String, CaseIterable, Identifiable {
        case sleep = "睡眠"         // 当天已确认睡眠分钟
        case weight = "体重"        // 按来源呈现的称重原值
        case bodyFat = "体脂率"     // 体脂率记录
        case steps = "步数"         // 苹果健康汇总步数
        case workout = "训练时长"   // 按开始日归档的训练分钟
        case hrv = "HRV · SDNN"    // 同日 HRV 原始观测
        case resting = "静息心率"   // 同日静息心率原始观测
        case mood = "心情"         // 本人填报的心情天数
        case pressure = "自觉压力"  // 本人填报的自觉压力天数
        var id: Self { self }
    }

    private struct Datum: Identifiable {
        let id: String
        let day: Date
        let amount: Double
        let source: String
    }

    var body: some View {
        List {
            Section {
                Picker("指标", selection: $metric) {
                    ForEach(Axis.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker("范围", selection: $window) {
                    ForEach([7, 30, 90, 180, 365], id: \.self) { Text("\($0) 天").tag($0) }
                }
            }
            if metric == .mood || metric == .pressure {
                PeriodSections(current: PeriodReview(days: days, health: data.allHealth, naps: data.naps,
                                                      entries: entries, calendar: calendar),
                               previous: nil, select: goToDay,
                               feedbackKind: metric == .mood ? .mood : .pressure)
            } else {
                chartSection
            }
        }
        .navigationTitle("趋势")
        .onChange(of: metric) { _, _ in inspected = nil }
        .onChange(of: window) { _, _ in inspected = nil }
    }

    private var days: [Date] {
        let endpoint = calendar.startOfDay(for: date)
        return (0..<window).reversed().compactMap {
            calendar.date(byAdding: .day, value: -$0, to: endpoint)
        }
    }

    private var chartSection: some View {
        let values = chartValues
        let means = metric == .weight ? data.allHealth.weightAverages(on: days, calendar: calendar) : []
        let meansByDay = Dictionary(grouping: means, by: \.day)
        let included = Set(values.map { calendar.startOfDay(for: $0.day) })
        return Section(metric.rawValue) {
            if values.isEmpty && means.isEmpty {
                Text("这段时间暂无记录").foregroundStyle(.secondary)
            } else if let first = days.first,
                      let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date)) {
                Chart {
                    ForEach(weightSegments(means), id: \.key) { segment in
                        ForEach(segment.points, id: \.day) { point in
                            LineMark(x: .value("日期", point.day), y: .value("七日均值", point.average),
                                     series: .value("均值序列", segment.key))
                                .foregroundStyle(by: .value("来源", point.source + " · 七日均值"))
                                .symbol(.circle)
                                .accessibilityLabel(Text(point.day, format: .dateTime.month().day()))
                                .accessibilityValue(Text(weightLabel(point)))
                        }
                    }
                    ForEach(values) { value in
                        PointMark(x: .value("日期", value.day), y: .value(metric.rawValue, value.amount))
                            .foregroundStyle(by: .value("来源", value.source))
                            .accessibilityLabel(Text(value.day, format: .dateTime.month().day()))
                            .accessibilityValue(Text("\(value.amount.formatted()) \(unit)"))
                    }
                }
                .chartXScale(domain: first...end)
                .chartXSelection(value: $inspected)
                .chartYAxisLabel(unit)
                .frame(minHeight: 172)
                Text("有记录 \(included.count)/\(days.count) 天").font(.caption)
                if let inspected {
                    let day = calendar.startOfDay(for: inspected)
                    let selectedMeans = meansByDay[day] ?? []
                    ForEach(selectedMeans, id: \.sourceKey) { point in
                        Text(weightLabel(point)).font(.caption)
                    }
                    if included.contains(day) || !selectedMeans.isEmpty {
                        Button("查看所选日期的记录") { goToDay(day) }
                    } else {
                        Text("所选日期暂无记录").foregroundStyle(.secondary)
                    }
                }
                DisclosureGroup("按日期查看数据") {
                    ForEach(included.sorted(by: >), id: \.self) { day in
                        Button {
                            goToDay(day)
                        } label: {
                            Text(day, format: .dateTime.year().month().day())
                        }
                    }
                }
            }
        }
    }

    private func weightLabel(_ point: WeightAveragePoint) -> String {
        let value = point.average.formatted(.number.precision(.fractionLength(1)))
        return "\(point.source) · 七日均值 \(value) kg · \(point.count)/7 天"
    }

    private func weightSegments(_ points: [WeightAveragePoint]) -> [(key: String, points: [WeightAveragePoint])] {
        let bySource = Dictionary(grouping: points, by: \.sourceKey)
        return bySource.keys.sorted().flatMap { source -> [(key: String, points: [WeightAveragePoint])] in
            var segments: [(key: String, points: [WeightAveragePoint])] = []
            for point in bySource[source, default: []] {
                if let last = segments.last?.points.last,
                   calendar.date(byAdding: .day, value: 1, to: last.day) == point.day {
                    segments[segments.count - 1].points.append(point)
                } else {
                    segments.append((key: "\(source)-\(point.day.timeIntervalSinceReferenceDate)", points: [point]))
                }
            }
            return segments
        }
    }

    private var unit: String {
        switch metric {
        case .sleep, .workout: "分钟"
        case .weight: HealthMetric.weight.unit
        case .bodyFat: HealthMetric.bodyFat.unit
        case .steps: HealthMetric.steps.unit
        case .hrv: HealthMetric.hrv.unit
        case .resting: HealthMetric.restingHeartRate.unit
        case .mood, .pressure: "天"
        }
    }

    private var chartValues: [Datum] {
        switch metric {
        case .sleep:
            return days.compactMap { day in
                data.sleep(on: day, calendar: calendar).totalDuration.map {
                    Datum(id: day.description, day: day, amount: $0 / 60, source: "全天睡眠")
                }
            }
        case .workout:
            let valid = Set(days)
            let workouts = data.health.workouts.filter { valid.contains(calendar.startOfDay(for: $0.start)) }
            return Dictionary(grouping: workouts, by: { calendar.startOfDay(for: $0.start) }).map { day, samples in
                Datum(id: day.description, day: day, amount: samples.reduce(0) { $0 + $1.duration } / 60, source: "训练")
            }
        case .weight, .bodyFat, .steps, .hrv, .resting:
            let lookup: [Axis: HealthMetric] = [.weight: .weight, .bodyFat: .bodyFat, .steps: .steps,
                                               .hrv: .hrv, .resting: .restingHeartRate]
            guard let selected = lookup[metric] else { return [] }
            let valid = Set(days)
            return data.allHealth.readings.filter {
                $0.metric == selected && valid.contains(calendar.startOfDay(for: $0.date))
            }.map { Datum(id: $0.id, day: $0.date, amount: $0.value, source: $0.source) }
        case .mood, .pressure:
            return []
        }
    }

    private func goToDay(_ day: Date) {
        select(day)
        dismiss()
    }
}
