#if os(iOS)
import SwiftUI
import Charts
import FeelingJournal

/// 「趋势」一级页的五大健康维度。
enum TrendAxis: String, CaseIterable, Identifiable {
    case weight = "体重"
    case sleep = "睡眠"
    case mood = "情绪"
    case pressure = "压力与心脏"
    case activity = "活动"

    var id: Self { self }

    var tint: Color {
        switch self {
        case .weight: return FGTheme.brand
        case .sleep: return FGTheme.sleepCore
        case .mood: return FGTheme.feelingGreen
        case .pressure: return FGTheme.cardiacRose
        case .activity: return FGTheme.feelingGreen
        }
    }
}

/// 趋势周期窗口。
enum TrendWindow: Int, CaseIterable, Identifiable {
    case week = 7 // 自然周
    case month = 30 // 自然月
    case quarter = 90 // 连续 90 日
    case year = 365 // 自然年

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
        case .week: return "周"
        case .month: return "月"
        case .quarter: return "季"
        case .year: return "年"
        }
    }
}

/// 「趋势」一级页：多周期分桶图表 + 轻点锁定与不抢滚横拖 + 固定顶部读数槽 + 全量绘区防越界裁切（ADR-0002）。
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
    @State private var cardiacMetric: ComparisonMetric = .hrv
    @State private var showDateJump = false
    @State private var selectionTick = 0

    private var metric: ComparisonMetric {
        switch axis {
        case .weight: .weight
        case .sleep: .sleep
        case .mood: .goodMood
        case .pressure: cardiacMetric
        case .activity: .steps
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                metricChipBar
                if axis == .pressure {
                    StressDayChartCard(selectedDate: $anchorDate, journal: stressJournal, entries: entries,
                                       openEvidence: openEvidence, openDay: openDay)
                        .id(window)
                }
                if let analysis = data.analysis, analysis.trendDate == anchorDate,
                   let comparison = analysis.trend[window.period]?[metric],
                   let plot = analysis.plots[window.period]?[metric] {
                    FGCard {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text(axis == .weight ? "体重变化" : axis == .mood ? "情绪记录" : axis.rawValue)
                                    .font(.subheadline.weight(.semibold))
                                Spacer(minLength: 4)
                                Picker("时间范围", selection: $window) {
                                    ForEach(TrendWindow.allCases) { Text($0.title).tag($0) }
                                }
                                .pickerStyle(.segmented)
                                .frame(maxWidth: 168)
                            }
                            if axis == .pressure {
                                Picker("心脏指标", selection: $cardiacMetric) {
                                    Text("恢复力 · HRV").tag(ComparisonMetric.hrv)
                                    Text("静息心率").tag(ComparisonMetric.restingHeartRate)
                                }
                                .pickerStyle(.segmented)
                                Text(metric == .hrv ? "反映身体恢复力，越高通常越放松" : "静坐时的基础心跳，越低越稳通常越轻松")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            TrendPanel(comparison: comparison, plot: plot, analysis: analysis,
                                       data: data, calendar: calendar, openDay: openDay)
                                .id(metric).id(window).id(anchorDate)
                            if axis == .weight {
                                Button("补记测量") { addMeasurement(anchorDate) }.font(.subheadline)
                            }
                        }
                    }
                    if axis == .weight { bodyFatCard(days: plot.days) }
                    if axis == .activity { recentWorkoutsCard(days: plot.days) }
                    records(plot: plot, index: analysis.index)
                } else {
                    FGSkeletonBlock().frame(height: 280)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 36)
        }
        .background(FGSatinBackdrop())
        .navigationTitle("趋势")
        .navigationBarTitleDisplayMode(.large)
        .sensoryFeedback(.selection, trigger: selectionTick)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { showDateJump = true } label: {
                    Image(systemName: "calendar")
                }
                .accessibilityLabel("按日历选择历史日期")

                Button(action: openQuickLog) {
                    Image(systemName: "plus")
                        .font(.system(size: 17, weight: .semibold))
                }
                .accessibilityLabel("记录此刻感受")
            }
        }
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

    private var metricChipBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(TrendAxis.allCases) { item in
                    let isSelected = axis == item
                    Button {
                        selectionTick += 1
                        withAnimation(reduceMotion ? nil : FGMotion.snappy) {
                            axis = item
                        }
                    } label: {
                        Text(item.rawValue)
                            .font(.subheadline.weight(isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? FGTheme.onBrand : Color.secondary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(
                                Capsule()
                                    .fill(isSelected ? Color.primary : FGTheme.surface)
                            )
                            .overlay(
                                Capsule()
                                    .strokeBorder(isSelected ? Color.clear : FGTheme.cardStroke, lineWidth: 0.5)
                            )
                    }
                    .buttonStyle(FGPressButtonStyle())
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
                FGCard(padding: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("体脂率  \(latest.value.formatted(.number.precision(.fractionLength(1))))%")
                            .font(.headline)
                        Text("\(latest.date.formatted(.dateTime.year().month().day()))测量 · \(latest.source)")
                            .font(.caption).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }.buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func recentWorkoutsCard(days: [Date]) -> some View {
        let workouts = days
            .flatMap { data.dayIndex.workouts(on: $0, calendar: calendar) }
            .sorted { $0.start > $1.start }

        if !workouts.isEmpty {
        FGCard(padding: 16, cornerRadius: 20) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("训练记录")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(workouts.count) 次")
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                Group {
                    ForEach(workouts.prefix(5)) { item in
                        Button { openDay(item.start) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(item.title) · \(DurationFormat.text(item.duration))")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Text("\(item.start.formatted(.dateTime.month().day().hour().minute())) · \(item.source)")
                                        .font(.caption)
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        if item.id != workouts.prefix(5).last?.id {
                            Divider().opacity(0.45)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 近期状态分组列表
    }

    @ViewBuilder
    private func records(plot: TrendPlot, index: PeriodComparisonIndex) -> some View {
        let days = plot.days.reversed().filter { index.value(metric, on: $0) != nil }
        if !days.isEmpty {
            LazyVStack(alignment: .leading, spacing: 0) {
                Text("记录").font(.headline).padding(.bottom, 6)
                ForEach(days, id: \.self) { day in
                    Button { openDay(day) } label: {
                        HStack {
                            Text(day, format: .dateTime.month().day().weekday())
                            Spacer()
                            if let mood = index.mood(on: day), axis == .mood {
                                FGMoodGlyph(feeling: mood).frame(width: 22, height: 22)
                                Text(mood.descriptor.title)
                            } else if let value = index.value(metric, on: day) {
                                Text(trendValue(value, metric))
                            }
                            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
                        }.padding(.vertical, 14).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    Divider()
                }
            }.font(.subheadline).padding(.horizontal, 8)
        }
    }
}

private func trendValue(_ value: Double, _ metric: ComparisonMetric) -> String {
    if metric == .sleep { return DurationFormat.text(value) }
    let digits = metric == .weight ? 1 : 0
    return "\(value.formatted(.number.precision(.fractionLength(digits)))) \(metric.unit)"
}

/// 锁点只改变槽内的读数和操作，不改变图表相对滚动区域的位置。
struct TrendReadout: View {
    let title: String
    let value: String
    let date: Date?
    let openDay: (Date) -> Void
    let clear: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(title).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                if let date {
                    Button("看当日") { openDay(date) }
                    Button(action: clear) {
                        Image(systemName: "xmark.circle.fill").frame(width: 34, height: 34)
                    }.accessibilityLabel("清除选点")
                }
            }.font(.caption).frame(height: 36)
            Text(value).font(.title2.weight(.semibold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6).frame(height: 38)
        }.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

struct TrendScrubOverlay<ID: Hashable>: View {
    @Binding var selection: ID?
    let resolve: (CGPoint, GeometryProxy) -> ID?

    var body: some View {
        GeometryReader { geometry in
            Color.clear.contentShape(Rectangle())
                .gesture(SpatialTapGesture().onEnded { event in
                    let hit = resolve(event.location, geometry)
                    selection = hit == selection ? nil : hit
                })
                .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { event in
                    guard abs(event.translation.width) > 1.3 * abs(event.translation.height),
                          let hit = resolve(event.location, geometry) else { return }
                    selection = hit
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
    @State private var lock: Int?
    @State private var selectedMood: Date?
    @State private var selectedWeight: String?

    private var metric: ComparisonMetric { comparison.metric }
    private var active: TrendPlot.Point? { plot.points.first { $0.id == lock } }
    private var range: String {
        guard let start = plot.days.first, let end = plot.days.last else { return metric.title }
        return "\(start.formatted(.dateTime.year().month().day())) 至 \(end.formatted(.dateTime.month().day()))"
    }
    private var current: ComparisonSample { comparison.current }
    private var cutoff: String {
        guard let date = data.snapshotDate, calendar.isDate(date, inSameDayAs: analysis.index.now) else {
            return "更新时间未知"
        }
        return "截至 \(date.formatted(.dateTime.hour().minute()))"
    }

    var body: some View {
        Group {
            if metric == .goodMood {
                moodCalendar
            } else if plot.points.isEmpty {
                TrendEmptyHint(metric == .sleep ? "暂无睡眠记录" : "暂无\(metric.title)记录")
            } else {
                if metric == .weight {
                    weight
                } else {
                    TrendReadout(title: active.map(pointTitle) ?? "\(range) · \(plot.granularity.label)",
                                 value: active.map { trendValue($0.value, metric) } ?? overview,
                                 date: active?.trace, openDay: openDay) { lock = nil }
                    changes
                    if metric == .steps || metric == .sleep {
                        bars
                    } else {
                        cardiac
                    }
                }
                if let low = plot.minimum, let high = plot.maximum {
                    TrendStatsStrip(averageText: comparison.valueText, maxText: trendValue(high, metric),
                                    minText: trendValue(low, metric), coverageText: "\(current.validDays)/\(current.totalDays)天",
                                    tint: FGTheme.brand)
                }
            }
        }
        .sensoryFeedback(.selection, trigger: lock)
        .sensoryFeedback(.selection, trigger: selectedWeight)
        .sensoryFeedback(.selection, trigger: selectedMood)
    }

    private var overview: String {
        if let point = plot.points.last, point.inProgress { return "今天 " + trendValue(point.value, metric) }
        return "日均 " + comparison.valueText
    }

    private func pointTitle(_ point: TrendPlot.Point) -> String {
        let date = point.trace.formatted(.dateTime.month().day())
        if point.inProgress { return "\(date) · \(cutoff)" }
        if plot.granularity == .day { return date }
        return "\(plot.granularity.label) · \(point.validDays)天 · \(date)有记录"
    }

    @ViewBuilder
    private var changes: some View {
        if current.average != nil {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { changeLabels }.fixedSize()
                VStack(alignment: .leading, spacing: 4) { changeLabels }
            }.font(.caption).monospacedDigit()
        }
    }

    private var changeLabels: some View {
        ForEach([comparison.previous, comparison.secondary], id: \.label) { change in
            if change.difference != nil {
                HStack(spacing: 4) {
                    Text(change.label).foregroundStyle(.secondary)
                    Text(comparison.changeText(change)).foregroundStyle(change.tint)
                }
            }
        }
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
        AxisMarks(values: Array(stride(from: 0, to: plot.slots.count, by: max(1, (plot.slots.count + 4) / 5))).map { Double($0) }) { mark in
            if let x = mark.as(Double.self), plot.slots.indices.contains(Int(x)) {
                AxisValueLabel {
                    Text(plot.slots[Int(x)], format: plot.granularity == .month ? .dateTime.month() : .dateTime.month().day())
                }
            }
        }
    }

    private var bars: some View {
        let sleep = metric == .sleep
        let peak = plot.points.map(\.value).max() ?? 0
        let ceiling = sleep ? max(8, peak / 3600 * 1.12) : max(1, peak * 1.12)
        return VStack(alignment: .leading, spacing: 8) {
            Chart {
                ForEach(plot.points) { point in
                    let value = sleep ? point.value / 3600 : point.value
                    let dim = active != nil && active?.id != point.id
                    if value == 0 {
                        PointMark(x: .value("日期", Double(point.id)), y: .value("步", 0.0))
                            .foregroundStyle(FGTheme.brand.opacity(dim ? 0.25 : 1))
                    } else {
                        BarMark(x: .value("日期", Double(point.id)), y: .value(sleep ? "小时" : "步", value))
                            .cornerRadius(3)
                            .foregroundStyle(FGTheme.brand.opacity(point.inProgress ? 0.08 : dim ? 0.22 : 0.8))
                            .annotation(position: .overlay, spacing: 0) {
                                if point.inProgress {
                                    RoundedRectangle(cornerRadius: 3).strokeBorder(FGTheme.brand, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                                }
                            }
                    }
                }
                if sleep {
                    RuleMark(y: .value("睡眠参考", 7.0))
                        .foregroundStyle(Color.secondary).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        .annotation(position: .top, alignment: .trailing, spacing: 0) {
                            Text("7h").font(.caption2.bold()).padding(.horizontal, 3).background(FGTheme.surface)
                        }
                }
            }
            .chartXAxis { axisLabels }
            .chartXScale(domain: xDomain)
            .chartYScale(domain: 0.0...ceiling)
            .chartPlotStyle { $0.clipped() }
            .chartOverlay { proxy in scrub(proxy) }
            .frame(height: 180)
            if sleep {
                Text("按起床日统计，包含已记录的午睡").font(.caption).foregroundStyle(.secondary)
            } else if plot.points.last?.inProgress == true {
                Text("今天\(cutoff) · 日均仅计完整日").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var cardiac: some View {
        let hrv = metric == .hrv
        let healthMetric: HealthMetric = hrv ? .hrv : .restingHeartRate
        let date = active?.trace ?? plot.points.last?.trace ?? analysis.trendDate
        let readings = (0..<28).compactMap { calendar.date(byAdding: .day, value: -$0, to: date) }
            .flatMap { data.dayIndex.readings(on: $0, calendar: calendar) }
        let band = CardiacRangeBand.build(metric: healthMetric, endingOn: date, readings: readings, calendar: calendar)
        let low = plot.points.min { $0.value < $1.value }
        let bottom = min(plot.minimum ?? 0, band?.lower ?? .infinity)
        let top = max(plot.maximum ?? 0, band?.upper ?? 0)
        let pad = max(4, (top - bottom) * 0.25)
        let tint = hrv ? FGTheme.feelingGreen : FGTheme.brand
        return VStack(alignment: .leading, spacing: 8) {
            Chart {
                if let band {
                    RectangleMark(xStart: .value("起点", xDomain.lowerBound), xEnd: .value("终点", xDomain.upperBound),
                                  yStart: .value("下界", band.lower), yEnd: .value("上界", band.upper))
                        .foregroundStyle(tint.opacity(0.14))
                        .annotation(position: .overlay, alignment: .trailing) {
                            Text("你的平时范围").font(.caption2).foregroundStyle(.secondary)
                        }
                }
                ForEach(plot.points) { point in
                    LineMark(x: .value("日期", Double(point.id)), y: .value(metric.title, point.value),
                             series: .value("连续记录", point.segment))
                        .interpolationMethod(.monotone).foregroundStyle(tint.opacity(0.65))
                    PointMark(x: .value("日期", Double(point.id)), y: .value(metric.title, point.value))
                        .foregroundStyle(tint.opacity(active == nil || active?.id == point.id ? 1 : 0.3))
                        .symbolSize(active?.id == point.id ? 80 : 34)
                        .annotation(position: .bottom, spacing: 2) {
                            if point.id == low?.id { Text("低点").font(.caption2) }
                        }
                }
            }
            .chartXAxis { axisLabels }
            .chartXScale(domain: xDomain)
            .chartYScale(domain: (bottom - pad)...(top + pad))
            .chartPlotStyle { $0.clipped() }
            .chartOverlay { proxy in scrub(proxy) }
            .frame(height: 180)
            if let band, let value = active?.value ?? current.average {
                let state = value > band.upper ? "高于平时" : value < band.lower ? "低于平时" : "和平时相近"
                Text("\(state) · 平时 \(Int(band.lower.rounded()))–\(Int(band.upper.rounded())) \(metric.unit)")
            } else {
                Text("还在熟悉你的平时范围")
            }
            if let low {
                Text("\(plot.slots[low.id].formatted(.dateTime.month().day()))起的低点 \(trendValue(low.value, metric))")
                    .foregroundStyle(.secondary)
            }
        }.font(.caption)
    }

    private var weight: some View {
        let readings = plot.days.flatMap { data.dayIndex.readings(on: $0, calendar: calendar) }
            .filter { $0.metric == .weight && $0.date <= analysis.index.now }
            .sorted { $0.date < $1.date }
        let selected = readings.first { $0.id == selectedWeight }
        let month = analysis.trend[.month]?[.weight]?.previous.reference.average
        let recorded = Dictionary(grouping: readings, by: \.sourceKey)
            .mapValues { Set($0.map { calendar.startOfDay(for: $0.date) }) }
        let means = data.allHealth.weightAverages(on: plot.days, calendar: calendar)
            .filter { recorded[$0.sourceKey]?.contains($0.day) == true }
        let values = readings.map(\.value) + means.map(\.average) + [month].compactMap { $0 }
        let lower = values.min() ?? 0
        let upper = values.max() ?? lower
        let pad = max(0.5, (upper - lower) * 0.15)
        return VStack(alignment: .leading, spacing: 10) {
            TrendReadout(title: selected.map { "\($0.date.formatted(.dateTime.month().day().hour().minute())) · \($0.source)" } ?? range,
                         value: selected.map { trendValue($0.value, .weight) } ?? overview,
                         date: selected?.date, openDay: openDay) { selectedWeight = nil }
            changes
            Chart {
                if let month {
                    RuleMark(y: .value("上月平均", month))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4])).foregroundStyle(Color.secondary)
                }
                ForEach(weightSegments(means), id: \.key) { segment in
                    ForEach(segment.points, id: \.day) { point in
                        LineMark(x: .value("日期", point.day), y: .value("7日平滑趋势", point.average),
                                 series: .value("来源", segment.key))
                            .foregroundStyle(FGTheme.brand.opacity(0.65)).interpolationMethod(.monotone)
                    }
                }
                ForEach(readings) { reading in
                    PointMark(x: .value("称量时间", reading.date), y: .value("kg", reading.value))
                        .symbol {
                            Circle().strokeBorder(FGTheme.brand, lineWidth: 1.5)
                                .frame(width: selected?.id == reading.id ? 11 : 7, height: selected?.id == reading.id ? 11 : 7)
                                .opacity(selected == nil || selected?.id == reading.id ? 1 : 0.25)
                        }
                }
            }
            .chartXScale(domain: current.days.lowerBound.addingTimeInterval(-43200)...current.days.upperBound.addingTimeInterval(43200))
            .chartYScale(domain: (lower - pad)...(upper + pad))
            .chartPlotStyle { $0.clipped() }
            .chartOverlay { proxy in
                TrendScrubOverlay(selection: $selectedWeight) { location, geometry in
                    guard let anchor = proxy.plotFrame else { return nil }
                    let frame = geometry[anchor]
                    func distance(_ reading: HealthReading) -> CGFloat {
                        guard let x = proxy.position(forX: reading.date), let y = proxy.position(forY: reading.value) else {
                            return .infinity
                        }
                        return hypot(location.x - frame.minX - x, location.y - frame.minY - y)
                    }
                    return readings.min { distance($0) < distance($1) }?.id
                }
            }
            .frame(height: 180)
            Text(month == nil ? "○ 单次称重   ━ 7日平滑趋势" : "○ 单次称重   ━ 7日平滑趋势   ┄ 上月均值")
                .font(.caption).foregroundStyle(.secondary)
        }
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

    @ViewBuilder
    private var moodCalendar: some View {
        let index = analysis.index
        let compact = plot.granularity != .day
        let columns = compact ? 12 : 7
        let first = plot.days.first ?? analysis.trendDate
        let offset = compact ? 0 : (calendar.component(.weekday, from: first) + 5) % 7
        let height: CGFloat = compact ? 21 : 50
        let moods: [Feeling] = [.veryHappy, .happy, .calm, .lowMood, .veryLowMood]
        let selected = selectedMood.flatMap { index.mood(on: $0) == nil ? nil : $0 }
        if current.validDays == 0 {
            TrendEmptyHint("这段时间暂无心情记录")
        } else {
            TrendReadout(title: selected.map { $0.formatted(.dateTime.year().month().day().weekday()) } ?? range,
                         value: selected.flatMap { index.mood(on: $0)?.descriptor.title } ?? "好心情占比 \(comparison.valueText)",
                         date: selected, openDay: openDay) { selectedMood = nil }
            changes
            if !compact {
                HStack(spacing: 0) {
                    ForEach(Array("一二三四五六日"), id: \.self) { label in
                        Text(String(label)).font(.caption).frame(maxWidth: .infinity)
                    }
                }.foregroundStyle(.secondary)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: columns), spacing: 0) {
                ForEach(0..<offset, id: \.self) { _ in Color.clear.frame(height: height) }
                ForEach(plot.days, id: \.self) { day in
                    let feeling = index.mood(on: day)
                    VStack(spacing: 2) {
                        if compact {
                            Circle().fill(feeling.map { FGTheme.color(for: $0) } ?? Color.secondary.opacity(0.12))
                                .frame(width: feeling == nil ? 4 : 9, height: feeling == nil ? 4 : 9)
                        } else {
                            Text(day, format: .dateTime.day()).font(.caption2).lineLimit(1).minimumScaleFactor(0.6)
                                .foregroundStyle(feeling == nil ? Color.secondary.opacity(0.5) : Color.primary)
                            if let feeling { FGMoodGlyph(feeling: feeling).frame(width: 24, height: 24) }
                            else { Color.clear.frame(height: 24) }
                        }
                    }
                    .frame(maxWidth: .infinity).frame(height: height)
                    .background(selected == day ? FGTheme.brandSoft : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                    .opacity(selected == nil || selected == day ? 1 : 0.5)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(day.formatted(.dateTime.month().day()))，\(feeling?.descriptor.title ?? "未记录")")
                    .accessibilityAction { if feeling != nil { selectedMood = selected == day ? nil : day } }
                }
            }
            .overlay {
                TrendScrubOverlay(selection: $selectedMood) { location, geometry in
                    guard geometry.size.width > 0, location.x >= 0, location.y >= 0,
                          location.x < geometry.size.width else { return nil }
                    let column = Int(location.x * CGFloat(columns) / geometry.size.width)
                    let i = Int(location.y / height) * columns + column - offset
                    guard plot.days.indices.contains(i), index.mood(on: plot.days[i]) != nil else { return nil }
                    return plot.days[i]
                }
            }
            HStack {
                ForEach(moods) { mood in
                    VStack(spacing: 3) {
                        Circle().fill(FGTheme.color(for: mood)).frame(width: 7, height: 7)
                        Text(mood.descriptor.title).font(.caption2).lineLimit(1).minimumScaleFactor(0.6)
                    }.frame(maxWidth: .infinity)
                }
            }
            Text("记录 \(current.validDays)/\(current.totalDays)天 · 很好和愉悦计入好心情")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct TrendStatsStrip: View {
    let averageText: String
    let maxText: String
    let minText: String
    let coverageText: String
    let tint: Color

    var body: some View {
        HStack(spacing: 8) {
            statCell(title: "均值", value: averageText, emphasized: true)
            statCell(title: "最高", value: maxText)
            statCell(title: "最低", value: minText)
            statCell(title: "记录", value: coverageText)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(FGTheme.surfaceSubtle))
    }

    private func statCell(title: String, value: String, emphasized: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(emphasized ? tint : Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct TrendEmptyHint: View {
    let message: String
    init(_ message: String) { self.message = message }

    var body: some View {
        Text(message)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .center)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(FGTheme.surfaceSubtle))
    }
}

#endif
