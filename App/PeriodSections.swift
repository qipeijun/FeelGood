#if os(iOS)
import SwiftUI
import FeelingJournal

import Charts

struct ReportMetricGrid: View {
    let comparisons: [PeriodComparison]
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 126), spacing: 12)], alignment: .leading, spacing: 16) {
            ForEach(comparisons, id: \.metric) { comparison in
                MetricReading(result: comparison)
            }
        }
    }
}

private struct MetricReading: View {
    let result: PeriodComparison
    var months: [ComparisonSample] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(result.metric.title).font(.subheadline.weight(.medium))
            if !months.isEmpty { microBars }
            Text(result.valueText).font(.headline)
            Text("\(result.current.validDays)/\(result.current.totalDays) \(result.metric == .steps ? "完整日" : "天")")
                .font(.caption2).foregroundStyle(.secondary)
            delta(result.previous)
            if result.period != .year { delta(result.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func delta(_ change: ComparisonChange) -> some View {
        Text(change.label + "  ").foregroundColor(.secondary)
            + Text(result.changeText(change)).foregroundColor(change.tint).bold()
    }

    private var microBars: some View {
        let peak = months.compactMap(\.average).max() ?? 0
        return HStack(alignment: .bottom, spacing: 6) {
            ForEach(months, id: \.days.lowerBound) { month in
                VStack(spacing: 4) {
                    ZStack(alignment: .bottom) {
                        if let value = month.average {
                            Capsule()
                                .fill(month == result.current ? FGTheme.brand : FGTheme.brand.opacity(0.34))
                                .frame(width: 12, height: peak > 0 ? max(1, value / peak * 26) : 1)
                        } else {
                            Text("–").foregroundStyle(.tertiary)
                        }
                    }
                    .frame(height: 26, alignment: .bottom)
                    Text(month.days.lowerBound, format: .dateTime.month(.defaultDigits))
                        .font(.caption2).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
                .accessibilityValue(month.average.map { result.metric == .sleep ? DurationFormat.text($0) : "\($0.formatted()) \(result.metric.unit)" } ?? "无记录")
            }
        }
    }
}

/// 订正只展示变化日期；点开后重新读取当日记录，不保存旧版说明。
struct ReportEvidenceSection: View {
    struct Baseline {
        let start: Date
        let narrative: HealthNarrative
    }

    let snapshot: ReviewAnalysis?
    let date: Date
    let period: ComparisonPeriod
    @Binding var baselines: [ComparisonPeriod: Baseline]
    let select: (Date) -> Void

    private struct Request: Equatable {
        let date: Date
        let time: Date?
    }

    private struct Evidence: Sendable {
        let weight: [HealthNarrative.Weighings]
        let fat: [HealthNarrative.Weighings]
        let changed: [Date]
    }

    @State private var loaded: Request?
    @State private var evidence: Evidence?

    var body: some View {
        let request = Request(date: date, time: snapshot?.index.now)
        VStack(alignment: .leading, spacing: 12) {
            if loaded == request, let evidence {
                if !evidence.changed.isEmpty {
                    FGCard {
                        DisclosureGroup("已重算 · \(evidence.changed.count) 天有变化") {
                            ForEach(evidence.changed, id: \.self) { day in
                                Button { select(day) } label: {
                                    Text(day, format: .dateTime.month().day().weekday())
                                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                }
                            }
                        }
                    }
                }
                FGCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("同来源称量").font(.headline)
                        if !evidence.weight.isEmpty || !evidence.fat.isEmpty {
                            Text("按每日首次称量，比较本期首末两天。").font(.caption).foregroundStyle(.secondary)
                        }
                        measurements(.weight, evidence.weight)
                        Divider()
                        measurements(.bodyFat, evidence.fat)
                    }
                }
            }
        }
        .task(id: request) {
            guard let snapshot, snapshot.reportDate == date,
                  let start = snapshot.report[period]?[.sleep]?.current.days.lowerBound else { return }
            let narrative = snapshot.narrative
            if baselines[period]?.start != start {
                baselines[period] = Baseline(start: start, narrative: narrative)
            }
            let baseline = baselines[period]?.narrative
            let scope = period
            let result = await Task.detached(priority: .utility) {
                Evidence(weight: narrative.body(.weight, period: scope),
                         fat: narrative.body(.bodyFat, period: scope),
                         changed: baseline.map { narrative.changedDays(since: $0, period: scope) } ?? [])
            }.value
            guard !Task.isCancelled else { return }
            evidence = result
            loaded = request
        }
    }

    @ViewBuilder
    private func measurements(_ metric: HealthMetric, _ groups: [HealthNarrative.Weighings]) -> some View {
        if groups.isEmpty {
            Text("本期暂无\(metric.title)记录").font(.subheadline).foregroundStyle(.secondary)
        }
        ForEach(groups, id: \.sourceKey) { group in
            DisclosureGroup {
                ForEach(group.points) { point in
                    Button { select(point.date) } label: {
                        HStack {
                            Text(point.date, format: .dateTime.month().day())
                            Spacer()
                            Text("\(point.value.formatted()) \(metric.unit)")
                        }
                        .frame(minHeight: 44)
                    }
                    .font(.subheadline)
                }
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(metric.title) · \(group.validDays) 天").font(.subheadline.bold())
                    Text(group.points.first?.source ?? group.sourceKey).font(.caption).foregroundStyle(.secondary)
                    if let delta = group.difference {
                        let unit = metric == .bodyFat ? "个百分点" : metric.unit
                        Text(delta == 0 ? "首末持平" : "\(delta > 0 ? "增加" : "减少") \(abs(delta).formatted(.number.precision(.fractionLength(0...2)))) \(unit)")
                            .font(.subheadline)
                    } else if let point = group.points.first {
                        Text("\(point.value.formatted()) \(metric.unit) · 暂无对照").font(.subheadline)
                    }
                }
            }
        }
    }
}

