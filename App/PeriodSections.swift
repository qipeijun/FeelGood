#if os(iOS)
import SwiftUI
import Charts
import FeelingJournal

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

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var loaded: Request?
    @State private var evidence: Evidence?
    @State private var expandedGroups: Set<String> = []
    @State private var showChangedDays = false

    private struct Request: Equatable {
        let date: Date
        let time: Date?
    }

    private struct Evidence: Sendable {
        let weight: [HealthNarrative.Weighings]
        let fat: [HealthNarrative.Weighings]
        let changed: [Date]
    }

    var body: some View {
        let request = Request(date: date, time: snapshot?.index.now)
        VStack(alignment: .leading, spacing: 14) {
            if loaded == request, let evidence {
                if !evidence.changed.isEmpty {
                    FGCard(padding: 16, cornerRadius: 22) {
                        VStack(alignment: .leading, spacing: 0) {
                            Button {
                                withAnimation(reduceMotion ? nil : FGMotion.standard) {
                                    showChangedDays.toggle()
                                }
                            } label: {
                                HStack {
                                    Text("已重算 · \(evidence.changed.count) 天有变化")
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundStyle(FGTheme.brand)
                                    Spacer()
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(FGTheme.inkTertiary)
                                        .rotationEffect(.degrees(showChangedDays ? 180 : 0))
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if showChangedDays {
                                VStack(spacing: 4) {
                                    Rectangle().fill(FGTheme.hairline).frame(height: 0.5).padding(.vertical, 8)
                                    ForEach(evidence.changed, id: \.self) { day in
                                        Button { select(day) } label: {
                                            HStack {
                                                Text(day, format: .dateTime.month().day().weekday())
                                                    .font(.system(size: 13.5, weight: .medium))
                                                    .foregroundStyle(FGTheme.brand)
                                                Spacer()
                                                Image(systemName: "chevron.right")
                                                    .font(.system(size: 10, weight: .semibold))
                                                    .foregroundStyle(FGTheme.inkTertiary)
                                            }
                                            .padding(.horizontal, 11)
                                            .padding(.vertical, 9)
                                            .background(FGRecess(cornerRadius: 11))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .transition(.opacity.combined(with: .move(edge: .top)))
                            }
                        }
                    }
                }

                if !evidence.weight.isEmpty || !evidence.fat.isEmpty {
                    FGCard(padding: 18, cornerRadius: 24) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("同来源称量对照")
                                    .font(.system(size: 12, weight: .medium))
                                    .tracking(0.2)
                                    .foregroundStyle(FGTheme.inkSecondary)
                                Spacer()
                                Text("每日首次称量 · 首末对比")
                                    .font(.system(size: 11))
                                    .foregroundStyle(FGTheme.inkTertiary)
                            }
                            measurements(.weight, evidence.weight)
                            if !evidence.weight.isEmpty && !evidence.fat.isEmpty {
                                Rectangle().fill(FGTheme.hairline).frame(height: 0.5)
                            }
                            measurements(.bodyFat, evidence.fat)
                        }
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
        ForEach(groups, id: \.sourceKey) { group in
            let key = "\(metric.rawValue)-\(group.sourceKey)"
            let expanded = expandedGroups.contains(key)
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    withAnimation(reduceMotion ? nil : FGMotion.standard) {
                        if expanded { expandedGroups.remove(key) }
                        else { expandedGroups.insert(key) }
                    }
                } label: {
                    HStack(alignment: .center, spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(metric.title) · \(group.validDays) 天")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(FGTheme.brand)
                            Text(group.points.first?.source ?? group.sourceKey)
                                .font(.system(size: 11.5))
                                .foregroundStyle(FGTheme.inkTertiary)
                        }
                        Spacer()
                        if let delta = group.difference {
                            let unit = metric == .bodyFat ? "个百分点" : metric.unit
                            let text = delta == 0 ? "首末持平" : "\(delta > 0 ? "↑" : "↓") \(abs(delta).formatted(.number.precision(.fractionLength(0...2)))) \(unit)"
                            Text(text)
                                .font(.system(size: 13, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(FGTheme.brand)
                        } else if let point = group.points.first {
                            Text("\(point.value.formatted()) \(metric.unit)")
                                .font(.system(size: 13, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(FGTheme.brand)
                        }
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(FGTheme.inkTertiary)
                            .rotationEffect(.degrees(expanded ? 180 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if expanded {
                    VStack(spacing: 6) {
                        ForEach(group.points) { point in
                            Button { select(point.date) } label: {
                                HStack {
                                    Text(point.date, format: .dateTime.month().day())
                                        .foregroundStyle(FGTheme.inkSecondary)
                                    Spacer()
                                    Text("\(point.value.formatted()) \(metric.unit)")
                                        .fontWeight(.semibold)
                                        .foregroundStyle(FGTheme.brand)
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .foregroundStyle(FGTheme.inkTertiary)
                                }
                                .font(.system(size: 12.5))
                                .monospacedDigit()
                                .padding(.horizontal, 11)
                                .padding(.vertical, 8.5)
                                .background(FGRecess(cornerRadius: 11))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 10)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
    }
}

// MARK: - 月报（近 3 月微型走势柱 + 2×2 琉璃 Bento）

struct MonthlyReportSection: View {
    let snapshot: ReviewAnalysis
    let select: (Date) -> Void
    let openShare: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    private var gridColumns: [GridItem] {
        typeSize >= .xxLarge
            ? [GridItem(.flexible())]
            : [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
    }

    var body: some View {
        let report = snapshot.monthly
        let mood = report.goodMood
        let headline: String = {
            if report.comparableCount == 0 { return "本月记录积累中，完整对比将逐步显现" }
            if report.improvedCount > 0 { return "本月有 \(report.improvedCount) 项核心维度较上月改善" }
            return "本月整体状态保持平稳"
        }()

        FGCard(padding: 20, cornerRadius: 24) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("月度回顾")
                        .font(.system(size: 12, weight: .medium))
                        .tracking(0.2)
                        .foregroundStyle(FGTheme.inkSecondary)
                    Spacer()
                    Button(action: openShare) {
                        HStack(spacing: 2) {
                            Text("生成海报")
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9.5, weight: .semibold))
                        }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(FGTheme.brand)
                    }
                    .buttonStyle(.plain)
                }

                Text(headline)
                    .font(.system(size: 20, weight: .bold))
                    .tracking(-0.5)
                    .lineSpacing(3)
                    .foregroundStyle(FGTheme.brand)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 11)

                FGDeltaStrip(
                    items: [
                        FGDeltaItem(
                            label: "较上月变好",
                            value: report.comparableCount == 0 ? "待积累" : "\(report.improvedCount) 项",
                            tint: report.improvedCount > 0 ? FGTheme.feelingGreen : FGTheme.inkSecondary
                        ),
                        FGDeltaItem(
                            label: "好心情",
                            value: mood.previous.difference != nil ? mood.changeText(mood.previous) : mood.valueText,
                            tint: mood.previous.difference != nil ? mood.previous.tint : FGTheme.brand
                        ),
                        FGDeltaItem(
                            label: "心情记录",
                            value: "\(mood.current.validDays)天",
                            tint: FGTheme.brand
                        )
                    ],
                    topBordered: true,
                    spread: true
                )
                .padding(.top, 14)
            }
        }

        LazyVGrid(columns: gridColumns, spacing: 12) {
            ForEach(report.cards, id: \.comparison.metric) { card in
                MonthlyBentoCard(card: card)
            }
        }
    }
}

private struct MonthlyBentoCard: View {
    let card: MonthlySummary.Card

    private var shortTitle: String {
        switch card.comparison.metric {
        case .sleep: "夜间睡眠"
        case .hrv: "恢复力 (HRV)"
        case .steps: "日均步数"
        case .weight: "体重均值"
        default: card.comparison.metric.title
        }
    }

    var body: some View {
        let comp = card.comparison
        let isWeight = comp.metric == .weight

        FGCard(padding: 16, cornerRadius: 24) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 6) {
                    Text(shortTitle)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(FGTheme.inkSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Spacer(minLength: 4)
                    miniThreeMonthBars
                }

                Group {
                    if comp.metric == .sleep, let avg = comp.current.average {
                        FGDurationHero(duration: avg, size: 24)
                    } else if let avg = comp.current.average {
                        let num: String = {
                            if comp.metric == .weight { return String(format: "%.1f", avg) }
                            if comp.metric == .steps { return Int(avg.rounded()).formatted() }
                            return "\(Int(avg.rounded()))"
                        }()
                        FGHeroNumber(
                            number: num,
                            unit: comp.metric == .steps ? nil : comp.metric.unit,
                            size: 26
                        )
                    } else {
                        Text("暂无")
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .foregroundStyle(FGTheme.inkTertiary)
                    }
                }
                .padding(.top, 12)

                VStack(spacing: 4.5) {
                    FGBentoDeltaRow(
                        label: "较上月",
                        value: comp.changeText(comp.previous),
                        tint: comp.previous.difference == nil ? FGTheme.inkTertiary : (isWeight ? FGTheme.brand : comp.previous.tint)
                    )
                    FGBentoDeltaRow(
                        label: "较今年",
                        value: comp.changeText(comp.secondary),
                        tint: comp.secondary.difference == nil ? FGTheme.inkTertiary : (isWeight ? FGTheme.brand : comp.secondary.tint)
                    )
                }
                .padding(.top, 10)
                .overlay(alignment: .top) {
                    Rectangle().fill(FGTheme.hairline).frame(height: 0.5)
                }
                .padding(.top, 12)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var miniThreeMonthBars: some View {
        let peak = card.months.compactMap(\.average).max() ?? 0
        return HStack(alignment: .bottom, spacing: 4) {
            ForEach(card.months, id: \.days.lowerBound) { month in
                let isCurrent = month == card.comparison.current
                if let value = month.average, peak > 0 {
                    let ratio = max(0.24, min(1.0, CGFloat(value / peak)))
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(isCurrent ? FGTheme.brand : FGTheme.barMid)
                        .frame(width: 5, height: 18 * ratio)
                } else {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(FGTheme.hairlineStrong)
                        .frame(width: 5, height: 2)
                }
            }
        }
        .frame(height: 18, alignment: .bottom)
        .accessibilityHidden(true)
    }
}

// MARK: - 年度总结（全年走势盘面曲线 + 4 项涨跌 + 高光时刻）

struct AnnualReportSection: View {
    let report: AnnualSummary
    let select: (Date) -> Void
    let openShare: () -> Void

    @State private var selected: ComparisonMetric = .goodMood

    private var metricTabs: [AnnualMetricTab] {
        report.cards.map { AnnualMetricTab(metric: $0.comparison.metric) }
    }

    private struct AnnualMetricTab: Hashable, Identifiable {
        let metric: ComparisonMetric
        var id: ComparisonMetric { metric }
        var shortTitle: String {
            switch metric {
            case .goodMood: "好心情"
            case .weight: "体重"
            case .steps: "步数"
            case .sleep: "睡眠"
            default: metric.title
            }
        }
    }

    var body: some View {
        FGCard(padding: 20, cornerRadius: 24) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("年度至今 · 已记录 \(report.recordedDayCount) 天")
                        .font(.system(size: 12, weight: .medium))
                        .tracking(0.2)
                        .foregroundStyle(FGTheme.inkSecondary)
                    Spacer()
                    Button(action: openShare) {
                        FGGlassPillLabel(text: "生成年度海报", active: true, compact: true)
                    }
                    .buttonStyle(FGPressButtonStyle(scale: 0.94))
                }

                Text(annualHeadline)
                    .font(.system(size: 22, weight: .bold))
                    .tracking(-0.6)
                    .lineSpacing(3)
                    .foregroundStyle(FGTheme.brand)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)

                FGSegmentedControl(
                    items: metricTabs,
                    selection: Binding(
                        get: { AnnualMetricTab(metric: selected) },
                        set: { selected = $0.metric }
                    ),
                    title: \.shortTitle,
                    compact: true
                )
                .padding(.top, 14)

                if let card = report.cards.first(where: { $0.comparison.metric == selected }) {
                    AnnualCurve(card: card)
                        .id(selected)
                        .padding(.top, 12)
                }

                FGStatFooterGrid(cells: report.cards.map { card in
                    let comp = card.comparison
                    let label = AnnualMetricTab(metric: comp.metric).shortTitle
                    let valText = comp.previous.difference != nil ? comp.changeText(comp.previous) : FGCompactFormat.comparisonValue(comp)
                    let tint: Color = {
                        if comp.metric == .weight { return comp.current.average == nil ? FGTheme.inkTertiary : FGTheme.brand }
                        if comp.previous.difference != nil { return comp.previous.tint }
                        return comp.current.average == nil ? FGTheme.inkTertiary : FGTheme.brand
                    }()
                    return FGStatFooterGrid.Cell(label: label, value: valText, tint: tint)
                })
                .padding(.top, 14)
            }
        }

        FGCard(padding: 18, cornerRadius: 24) {
            VStack(alignment: .leading, spacing: 0) {
                Text("年度高光时刻")
                    .font(.system(size: 12, weight: .medium))
                    .tracking(0.2)
                    .foregroundStyle(FGTheme.inkSecondary)
                    .padding(.bottom, 10)

                VStack(alignment: .leading, spacing: 3) {
                    Text("睡得最稳的月份")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(FGTheme.brand)
                    Text("平均睡眠时长不能说明作息是否稳定，暂不排名。")
                        .font(.system(size: 12))
                        .foregroundStyle(FGTheme.inkTertiary)
                }
                .padding(.vertical, 10)

                Rectangle().fill(FGTheme.hairline).frame(height: 0.5)

                VStack(alignment: .leading, spacing: 6) {
                    Text("最活跃单日 · 按完整日步数")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(FGTheme.brand)
                    if report.mostActiveDays.isEmpty {
                        Text("暂无可评选的完整日步数。")
                            .font(.system(size: 12))
                            .foregroundStyle(FGTheme.inkTertiary)
                    } else {
                        ForEach(report.mostActiveDays, id: \.date) { day in
                            Button { select(day.date) } label: {
                                HStack {
                                    Text(day.date, format: .dateTime.month().day())
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(FGTheme.inkSecondary)
                                    Spacer()
                                    Text("\(Int(day.steps.rounded()).formatted()) 步")
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(FGTheme.brand)
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(FGTheme.inkTertiary)
                                }
                                .padding(.horizontal, 11)
                                .padding(.vertical, 9)
                                .background(FGRecess(cornerRadius: 11))
                            }
                            .buttonStyle(FGPressButtonStyle(scale: 0.98))
                        }
                    }
                }
                .padding(.vertical, 10)

                Rectangle().fill(FGTheme.hairline).frame(height: 0.5)

                VStack(alignment: .leading, spacing: 3) {
                    Text("最清晰的一条个人规律")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(FGTheme.brand)
                    Text("单周对照还不足以确认长期规律，持续记录后将为你呈现。")
                        .font(.system(size: 12))
                        .foregroundStyle(FGTheme.inkTertiary)
                }
                .padding(.top, 10)
            }
        }
    }

    private var annualHeadline: String {
        let improved = report.cards.filter { $0.comparison.previous.isImprovement == true }.count
        if report.recordedDayCount == 0 { return "这一年的状态曲线，从今天的第一条记录开始" }
        if improved >= 2 { return "这一年，你的整体状态比去年更从容" }
        return "这一年，你留下了 \(report.recordedDayCount) 天的真实轨迹"
    }
}

private struct AnnualCurve: View {
    let card: AnnualSummary.Card
    @State private var locked: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var comparable: Bool {
        card.months.contains { $0.current.average != nil && $0.previous.average != nil }
    }

    private var accentColor: Color {
        card.comparison.metric == .weight ? FGTheme.barHigh : FGTheme.feelingGreen
    }

    private func reading(_ sample: ComparisonSample) -> String {
        guard let value = sample.average else { return "无记录" }
        if card.comparison.metric == .sleep { return FGCompactFormat.duration(value) }
        let digits = card.comparison.metric == .weight ? 1 : 0
        return value.formatted(.number.precision(.fractionLength(digits))) + " " + card.comparison.metric.unit
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if let locked {
                    let month = card.months[locked]
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(locked + 1) 月 · \(reading(month.current))")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(FGTheme.brand)
                        Text("去年同期 · \(reading(month.previous))")
                            .font(.system(size: 11.5))
                            .foregroundStyle(FGTheme.inkTertiary)
                    }
                    Spacer()
                    Button {
                        withAnimation(reduceMotion ? nil : FGMotion.snappy) { self.locked = nil }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(FGTheme.inkSecondary)
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(FGTheme.recessFill))
                            .overlay(Circle().strokeBorder(FGTheme.hairline, lineWidth: 0.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("取消选中")
                } else {
                    Text(comparable ? "全年 12 个月曲线 · 虚线为去年同期" : "全年 12 个月曲线 · 轻点查看单月")
                        .font(.system(size: 11.5))
                        .foregroundStyle(FGTheme.inkTertiary)
                }
            }
            .frame(height: 36, alignment: .leading)

            if card.comparison.current.average == nil {
                Text("本年度暂无该项记录")
                    .font(.footnote)
                    .foregroundStyle(FGTheme.inkTertiary)
                    .frame(maxWidth: .infinity, minHeight: 120)
                    .background(FGRecess(cornerRadius: 14))
            } else {
                chart.frame(height: 128)
            }
        }
        .sensoryFeedback(.selection, trigger: locked)
    }

    private var chart: some View {
        let allValues = card.months.flatMap { [$0.current.average, $0.previous.average] }.compactMap { $0 }
        let low = allValues.min() ?? 0
        let high = allValues.max() ?? low
        let pad = max(0.5, (high - low) * 0.2)
        let yMin = low - pad
        let yMax = high + pad

        return Chart {
            if comparable { previousSeries }
            currentSeries(yMin: yMin)
            if let locked {
                RuleMark(x: .value("选中", Double(locked)))
                    .foregroundStyle(FGTheme.inkTertiary)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
            }
        }
        .chartXScale(domain: -0.4...11.4)
        .chartYScale(domain: yMin...yMax)
        .chartXAxis {
            AxisMarks(values: [0.0, 4.0, 8.0, 11.0]) { value in
                if let n = value.as(Double.self) {
                    AxisValueLabel {
                        Text("\(Int(n) + 1)月")
                            .font(.system(size: 10))
                            .foregroundStyle(FGTheme.inkTertiary)
                    }
                }
            }
        }
        .chartYAxis(.hidden)
        .chartPlotStyle { $0.clipped() }
        .chartOverlay { proxy in
            TrendScrubOverlay(selection: $locked) { point, geo in
                guard let anchor = proxy.plotFrame, geo[anchor].contains(point),
                      let n: Double = proxy.value(atX: point.x - geo[anchor].minX) else { return nil }
                return min(11, max(0, Int(n.rounded())))
            }
        }
    }

    @ChartContentBuilder
    private var previousSeries: some ChartContent {
        let samples = card.months.map(\.previous)
        ForEach(samples.indices, id: \.self) { i in
            if let value = samples[i].average {
                let segment = samples[..<i].lastIndex { $0.average == nil } ?? -1
                LineMark(x: .value("月", Double(i)), y: .value("数值", value),
                         series: .value("去年", "prev-\(segment)"))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 1.1, dash: [3, 3]))
                    .foregroundStyle(FGTheme.hairlineStrong)
            }
        }
    }

    @ChartContentBuilder
    private func currentSeries(yMin: Double) -> some ChartContent {
        let samples = card.months.map(\.current)
        let lastValid = samples.lastIndex { $0.average != nil }
        let areaGradient = LinearGradient(
            colors: [accentColor.opacity(0.16), accentColor.opacity(0)],
            startPoint: .top,
            endPoint: .bottom
        )

        ForEach(samples.indices, id: \.self) { i in
            if let value = samples[i].average {
                let segment = samples[..<i].lastIndex { $0.average == nil } ?? -1
                AreaMark(x: .value("月", Double(i)), yStart: .value("底", yMin), yEnd: .value("数值", value),
                         series: .value("今年", "cur-\(segment)"))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(areaGradient)

                LineMark(x: .value("月", Double(i)), y: .value("数值", value),
                         series: .value("今年", "cur-\(segment)"))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round))
                    .foregroundStyle(accentColor)

                let isSel = locked == i
                let isEnd = i == lastValid
                if isSel || (locked == nil && isEnd) {
                    PointMark(x: .value("月", Double(i)), y: .value("数值", value))
                        .symbolSize(isSel ? 54 : 34)
                        .foregroundStyle(accentColor)
                }
            }
        }
    }
}

/// 报告底部极简可展开修订胶囊。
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
                            .font(.system(size: 10.5))
                            .foregroundStyle(FGTheme.inkSecondary)
                        Text(metadata.wasRecomputed
                             ? "数据更新后已重算 · \(metadata.generatedAt.formatted(.dateTime.month().day().hour().minute()))"
                             : "报告规则 v\(metadata.version) · \(metadata.firstGeneratedAt.formatted(.dateTime.month().day().hour().minute()))")
                            .font(.system(size: 11))
                            .monospacedDigit()
                            .foregroundStyle(FGTheme.inkTertiary)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(FGTheme.inkTertiary)
                            .rotationEffect(.degrees(expanded ? 180 : 0))
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(FGRecess(cornerRadius: 999))
                }
                .buttonStyle(.plain)

                if expanded {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("首次生成：\(metadata.firstGeneratedAt.formatted(.dateTime.year().month().day().hour().minute()))（规则 v\(metadata.firstVersion ?? metadata.version)）")
                        if metadata.wasRecomputed {
                            Text("最近重算：\(metadata.generatedAt.formatted(.dateTime.year().month().day().hour().minute()))（规则 v\(metadata.version)）")
                        }
                    }
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(FGTheme.inkTertiary)
                    .padding(.horizontal, 12)
                    .padding(.top, 2)
                    .transition(.opacity)
                }
            }
            .padding(.top, 2)
        }
    }
}
#endif
