#if os(iOS)
import SwiftUI
import Charts
import FeelingJournal

/// 「趋势」一级页的五大健康维度。
enum TrendAxis: String, CaseIterable, Identifiable {
    case weight = "体重"
    case mood = "情绪"
    case pressure = "压力与心脏"
    case sleep = "睡眠"
    case activity = "活动"

    var id: Self { self }

    var cardTitle: String {
        switch self {
        case .weight: "体重变化"
        case .mood: "情绪记录"
        case .pressure: "心脏恢复"
        case .sleep: "夜间睡眠"
        case .activity: "每日步数"
        }
    }
}

/// 趋势周期窗口。
enum TrendWindow: Int, CaseIterable, Identifiable {
    case week = 7     // 自然周
    case month = 30   // 自然月
    case quarter = 90 // 连续 90 日
    case year = 365   // 自然年

    var id: Int { rawValue }

    var period: ComparisonPeriod {
        switch self {
        case .week: .week
        case .month: .month
        case .quarter: .quarter
        case .year: .year
        }
    }

    var title: String {
        switch self {
        case .week: "周"
        case .month: "月"
        case .quarter: "季"
        case .year: "年"
        }
    }
}

private enum CardiacSubMetric: String, CaseIterable, Identifiable {
    case hrv = "恢复力 · HRV"
    case rhr = "静息心率"

    var id: Self { self }
    var metric: ComparisonMetric { self == .hrv ? .hrv : .restingHeartRate }
}

/// 「趋势」一级页：无彩琉璃维度胶囊 + 卡内滑动周期分段 + 固定高度读数槽 + 全图表锁点交互（ADR-0002）。
struct TrendsView: View {
    @Binding var axis: TrendAxis
    @Binding var window: TrendWindow
    @Binding var anchorDate: Date
    let data: ReviewData
    let entries: [FeelingEntry]
    let stressJournal: StressJournal
    let reloadHealth: () async -> Void
    let openDay: (Date) -> Void
    let openEvidence: (StressAssessment) -> Void
    let addMeasurement: (Date) -> Void
    let openQuickLog: () -> Void

    @Environment(\.calendar) private var calendar
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var cardiacSub: CardiacSubMetric = .hrv
    @State private var showDateJump = false
    @State private var showAllRecords = false
    @State private var selectionTick = 0

    private var metric: ComparisonMetric {
        switch axis {
        case .weight: .weight
        case .sleep: .sleep
        case .mood: .goodMood
        case .pressure: cardiacSub.metric
        case .activity: .steps
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                FGPageHeader(title: "趋势") {
                    FGOrbButton(icon: "calendar", accessibilityLabel: "按日历选择历史日期") {
                        showDateJump = true
                    }
                }

                metricChipBar

                if axis == .pressure {
                    StressDayChartCard(
                        selectedDate: $anchorDate,
                        journal: stressJournal,
                        entries: entries,
                        openEvidence: openEvidence,
                        openDay: openDay
                    )
                    .id(window)
                }

                if let analysis = data.analysis, analysis.trendDate == anchorDate,
                   let comparison = analysis.trend[window.period]?[metric],
                   let plot = analysis.plots[window.period]?[metric] {
                    FGCard(padding: 20, cornerRadius: 24) {
                        VStack(alignment: .leading, spacing: 0) {
                            cardHeader
                            TrendPanel(
                                comparison: comparison,
                                plot: plot,
                                analysis: analysis,
                                data: data,
                                calendar: calendar,
                                openDay: openDay,
                                addMeasurement: axis == .weight ? { addMeasurement(anchorDate) } : nil
                            )
                            .id(metric).id(window).id(anchorDate)
                        }
                    }

                    if axis == .weight { bodyFatCard(days: plot.days) }
                    if axis == .mood { moodShareCard(plot: plot, comparison: comparison, index: analysis.index) }
                    if axis == .activity { recentWorkoutsCard(days: plot.days) }
                    recordsCard(plot: plot, index: analysis.index)
                } else {
                    FGSkeletonBlock(cornerRadius: 24).frame(height: 300)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 28)
        }
        .background(FGSatinBackdrop())
        .sensoryFeedback(.selection, trigger: selectionTick)
        .onChange(of: axis) { _, _ in showAllRecords = false }
        .onChange(of: window) { _, _ in selectionTick += 1; showAllRecords = false }
        .onChange(of: cardiacSub) { _, _ in selectionTick += 1 }
        .sheet(isPresented: $showDateJump) {
            FGSheetContainer(title: "选择历史日期", detentStyle: .comfortable) {
                FGCard(padding: 10, cornerRadius: 22) {
                    DatePicker("跳转到日期", selection: $anchorDate, in: ...Date(), displayedComponents: .date)
                        .datePickerStyle(.graphical)
                }
            } footer: {
                FGSheetPrimaryButton(title: "打开这一天的时间线") {
                    showDateJump = false
                    openDay(anchorDate)
                }
                FGSheetSecondaryButton(title: "仅切换趋势日期") {
                    showDateJump = false
                }
            }
        }
        .refreshable { await reloadHealth() }
    }