struct MonthlyReportSection: View {
    let snapshot: ReviewAnalysis
    let select: (Date) -> Void
    @Environment(\.calendar) private var calendar

    var body: some View {
        let report = snapshot.monthly
        let mood = report.goodMood
        FGCard {
            VStack(alignment: .leading, spacing: 12) {
                Text(report.comparableCount == 0 ? "暂无可判断改善的对照" : "较上月变好 \(report.improvedCount) 项")
                    .font(.title3.bold())
                HStack {
                    Text("好心情占比 · " + mood.valueText)
                    Spacer()
                    Text(mood.changeText(mood.previous)).foregroundStyle(mood.previous.tint)
                }
                .font(.subheadline)
                if mood.current.validDays > 0 {
                    Text("心情记录 \(mood.current.validDays) 天").font(.caption).foregroundStyle(.secondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(0..<mood.current.totalDays, id: \.self) { offset in
                                if let day = calendar.date(byAdding: .day, value: offset, to: mood.current.days.lowerBound),
                                   snapshot.index.value(.goodMood, on: day) != nil {
                                    Button { select(day) } label: {
                                        Text(day, format: .dateTime.month().day()).font(.caption)
                                            .padding(.horizontal, 8).frame(minHeight: 44)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 136), spacing: 12)], spacing: 12) {
            ForEach(report.cards, id: \.comparison.metric) { card in
                FGCard(padding: 14) {
                    MetricReading(result: card.comparison, months: card.months).font(.caption)
                }
            }
        }
    }
}

struct AnnualReportSection: View {
    let report: AnnualSummary
    let select: (Date) -> Void
    @State private var selected: ComparisonMetric = .goodMood

    var body: some View {
        FGCard {
            VStack(alignment: .leading, spacing: 16) {
                Text("年度回顾 · 已记录 \(report.recordedDayCount) 天").font(.headline)
                Picker("全年走势", selection: $selected) {
                    ForEach(report.cards, id: \.comparison.metric) { card in
                        Text(card.comparison.metric.title).tag(card.comparison.metric)
                    }
                }
                .pickerStyle(.segmented)
                if let card = report.cards.first(where: { $0.comparison.metric == selected }) {
                    AnnualCurve(card: card).id(selected)
                }
                ReportMetricGrid(comparisons: report.cards.map(\.comparison)).font(.caption)
            }
        }
        FGCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("年度高光").font(.headline)
                Text("睡得最稳的月份").bold()
                Text("平均睡眠时长不能说明作息是否稳定，暂不排名。").foregroundStyle(.secondary)
                Divider()
                Text("最活跃单日 · 按完整日步数").bold()
                if report.mostActiveDays.isEmpty {
                    Text("暂无可评选的完整日步数。").foregroundStyle(.secondary)
                }
                ForEach(report.mostActiveDays, id: \.date) { day in
                    Button { select(day.date) } label: {
                        HStack {
                            Text(day.date, format: .dateTime.month().day())
                            Spacer()
                            Text("\(Int(day.steps.rounded()).formatted()) 步")
                            Image(systemName: "chevron.right")
                        }
                        .frame(minHeight: 44)
                    }
                }
                Divider()
                Text("个人规律").bold()
                Text("单周对照还不足以确认长期规律。").foregroundStyle(.secondary)
            }
            .font(.subheadline)
        }
    }
}

private struct AnnualCurve: View {
    let card: AnnualSummary.Card
    @State private var locked: Int?
    @ScaledMetric private var slotHeight: CGFloat = 44

    private var comparable: Bool {
        card.months.contains { $0.current.average != nil && $0.previous.average != nil }
    }

    private func reading(_ sample: ComparisonSample) -> String {
        guard let value = sample.average else { return "无记录" }
        if card.comparison.metric == .sleep { return DurationFormat.text(value) }
        return value.formatted(.number.precision(.fractionLength(0...1))) + " " + card.comparison.metric.unit
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if let locked {
                    let month = card.months[locked]
                    VStack(alignment: .leading) {
                        Text("\(locked + 1) 月 · \(reading(month.current))")
                        Text("去年同期 · \(reading(month.previous))").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { self.locked = nil } label: {
                        Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("取消选中")
                } else {
                    Text(comparable ? "全年走势 · 虚线为去年同期" : "全年走势 · 暂无同期对照")
                }
            }
            .font(.caption)
            .frame(height: slotHeight, alignment: .leading)
            if card.comparison.current.average == nil {
                Text("本年度暂无该项记录").foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 140)
            } else {
                chart.frame(height: 140)
            }
        }
        .sensoryFeedback(.selection, trigger: locked)
    }

    private var chart: some View {
        Chart {
            series(previous: false)
            if comparable { series(previous: true) }
            if let locked {
                RuleMark(x: .value("选中", Double(locked)))
                    .foregroundStyle(Color.secondary.opacity(0.5))
            }
        }
        .chartXScale(domain: -0.5...11.5)
        .chartXAxis {
            AxisMarks(values: [0.0, 3.0, 6.0, 9.0, 11.0]) { value in
                if let n = value.as(Double.self) { AxisValueLabel { Text("\(Int(n) + 1)月") } }
            }
        }
        .chartYAxis(.hidden)
        .chartPlotStyle { $0.clipped() }
        .chartOverlay { proxy in
            GeometryReader { geo in
                if let anchor = proxy.plotFrame {
                    let frame = geo[anchor]
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .onTapGesture { point in
                            guard let n: Double = proxy.value(atX: point.x - frame.minX) else { return }
                            let index = min(11, max(0, Int(n.rounded())))
                            locked = locked == index ? nil : index
                        }
                        .simultaneousGesture(DragGesture(minimumDistance: 10).onChanged { drag in
                            guard abs(drag.translation.width) > abs(drag.translation.height),
                                  let n: Double = proxy.value(atX: drag.location.x - frame.minX) else { return }
                            locked = min(11, max(0, Int(n.rounded())))
                        })
                }
            }
        }
    }

    @ChartContentBuilder
    private func series(previous: Bool) -> some ChartContent {
        let samples = card.months.map { previous ? $0.previous : $0.current }
        let tint = previous ? Color.secondary : FGTheme.brand
        ForEach(samples.indices, id: \.self) { i in
            if let value = samples[i].average {
                // 缺测月份切开曲线，避免插值穿过没有记录的时段。
                let segment = samples[..<i].lastIndex { $0.average == nil } ?? -1
                LineMark(x: .value("月", Double(i)), y: .value("数值", value),
                         series: .value("区段", "\(previous)-\(segment)"))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: previous ? 1 : 2, dash: previous ? [4, 3] : []))
                    .foregroundStyle(tint)
                PointMark(x: .value("月", Double(i)), y: .value("数值", value))
                    .symbolSize(locked == i ? 42 : 12)
                    .foregroundStyle(tint.opacity(locked == nil || locked == i ? 1 : 0.35))
            }
        }
    }
}

/// 报告底部极简可展开修订胶囊：常态静谧收起为一行微标，点按展开完整规则版本与重算时间。
struct ReportRevisionView: View {
    let metadata: ReportRevision?
    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let metadata {
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    withAnimation(reduceMotion ? nil : FGMotion.snappy) {
                        expanded.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: metadata.wasRecomputed ? "arrow.triangle.2.circlepath" : "checkmark.seal")
                            .font(.caption2)
                            .foregroundStyle(metadata.wasRecomputed ? FGTheme.brand : Color.secondary)
                        Text(metadata.wasRecomputed
                             ? "数据更新后已重算 · \(metadata.generatedAt.formatted(.dateTime.month().day().hour().minute()))"
                             : "报告规则 v\(metadata.version) · \(metadata.firstGeneratedAt.formatted(.dateTime.month().day().hour().minute()))")
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.tertiary)
                            .rotationEffect(.degrees(expanded ? 180 : 0))
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(FGTheme.surfaceSubtle))
                }
                .buttonStyle(.plain)

                if expanded {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("首次生成：\(metadata.firstGeneratedAt.formatted(.dateTime.year().month().day().hour().minute()))（规则 v\(metadata.firstVersion ?? metadata.version)）")
                        if metadata.wasRecomputed {
                            Text("最近重算：\(metadata.generatedAt.formatted(.dateTime.year().month().day().hour().minute()))（规则 v\(metadata.version)）")
                        }
                    }
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.top, 2)
                    .transition(.opacity)
                }
            }
            .padding(.top, 6)
        }
    }
}
#endif