    private var cardHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(axis.cardTitle)
                    .font(.system(size: 12, weight: .medium))
                    .tracking(0.2)
                    .foregroundStyle(FGTheme.inkSecondary)
                Spacer(minLength: 4)
                FGSegmentedControl(
                    items: TrendWindow.allCases,
                    selection: $window,
                    title: \.title,
                    fullWidth: false,
                    compact: true
                )
            }

            if axis == .pressure {
                FGSegmentedControl(
                    items: CardiacSubMetric.allCases,
                    selection: $cardiacSub,
                    title: \.rawValue,
                    fullWidth: true,
                    compact: true
                )
            }
        }
    }

    private var metricChipBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(TrendAxis.allCases) { item in
                    let isSelected = axis == item
                    Button {
                        guard axis != item else { return }
                        selectionTick += 1
                        withAnimation(reduceMotion ? nil : FGMotion.snappy) {
                            axis = item
                        }
                    } label: {
                        FGGlassPillLabel(text: item.rawValue, active: isSelected)
                    }
                    .buttonStyle(FGPressButtonStyle(scale: 0.95))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.vertical, 2)
        }
    }

    @ViewBuilder
    private func bodyFatCard(days: [Date]) -> some View {
        let readings = days.flatMap { data.dayIndex.readings(on: $0, calendar: calendar) }
        if let latest = readings.filter({ $0.metric == .bodyFat }).max(by: { $0.date < $1.date }) {
            Button { openDay(latest.date) } label: {
                FGCard(padding: 18, cornerRadius: 24) {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("体脂率")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(FGTheme.inkSecondary)
                            FGHeroNumber(
                                number: latest.value.formatted(.number.precision(.fractionLength(1))),
                                unit: "%",
                                size: 24
                            )
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 4) {
                            Text("\(latest.date.formatted(.dateTime.month().day()))测量 · \(latest.source)")
                                .font(.system(size: 11.5))
                                .foregroundStyle(FGTheme.inkTertiary)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(FGTheme.inkTertiary)
                        }
                    }
                }
            }
            .buttonStyle(FGPressButtonStyle())
        }
    }

    @ViewBuilder
    private func moodShareCard(plot: TrendPlot, comparison: PeriodComparison, index: PeriodComparisonIndex) -> some View {
        let moods = plot.days.compactMap { index.mood(on: $0) }
        let total = moods.count
        if total > 0 {
            let goodCount = moods.filter { $0 == .veryHappy || $0 == .happy }.count
            let calmCount = moods.filter { $0 == .calm }.count
            let lowCount = total - goodCount - calmCount
            let goodPct = Int((Double(goodCount) / Double(total) * 100).rounded())
            let calmPct = Int((Double(calmCount) / Double(total) * 100).rounded())
            let lowPct = max(0, 100 - goodPct - calmPct)

            FGCard(padding: 18, cornerRadius: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("情绪占比")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(FGTheme.inkSecondary)
                        Spacer()
                        if comparison.previous.difference != nil {
                            HStack(spacing: 4) {
                                Text("好心情\(comparison.previous.label)")
                                    .foregroundStyle(FGTheme.inkTertiary)
                                Text(comparison.changeText(comparison.previous))
                                    .fontWeight(.semibold)
                                    .foregroundStyle(comparison.previous.tint)
                            }
                            .font(.system(size: 11.5))
                            .monospacedDigit()
                        }
                    }

                    GeometryReader { geo in
                        let w = max(1, geo.size.width - 4)
                        HStack(spacing: 2) {
                            if goodCount > 0 {
                                Capsule().fill(FGTheme.feelingGreen)
                                    .frame(width: w * CGFloat(goodCount) / CGFloat(total))
                            }
                            if calmCount > 0 {
                                Capsule().fill(FGTheme.barMid)
                                    .frame(width: w * CGFloat(calmCount) / CGFloat(total))
                            }
                            if lowCount > 0 {
                                Capsule().fill(FGTheme.feelingAmber.opacity(0.75))
                                    .frame(width: w * CGFloat(lowCount) / CGFloat(total))
                            }
                        }
                    }
                    .frame(height: 6)

                    HStack {
                        Text("愉悦/很好 \(goodPct)%")
                        Spacer()
                        Text("平静 \(calmPct)%")
                        Spacer()
                        Text("欠佳/低落 \(lowPct)%")
                    }
                    .font(.system(size: 11.5))
                    .monospacedDigit()
                    .foregroundStyle(FGTheme.inkSecondary)
                }
            }
        }
    }

    @ViewBuilder
    private func recentWorkoutsCard(days: [Date]) -> some View {
        let workouts = days
            .flatMap { data.dayIndex.workouts(on: $0, calendar: calendar) }
            .sorted { $0.start > $1.start }

        if !workouts.isEmpty {
            FGCard(padding: 18, cornerRadius: 24) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("训练记录")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(FGTheme.inkSecondary)
                        Spacer()
                        Text("\(workouts.count) 次")
                            .font(.system(size: 11.5))
                            .foregroundStyle(FGTheme.inkTertiary)
                    }
                    .padding(.bottom, 10)

                    ForEach(Array(workouts.prefix(5).enumerated()), id: \.element.id) { idx, item in
                        Button { openDay(item.start) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("\(item.title) · \(DurationFormat.text(item.duration))")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(FGTheme.brand)
                                    Text("\(item.start.formatted(.dateTime.month().day().hour().minute())) · \(item.source)")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(FGTheme.inkTertiary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(FGTheme.inkTertiary)
                            }
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if idx < min(workouts.count, 5) - 1 {
                            Rectangle().fill(FGTheme.hairline).frame(height: 0.5)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func recordsCard(plot: TrendPlot, index: PeriodComparisonIndex) -> some View {
        let days = plot.days.reversed().filter { index.value(metric, on: $0) != nil }
        let visibleDays = showAllRecords ? Array(days) : Array(days.prefix(6))
        if !days.isEmpty {
            FGCard(padding: 18, cornerRadius: 24) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("近期记录")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(FGTheme.inkSecondary)
                        Spacer()
                        Text("仅显示有记录日")
                            .font(.system(size: 11.5))
                            .foregroundStyle(FGTheme.inkTertiary)
                    }
                    .padding(.bottom, 8)

                    ForEach(Array(visibleDays.enumerated()), id: \.element) { idx, day in
                        Button { openDay(day) } label: {
                            HStack(spacing: 8) {
                                Text(day, format: .dateTime.month().day().weekday())
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(FGTheme.brand)
                                Spacer()
                                if let mood = index.mood(on: day), axis == .mood {
                                    FGMoodGlyph(feeling: mood).frame(width: 19, height: 19)
                                    Text(mood.descriptor.title)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(FGTheme.inkSecondary)
                                } else if let value = index.value(metric, on: day) {
                                    Text(trendValue(value, metric))
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(FGTheme.inkSecondary)
                                }
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(FGTheme.inkTertiary)
                            }
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if idx < visibleDays.count - 1 {
                            Rectangle().fill(FGTheme.hairline).frame(height: 0.5)
                        }
                    }

                    if days.count > 6 {
                        Button {
                            withAnimation(reduceMotion ? nil : FGMotion.standard) {
                                showAllRecords.toggle()
                            }
                        } label: {
                            Text(showAllRecords ? "收起记录" : "展开全部 \(days.count) 条")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(FGTheme.inkSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 12)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

private func trendValue(_ value: Double, _ metric: ComparisonMetric) -> String {
    if metric == .sleep { return FGCompactFormat.duration(value) }
    let digits = metric == .weight ? 1 : 0
    return "\(value.formatted(.number.precision(.fractionLength(digits)))) \(metric.unit)"
}

private func trendNumber(_ value: Double, _ metric: ComparisonMetric) -> (String, String) {
    let digits = metric == .weight ? 1 : 0
    return (value.formatted(.number.precision(.fractionLength(digits))), metric.unit)
}

/// 锁点只改变固定槽内读数与操作，确保图表高度零跳变（ADR-0002）。
struct TrendScrubOverlay<ID: Hashable>: View {
    @Binding var selection: ID?
    let resolve: (CGPoint, GeometryProxy) -> ID?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            Color.clear.contentShape(Rectangle())
                .gesture(SpatialTapGesture().onEnded { event in
                    let hit = resolve(event.location, geometry)
                    withAnimation(reduceMotion ? nil : FGMotion.snappy) {
                        selection = hit == selection ? nil : hit
                    }
                })
                .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { event in
                    guard abs(event.translation.width) > 1.3 * abs(event.translation.height),
                          let hit = resolve(event.location, geometry) else { return }
                    if selection != hit {
                        withAnimation(reduceMotion ? nil : FGMotion.snappy) {
                            selection = hit
                        }
                    }
                })
        }
        .accessibilityHidden(true)
    }
}

private struct TrendPanel: View {
    let comparison: PeriodComparison
    let plot: TrendPlot
    let analysis: ReviewAnalysis
    let data: ReviewData
    let calendar: Calendar
    let openDay: (Date) -> Void
    let addMeasurement: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lock: Int?
    @State private var selectedMood: Date?
    @State private var selectedWeight: String?

    private var metric: ComparisonMetric { comparison.metric }
    private var active: TrendPlot.Point? { plot.points.first { $0.id == lock } }
    private var current: ComparisonSample { comparison.current }
    private var cutoff: String {
        guard let date = data.snapshotDate, calendar.isDate(date, inSameDayAs: analysis.index.now) else {
            return "按完整日统计"
        }
        return "截至 \(date.formatted(.dateTime.hour().minute()))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if metric == .goodMood {
                moodCalendar
            } else if plot.points.isEmpty {
                TrendEmptyHint(metric == .sleep ? "这段时间暂无睡眠记录" : "这段时间暂无\(metric.title)记录")
                    .padding(.top, 16)
            } else {
                if metric == .weight {
                    weightSection
                } else if metric == .steps || metric == .sleep {
                    barSection
                } else {
                    cardiacSection
                }

                if let low = plot.minimum, let high = plot.maximum {
                    statsFooter(low: low, high: high)
                        .padding(.top, 16)
                }
            }
        }
        .sensoryFeedback(.selection, trigger: lock)
        .sensoryFeedback(.selection, trigger: selectedWeight)
        .sensoryFeedback(.selection, trigger: selectedMood)
    }

    private func statsFooter(low: Double, high: Double) -> some View {
        let avgText: String = {
            if metric == .sleep { return FGCompactFormat.duration(current.average) }
            if metric == .steps { return current.average.map { Int($0.rounded()).formatted() } ?? "—" }
            if metric == .weight { return current.average.map { String(format: "%.1f", $0) } ?? "—" }
            return current.average.map { "\(Int($0.rounded()))" } ?? "—"
        }()
        let hiText = metric == .sleep ? FGCompactFormat.duration(high) : (metric == .weight ? String(format: "%.1f", high) : "\(Int(high.rounded()).formatted())")
        let loText = metric == .sleep ? FGCompactFormat.duration(low) : (metric == .weight ? String(format: "%.1f", low) : "\(Int(low.rounded()).formatted())")
        let covText = metric == .steps ? "\(current.validDays)完整日" : "\(current.validDays)/\(current.totalDays)天"
        let firstLabel = metric == .sleep ? "平均" : (metric == .steps ? "日均" : "均值")

        return FGStatFooterGrid(cells: [
            .init(label: firstLabel, value: avgText),
            .init(label: metric == .sleep ? "最长" : "最高", value: hiText),
            .init(label: metric == .sleep ? "最短" : "最低", value: loText),
            .init(label: "记录", value: covText)
        ])
    }

    private func lockedActionPill(date: Date, clear: @escaping () -> Void) -> some View {
        HStack(spacing: 6) {
            Button { openDay(date) } label: {
                FGGlassPillLabel(text: "看当日 ›", active: true, compact: true)
            }
            .buttonStyle(FGPressButtonStyle(scale: 0.94))

            Button {
                withAnimation(reduceMotion ? nil : FGMotion.snappy) { clear() }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(FGTheme.inkSecondary)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(FGTheme.recessFill))
                    .overlay(Circle().strokeBorder(FGTheme.hairline, lineWidth: 0.5))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("清除选点")
        }
    }

    private var comparisonDeltaStrip: some View {
        var items: [FGDeltaItem] = []
        if comparison.previous.difference != nil {
            items.append(FGDeltaItem(
                label: comparison.previous.label,
                value: comparison.changeText(comparison.previous),
                tint: metric == .weight ? FGTheme.brand : comparison.previous.tint
            ))
        }
        if comparison.secondary.difference != nil {
            items.append(FGDeltaItem(
                label: comparison.secondary.label,
                value: comparison.changeText(comparison.secondary),
                tint: metric == .weight ? FGTheme.brand : comparison.secondary.tint
            ))
        }
        return Group {
            if items.isEmpty {
                Text("积累更多自然日后将显示环比与年度对照")
                    .font(.system(size: 11.5))
                    .foregroundStyle(FGTheme.inkTertiary)
            } else {
                FGDeltaStrip(items: items)
            }
        }
        .frame(height: 18, alignment: .leading)
    }

    private func pointDetailStrip(_ point: TrendPlot.Point) -> some View {
        let date = point.trace.formatted(.dateTime.month().day())
        let desc: String = {
            if point.inProgress { return "今天进行中（\(cutoff)）" }
            if plot.granularity == .day { return "轻点其他位置或右上角看当日" }
            return "\(plot.granularity.label) · 有效 \(point.validDays) 天"
        }()
        return FGDeltaStrip(items: [
            FGDeltaItem(label: "", value: date, tint: FGTheme.brand),
            FGDeltaItem(label: "", value: desc, tint: FGTheme.inkSecondary)
        ])
        .frame(height: 18, alignment: .leading)
    }

    private var xDomain: ClosedRange<Double> { -0.5...(Double(plot.slots.count) - 0.5) }

    private func scrub(_ proxy: ChartProxy) -> some View {
        TrendScrubOverlay(selection: $lock) { location, geometry in
            guard let anchor = proxy.plotFrame, geometry[anchor].contains(location),
                  let x: Double = proxy.value(atX: location.x - geometry[anchor].minX) else { return nil }
            return plot.points.first { $0.id == Int(x.rounded()) }?.id
        }
    }

    private var axisLabels: some AxisContent {
        let step = max(1, (plot.slots.count + 3) / 4)
        let values = Array(stride(from: 0, to: plot.slots.count, by: step)).map { Double($0) }
        return AxisMarks(values: values) { mark in
            if let x = mark.as(Double.self), plot.slots.indices.contains(Int(x)) {
                AxisValueLabel {
                    Text(plot.slots[Int(x)], format: plot.granularity == .month ? .dateTime.month() : .dateTime.month().day())
                        .font(.system(size: 10))
                        .foregroundStyle(FGTheme.inkTertiary)
                }
            }
        }
    }

    // MARK: - 1. 体重趋势（柔光面积 + 上月均线 + 空心单点锁点）

    private var weightReadings: [HealthReading] {
        var readings: [HealthReading] = []
        for day in plot.days {
            for reading in data.dayIndex.readings(on: day, calendar: calendar)
                where reading.metric == .weight && reading.date <= analysis.index.now {
                readings.append(reading)
            }
        }
        return readings.sorted { $0.date < $1.date }
    }

    private var weightSection: some View {
        let readings = weightReadings
        let selected = readings.first { $0.id == selectedWeight }
        let monthAvg = analysis.trend[.month]?[.weight]?.previous.reference.average
        let lines: [WeightTrendLine] = analysis.weightLines[comparison.period] ?? []
        var values: [Double] = readings.map(\.value)
        for line in lines { values.append(contentsOf: line.points.map(\.average)) }
        if let monthAvg { values.append(monthAvg) }
        let lower = values.min() ?? 0
        let upper = values.max() ?? lower
        let pad = max(0.5, (upper - lower) * 0.18)
        let yMin = lower - pad
        let yMax = upper + pad
        let displayVal = selected?.value ?? current.average ?? readings.last?.value

        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .bottom, spacing: 10) {
                if let displayVal {
                    FGHeroNumber(number: String(format: "%.1f", displayVal), unit: "kg", size: 34)
                } else {
                    Text("暂无")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundStyle(FGTheme.inkSecondary)
                }
                Spacer(minLength: 4)
                if let selected {
                    lockedActionPill(date: selected.date) { selectedWeight = nil }
                } else {
                    VStack(alignment: .trailing, spacing: 3) {
                        if let addMeasurement {
                            Button(action: addMeasurement) {
                                Text("+ 补记")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(FGTheme.inkSecondary)
                            }
                            .buttonStyle(.plain)
                        }
                        Text(plot.granularity.label)
                            .font(.system(size: 11))
                            .foregroundStyle(FGTheme.inkTertiary)
                    }
                }
            }
            .frame(height: 58, alignment: .bottom)
            .padding(.top, 10)

            Group {
                if let selected {
                    FGDeltaStrip(items: [
                        FGDeltaItem(label: "", value: selected.date.formatted(.dateTime.month().day().hour().minute()), tint: FGTheme.brand),
                        FGDeltaItem(label: "来源", value: selected.source, tint: FGTheme.inkSecondary)
                    ])
                    .frame(height: 18, alignment: .leading)
                } else {
                    comparisonDeltaStrip
                }
            }
            .padding(.top, 8)

            weightChart(readings: readings, lines: lines, selected: selected, monthAvg: monthAvg, yMin: yMin, yMax: yMax)
                .padding(.top, 14)

            HStack(spacing: 14) {
                HStack(spacing: 5) {
                    Circle().strokeBorder(FGTheme.brand, lineWidth: 1.5).frame(width: 7, height: 7)
                    Text("单次称重（轻点查看）")
                }
                HStack(spacing: 5) {
                    Capsule().fill(FGTheme.barHigh).frame(width: 12, height: 2)
                    Text("7日平滑趋势")
                }
            }
            .font(.system(size: 11))
            .foregroundStyle(FGTheme.inkTertiary)
            .padding(.top, 12)
        }
    }

    private func weightChart(
        readings: [HealthReading],
        lines: [WeightTrendLine],
        selected: HealthReading?,
        monthAvg: Double?,
        yMin: Double,
        yMax: Double
    ) -> some View {
        let areaGradient = LinearGradient(
            colors: [FGTheme.brand.opacity(0.13), FGTheme.brand.opacity(0)],
            startPoint: .top,
            endPoint: .bottom
        )
        let xStart = current.days.lowerBound.addingTimeInterval(-43200)
        let xEnd = current.days.upperBound.addingTimeInterval(43200)

        return Chart {
            if let monthAvg {
                RuleMark(y: .value("上月均线", monthAvg))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .foregroundStyle(FGTheme.hairlineStrong)
                    .annotation(position: .top, alignment: .leading, spacing: 2) {
                        Text("上月均线 \(String(format: "%.1f", monthAvg))")
                            .font(.system(size: 9.5, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(FGTheme.inkTertiary)
                    }
            }
            if let selected {
                RuleMark(x: .value("选中", selected.date))
                    .foregroundStyle(FGTheme.inkTertiary)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
            }
            ForEach(lines, id: \.key) { segment in
                ForEach(segment.points, id: \.day) { point in
                    AreaMark(
                        x: .value("日期", point.day),
                        yStart: .value("底", yMin),
                        yEnd: .value("7日平滑趋势", point.average),
                        series: .value("来源", segment.key)
                    )
                    .interpolationMethod(.monotone)
                    .foregroundStyle(areaGradient)

                    LineMark(
                        x: .value("日期", point.day),
                        y: .value("7日平滑趋势", point.average),
                        series: .value("来源", segment.key)
                    )
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                    .foregroundStyle(FGTheme.barHigh)
                }
            }
            ForEach(readings) { reading in
                let isSel = selected?.id == reading.id
                PointMark(x: .value("称量时间", reading.date), y: .value("kg", reading.value))
                    .symbol {
                        Circle()
                            .fill(isSel ? FGTheme.brand : FGTheme.canvas)
                            .frame(width: isSel ? 10 : 7.5, height: isSel ? 10 : 7.5)
                            .overlay(Circle().strokeBorder(FGTheme.brand, lineWidth: 1.7))
                            .opacity(selected == nil || isSel ? 1 : 0.30)
                    }
            }
        }
        .chartXScale(domain: xStart...xEnd)
        .chartYScale(domain: yMin...yMax)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) {
                AxisValueLabel(format: .dateTime.month().day())
                    .font(.system(size: 10))
                    .foregroundStyle(FGTheme.inkTertiary)
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) {
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                    .foregroundStyle(FGTheme.hairline)
                AxisValueLabel()
                    .font(.system(size: 10))
                    .foregroundStyle(FGTheme.inkTertiary)
            }
        }
        .chartPlotStyle { $0.clipped() }
        .chartOverlay { proxy in
            TrendScrubOverlay(selection: $selectedWeight) { location, geometry in
                guard let anchor = proxy.plotFrame else { return nil }
                let frame = geometry[anchor]
                func distance(_ reading: HealthReading) -> CGFloat {
                    guard let x = proxy.position(forX: reading.date),
                          let y = proxy.position(forY: reading.value) else { return .infinity }
                    return hypot(location.x - frame.minX - x, location.y - frame.minY - y)
                }
                return readings.min { distance($0) < distance($1) }?.id
            }
        }
        .frame(height: 158)
    }

    // MARK: - 2. 睡眠 & 活动柱图

    private var barSection: some View {
        let isSleep = metric == .sleep
        let peak = plot.points.map(\.value).max() ?? 0
        let ceiling = isSleep ? max(8.5, peak / 3600 * 1.15) : max(1, peak * 1.15)

        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .bottom, spacing: 10) {
                if isSleep {
                    if let val = active?.value ?? current.average {
                        FGDurationHero(duration: val, size: 32)
                    } else {
                        Text("暂无")
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                            .foregroundStyle(FGTheme.inkSecondary)
                    }
                } else {
                    if let active {
                        let pair = trendNumber(active.value, metric)
                        FGHeroNumber(number: pair.0, unit: pair.1, size: 34)
                    } else if let avg = current.average {
                        FGHeroNumber(number: Int(avg.rounded()).formatted(), unit: "步/日", size: 34)
                    } else {
                        Text("暂无")
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                            .foregroundStyle(FGTheme.inkSecondary)
                    }
                }
                Spacer(minLength: 4)
                if let active {
                    lockedActionPill(date: active.trace) { lock = nil }
                } else {
                    Text(isSleep ? "按起床日统计" : "完整日均值")
                        .font(.system(size: 11.5))
                        .foregroundStyle(FGTheme.inkTertiary)
                }
            }
            .frame(height: 58, alignment: .bottom)
            .padding(.top, 10)

            Group {
                if let active {
                    pointDetailStrip(active)
                } else {
                    comparisonDeltaStrip
                }
            }
            .padding(.top, 8)

            Chart {
                if isSleep {
                    RuleMark(y: .value("睡眠参考", 7.0))
                        .foregroundStyle(FGTheme.hairlineStrong)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .annotation(position: .top, alignment: .trailing, spacing: 2) {
                            Text("7h")
                                .font(.system(size: 10, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(FGTheme.inkTertiary)
                        }
                }
                ForEach(plot.points) { point in
                    let val = isSleep ? point.value / 3600 : point.value
                    let isSel = active?.id == point.id
                    let dim = active != nil && !isSel
                    let isHigh = isSleep ? val >= 7.0 : (peak > 0 && point.value / peak >= 0.80)
                    let baseColor: Color = {
                        if point.inProgress { return FGTheme.brand.opacity(0.06) }
                        if isSel { return FGTheme.brand }
                        return isHigh ? FGTheme.barHigh : FGTheme.barMid
                    }()

                    if val == 0 {
                        PointMark(x: .value("日期", Double(point.id)), y: .value("数值", 0.0))
                            .symbolSize(16)
                            .foregroundStyle(FGTheme.inkTertiary.opacity(dim ? 0.25 : 0.8))
                    } else {
                        BarMark(x: .value("日期", Double(point.id)), y: .value(isSleep ? "小时" : "步", val))
                            .cornerRadius(6)
                            .foregroundStyle(baseColor.opacity(dim ? 0.28 : 1))
                            .annotation(position: .overlay, spacing: 0) {
                                if point.inProgress {
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .strokeBorder(FGTheme.inkSecondary, style: StrokeStyle(lineWidth: 1.3, dash: [3, 2]))
                                }
                            }
                    }
                }
            }
            .chartXAxis { axisLabels }
            .chartYAxis(.hidden)
            .chartXScale(domain: xDomain)
            .chartYScale(domain: 0.0...ceiling)
            .chartPlotStyle { $0.clipped() }
            .chartOverlay { proxy in scrub(proxy) }
            .frame(height: 158)
            .padding(.top, 16)

            HStack(spacing: 12) {
                if isSleep {
                    Text("虚线为 7 小时参考 · 轻点柱体查看当日 · 含已确认午睡")
                } else {
                    HStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 2.5).fill(FGTheme.barMid).frame(width: 8, height: 8)
                        Text("已完成日")
                    }
                    HStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 2.5)
                            .strokeBorder(FGTheme.inkSecondary, style: StrokeStyle(lineWidth: 1.2, dash: [2, 1.5]))
                            .frame(width: 8, height: 8)
                        Text("今天进行中（\(cutoff)）")
                    }
                }
            }
            .font(.system(size: 11))
            .foregroundStyle(FGTheme.inkTertiary)
            .padding(.top, 12)
        }
    }

    // MARK: - 3. 恢复力 HRV / 静息心率

    private var cardiacSection: some View {
        let isHrv = metric == .hrv
        let healthMetric: HealthMetric = isHrv ? .hrv : .restingHeartRate
        let refDate = active?.trace ?? plot.points.last?.trace ?? analysis.trendDate
        let refReadings = (0..<28).compactMap { calendar.date(byAdding: .day, value: -$0, to: refDate) }
            .flatMap { data.dayIndex.readings(on: $0, calendar: calendar) }
        let band = CardiacRangeBand.build(metric: healthMetric, endingOn: refDate, readings: refReadings, calendar: calendar)
        let low = plot.points.min { $0.value < $1.value }
        let bottom = min(plot.minimum ?? 0, band?.lower ?? .infinity)
        let top = max(plot.maximum ?? 0, band?.upper ?? 0)
        let pad = max(4, (top - bottom) * 0.25)
        let lineTint = isHrv ? FGTheme.feelingGreen : FGTheme.barHigh
        let displayVal = active?.value ?? current.average

        let verdict: (String, Color) = {
            guard let band, let val = displayVal else {
                return ("熟悉你的基准中", FGTheme.inkTertiary)
            }
            if isHrv {
                if val > band.upper { return ("高于平时 · 恢复不错", FGTheme.feelingGreen) }
                if val < band.lower { return ("低于平时 · 注意休息", FGTheme.feelingAmber) }
                return ("处于平时范围", FGTheme.inkSecondary)
            } else {
                if val < band.lower { return ("低于平时 · 状态轻松", FGTheme.feelingGreen) }
                if val > band.upper { return ("略高于平时", FGTheme.feelingAmber) }
                return ("处于平时 · 状态平稳", FGTheme.inkSecondary)
            }
        }()

        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .bottom, spacing: 10) {
                if let displayVal {
                    let numText = isHrv ? String(format: "%.1f", displayVal) : String(format: "%.0f", displayVal)
                    FGHeroNumber(number: numText, unit: metric.unit, size: 34)
                } else {
                    Text("暂无")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundStyle(FGTheme.inkSecondary)
                }
                Spacer(minLength: 4)
                if let active {
                    lockedActionPill(date: active.trace) { lock = nil }
                } else {
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(verdict.0)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(verdict.1)
                        if let band {
                            Text("平时 \(Int(band.lower.rounded()))–\(Int(band.upper.rounded()))")
                                .font(.system(size: 11))
                                .monospacedDigit()
                                .foregroundStyle(FGTheme.inkTertiary)
                        }
                    }
                }
            }
            .frame(height: 58, alignment: .bottom)
            .padding(.top, 10)

            Group {
                if let active {
                    pointDetailStrip(active)
                } else {
                    comparisonDeltaStrip
                }
            }
            .padding(.top, 8)

            Chart {
                if let band {
                    RectangleMark(
                        xStart: .value("起点", xDomain.lowerBound),
                        xEnd: .value("终点", xDomain.upperBound),
                        yStart: .value("下界", band.lower),
                        yEnd: .value("上界", band.upper)
                    )
                    .foregroundStyle(isHrv ? FGTheme.feelingGreen.opacity(0.11) : FGTheme.recessFill)
                    .annotation(position: .overlay, alignment: .topLeading) {
                        Text("你的平时范围")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(FGTheme.inkTertiary)
                            .padding(.leading, 6)
                            .padding(.top, 4)
                    }
                }
                if let active {
                    RuleMark(x: .value("选中", Double(active.id)))
                        .foregroundStyle(FGTheme.inkTertiary)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                }
                ForEach(plot.points) { point in
                    let isSel = active?.id == point.id
                    let isDip = isHrv && point.id == low?.id && (band.map { point.value < $0.lower } ?? false)
                    let dotColor = isDip ? FGTheme.feelingAmber : (isHrv ? FGTheme.feelingGreen : FGTheme.brand)

                    LineMark(
                        x: .value("日期", Double(point.id)),
                        y: .value(metric.title, point.value),
                        series: .value("连续记录", point.segment)
                    )
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round))
                    .foregroundStyle(lineTint)

                    PointMark(x: .value("日期", Double(point.id)), y: .value(metric.title, point.value))
                        .symbol {
                            let filled = isSel || isDip || point.id == plot.points.last?.id
                            Circle()
                                .fill(filled ? dotColor : FGTheme.canvas)
                                .frame(width: isSel ? 10 : 7, height: isSel ? 10 : 7)
                                .overlay(Circle().strokeBorder(dotColor, lineWidth: 1.8))
                                .opacity(active == nil || isSel ? 1 : 0.30)
                        }
                        .annotation(position: .bottom, spacing: 3) {
                            if isDip {
                                Text("偏低 \(Int(point.value.rounded()))")
                                    .font(.system(size: 9.5, weight: .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(FGTheme.inkSecondary)
                            }
                        }
                }
            }
            .chartXAxis { axisLabels }
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) {
                    AxisValueLabel()
                        .font(.system(size: 10))
                        .foregroundStyle(FGTheme.inkTertiary)
                }
            }
            .chartXScale(domain: xDomain)
            .chartYScale(domain: (bottom - pad)...(top + pad))
            .chartPlotStyle { $0.clipped() }
            .chartOverlay { proxy in scrub(proxy) }
            .frame(height: 156)
            .padding(.top, 14)

            Text(isHrv
                 ? "HRV 反映身体恢复力，数值越高通常代表越放松 · 轻点圆点查看当日"
                 : "静坐时的基础心跳，越低越稳通常越轻松 · 轻点圆点查看当日")
                .font(.system(size: 11.5))
                .foregroundStyle(FGTheme.inkTertiary)
                .padding(.top, 12)
        }
    }

    // MARK: - 4. 情绪矢量微表情日历（7 列玻璃日历格 / 12 列季年微圆点矩阵）

    @ViewBuilder
    private var moodCalendar: some View {
        let index = analysis.index
        let compact = plot.granularity != .day
        let columns = compact ? 12 : 7
        let first = plot.days.first ?? analysis.trendDate
        let offset = compact ? 0 : (calendar.component(.weekday, from: first) + 5) % 7
        let moods: [Feeling] = [.veryHappy, .happy, .calm, .lowMood, .veryLowMood]
        let selected = selectedMood.flatMap { index.mood(on: $0) == nil ? nil : $0 }
        let allMoods = plot.days.compactMap { index.mood(on: $0) }
        let goodDays = allMoods.filter { $0 == .veryHappy || $0 == .happy }.count
        let calmDays = allMoods.filter { $0 == .calm }.count

        if current.validDays == 0 {
            TrendEmptyHint("这段时间暂无心情记录")
                .padding(.top, 16)
        } else {
            HStack(alignment: .bottom, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(selected.map {
                        "\($0.formatted(.dateTime.month().day())) · \(index.mood(on: $0)?.descriptor.title ?? "")"
                    } ?? "好心情占比 \(comparison.valueText)")
                        .font(.system(size: 21, weight: .bold))
                        .tracking(-0.5)
                        .foregroundStyle(FGTheme.brand)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Text(selected == nil ? "轻点日期格查看当天心情" : "轻点其他日期格可切换查看")
                        .font(.system(size: 11.5))
                        .foregroundStyle(FGTheme.inkTertiary)
                }
                Spacer(minLength: 4)
                if let selected {
                    lockedActionPill(date: selected) { selectedMood = nil }
                }
            }
            .frame(height: 50, alignment: .bottom)
            .padding(.top, 10)

            comparisonDeltaStrip
                .padding(.top, 8)

            if !compact {
                HStack(spacing: 6) {
                    ForEach(Array("一二三四五六日"), id: \.self) { label in
                        Text(String(label))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(FGTheme.inkTertiary)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.top, 16)
                .padding(.bottom, 6)
            }

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: columns),
                spacing: 6
            ) {
                ForEach(0..<offset, id: \.self) { _ in
                    Color.clear.frame(height: compact ? 22 : 50)
                }
                ForEach(plot.days, id: \.self) { day in
                    moodCell(day: day, feeling: index.mood(on: day), compact: compact, isSelected: selected == day)
                }
            }
            .padding(.top, compact ? 14 : 0)

            HStack(spacing: 0) {
                ForEach(moods) { mood in
                    HStack(spacing: 4) {
                        FGMoodGlyph(feeling: mood)
                            .frame(width: 14, height: 14)
                        Text(mood.descriptor.title)
                            .font(.system(size: 11))
                            .foregroundStyle(FGTheme.inkTertiary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, 14)

            FGStatFooterGrid(cells: [
                .init(label: "愉悦 / 很好", value: "\(goodDays) 天"),
                .init(label: "平静", value: "\(calmDays) 天"),
                .init(label: "记录", value: "\(current.validDays)/\(current.totalDays)天")
            ])
            .padding(.top, 14)
        }
    }

    private func moodCell(day: Date, feeling: Feeling?, compact: Bool, isSelected: Bool) -> some View {
        Button {
            guard feeling != nil else { return }
            withAnimation(reduceMotion ? nil : FGMotion.snappy) {
                selectedMood = isSelected ? nil : day
            }
        } label: {
            if compact {
                let dotColor: Color = {
                    guard let feeling else { return FGTheme.recessFill }
                    return FGTheme.color(for: feeling)
                }()
                ZStack {
                    Circle()
                        .fill(dotColor)
                        .frame(width: feeling == nil ? 8 : 10, height: feeling == nil ? 8 : 10)
                        .overlay {
                            if feeling == nil {
                                Circle().strokeBorder(FGTheme.hairline, lineWidth: 0.6)
                            }
                        }
                        .overlay {
                            if isSelected {
                                Circle()
                                    .strokeBorder(FGTheme.brand, lineWidth: 1.6)
                                    .frame(width: 14, height: 14)
                            }
                        }
                        .scaleEffect(isSelected ? 1.18 : 1.0)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 22)
                .contentShape(Rectangle())
            } else {
                let isGreat = feeling == .veryHappy
                let bgColor: Color = {
                    if isGreat { return FGTheme.feelingGreen.opacity(0.12) }
                    if feeling != nil { return FGTheme.pillFill }
                    return FGTheme.recessFill
                }()
                let borderColor: Color = {
                    if isSelected { return FGTheme.brand }
                    if isGreat { return FGTheme.feelingGreen.opacity(0.28) }
                    if feeling != nil { return FGTheme.cardMidHighlight }
                    return FGTheme.hairline
                }()
                VStack(spacing: 3) {
                    if let feeling {
                        FGMoodGlyph(feeling: feeling)
                            .frame(width: 20, height: 20)
                    }
                    Text("\(calendar.component(.day, from: day))")
                        .font(.system(size: feeling == nil ? 11 : 9.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(FGTheme.inkTertiary.opacity(feeling == nil ? 0.7 : 1))
                }
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(bgColor))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(borderColor, lineWidth: isSelected ? 1.6 : 0.6)
                )
                .scaleEffect(isSelected && !reduceMotion ? 1.05 : 1.0)
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(day.formatted(.dateTime.month().day()))，\(feeling?.descriptor.title ?? "未记录")")
    }
}

private struct TrendEmptyHint: View {
    let message: String
    init(_ message: String) { self.message = message }

    var body: some View {
        Text(message)
            .font(.footnote)
            .foregroundStyle(FGTheme.inkSecondary)
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity, alignment: .center)
            .background(FGRecess(cornerRadius: 14))
    }
}
#endif
